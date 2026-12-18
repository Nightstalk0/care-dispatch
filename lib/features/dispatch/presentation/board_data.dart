import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../../auth/domain/app_user.dart';
import '../data/dispatch_service.dart';
import '../domain/dispatch.dart';

/// One live subscription to dispatches (and drivers, for staff) shared by every
/// screen and the detail view, so switching tabs does not re-read Firestore.
class BoardData extends ChangeNotifier {
  BoardData({required this.service, required this.actor}) {
    _start();
  }

  final DispatchService service;
  final AppUser actor;

  List<Dispatch> dispatches = const [];
  List<AppUser> drivers = const [];
  bool loading = true;
  bool loadingOlder = false;
  bool hasMoreDispatches = false;
  Object? error;
  Object? olderError;

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _latestDocs = [];
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> _olderDocs = [];
  QueryDocumentSnapshot<Map<String, dynamic>>? _olderPageCursor;
  bool _olderPagesRemain = true;
  bool _olderPagingStarted = false;
  final Map<String, Dispatch> _dispatchOverrides = {};

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _dispatchSub;
  StreamSubscription<List<AppUser>>? _driverSub;

  void _start() {
    _dispatchSub?.cancel();
    _dispatchSub = service
        .watchDispatches(actor)
        .listen(
          (snapshot) {
            final nextLatest = snapshot.docs;
            final nextIds = nextLatest.map((doc) => doc.id).toSet();

            // Preserve records that fall off the live newest-page window while
            // the board remains open, so pagination does not develop a gap.
            for (final old in _latestDocs) {
              if (!nextIds.contains(old.id) &&
                  !_olderDocs.any((doc) => doc.id == old.id)) {
                _olderDocs.add(old);
              }
            }
            _latestDocs = nextLatest;
            _dispatchOverrides.removeWhere((id, _) => nextIds.contains(id));
            _sortOlderDocs();
            _refreshDispatches();
            loading = false;
            error = null;
            notifyListeners();
          },
          onError: (Object e) {
            error = e;
            loading = false;
            notifyListeners();
          },
        );

    if (actor.role.isStaff) {
      _driverSub?.cancel();
      _driverSub = service.watchDrivers().listen(
        (value) {
          drivers = value;
          notifyListeners();
        },
        onError: (Object _) {}, // the assign list simply stays empty
      );
    }
  }

  Future<Dispatch?> refreshDispatch(String dispatchId) async {
    final refreshed = await service.getDispatch(dispatchId);
    if (refreshed == null || !dispatches.any((item) => item.id == dispatchId)) {
      return refreshed;
    }
    _dispatchOverrides[dispatchId] = refreshed;
    _refreshDispatches();
    notifyListeners();
    return refreshed;
  }

  Future<void> loadOlderDispatches() async {
    if (loadingOlder || !hasMoreDispatches) return;
    final cursor =
        _olderPageCursor ??
        (_olderDocs.isNotEmpty
            ? _olderDocs.last
            : (_latestDocs.isNotEmpty ? _latestDocs.last : null));
    if (cursor == null) return;

    loadingOlder = true;
    olderError = null;
    notifyListeners();
    try {
      final page = await service.loadOlderDispatches(
        actor: actor,
        after: cursor,
      );
      final existing = {
        ..._latestDocs.map((doc) => doc.id),
        ..._olderDocs.map((doc) => doc.id),
      };
      _olderDocs.addAll(page.docs.where((doc) => !existing.contains(doc.id)));
      if (page.docs.isNotEmpty) _olderPageCursor = page.docs.last;
      _sortOlderDocs();
      _olderPagingStarted = true;
      _olderPagesRemain = page.docs.length == DispatchService.dispatchPageSize;
      _refreshDispatches();
    } catch (e) {
      olderError = e;
    } finally {
      loadingOlder = false;
      notifyListeners();
    }
  }

  void _sortOlderDocs() {
    DateTime createdAt(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
      final value = doc.data()['createdAt'];
      return value is Timestamp ? value.toDate() : DateTime(0);
    }

    _olderDocs.sort((a, b) => createdAt(b).compareTo(createdAt(a)));
  }

  void _refreshDispatches() {
    final unique = <String, QueryDocumentSnapshot<Map<String, dynamic>>>{};
    for (final doc in [..._latestDocs, ..._olderDocs]) {
      unique[doc.id] = doc;
    }
    final docs = unique.values.toList()
      ..sort((a, b) {
        final aTime = a.data()['createdAt'];
        final bTime = b.data()['createdAt'];
        final aDate = aTime is Timestamp ? aTime.toDate() : DateTime(0);
        final bDate = bTime is Timestamp ? bTime.toDate() : DateTime(0);
        return bDate.compareTo(aDate);
      });
    dispatches = docs
        .map((doc) => _dispatchOverrides[doc.id] ?? Dispatch.fromDoc(doc))
        .toList();
    hasMoreDispatches = _olderPagingStarted
        ? _olderPagesRemain
        : _latestDocs.length == DispatchService.dispatchPageSize;
  }

  void retry() {
    loading = true;
    error = null;
    olderError = null;
    _latestDocs = [];
    _olderDocs.clear();
    _olderPageCursor = null;
    _olderPagesRemain = true;
    _olderPagingStarted = false;
    _dispatchOverrides.clear();
    hasMoreDispatches = false;
    notifyListeners();
    _start();
  }

  @override
  void dispose() {
    _dispatchSub?.cancel();
    _driverSub?.cancel();
    super.dispose();
  }
}
