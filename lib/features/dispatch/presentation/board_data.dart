import 'dart:async';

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
  Object? error;

  StreamSubscription<List<Dispatch>>? _dispatchSub;
  StreamSubscription<List<AppUser>>? _driverSub;

  void _start() {
    _dispatchSub?.cancel();
    _dispatchSub = service
        .watchDispatches(actor)
        .listen(
          (value) {
            dispatches = value;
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

  void retry() {
    loading = true;
    error = null;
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
