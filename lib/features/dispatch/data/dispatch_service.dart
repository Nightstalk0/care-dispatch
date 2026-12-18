import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import '../../auth/domain/app_user.dart';
import '../domain/dispatch.dart';

/// Turns an exception into a message that is safe to show.
String friendlyError(Object e) {
  if (e is FirebaseException) {
    switch (e.code) {
      case 'permission-denied':
        return 'That change was rejected. You may not have permission, or someone '
            'else updated this dispatch first. Reload and try again.';
      case 'unavailable':
        return 'You appear to be offline. Check your connection and try again.';
    }
  }
  if (e is FirebaseFunctionsException) {
    switch (e.code) {
      case 'resource-exhausted':
        return e.message ??
            'The selected driver is at the active delivery limit.';
      case 'permission-denied':
        return e.message ??
            'You do not have permission to perform this action.';
      case 'failed-precondition':
      case 'aborted':
      case 'invalid-argument':
      case 'not-found':
      case 'unauthenticated':
        return e.message ??
            'The request could not be completed. Refresh and try again.';
      case 'unavailable':
      case 'deadline-exceeded':
        return 'The service could not be reached. Check your connection and retry.';
    }
  }
  if (e is StateError) return e.message;
  return 'Something went wrong. Try again.';
}

/// Dispatch reads and draft edits. Assignment and lifecycle writes use trusted
/// callable functions so capacity reservations and audit history stay atomic.
class DispatchService {
  static const dispatchPageSize = 100;

  DispatchService({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  }) : _db = firestore ?? FirebaseFirestore.instance,
       _functions = functions ?? FirebaseFunctions.instance;

  final FirebaseFirestore _db;
  final FirebaseFunctions _functions;

  CollectionReference<Map<String, dynamic>> get _dispatches =>
      _db.collection('dispatches');

  /// The newest page stays live. Older pages are fetched on demand by
  /// [loadOlderDispatches], keeping board reads bounded as history grows.
  Stream<QuerySnapshot<Map<String, dynamic>>> watchDispatches(AppUser actor) =>
      _dispatchQuery(actor).limit(dispatchPageSize).snapshots();

  Future<QuerySnapshot<Map<String, dynamic>>> loadOlderDispatches({
    required AppUser actor,
    required QueryDocumentSnapshot<Map<String, dynamic>> after,
  }) =>
      _dispatchQuery(actor)
          .startAfterDocument(after)
          .limit(dispatchPageSize)
          .get();

  Future<Dispatch?> getDispatch(String dispatchId) async {
    final snapshot = await _dispatches.doc(dispatchId).get();
    return snapshot.exists ? Dispatch.fromDoc(snapshot) : null;
  }

  Query<Map<String, dynamic>> _dispatchQuery(AppUser actor) =>
      actor.role == UserRole.driver
      ? _dispatches
            .where('assignedDriverId', isEqualTo: actor.uid)
            .orderBy('createdAt', descending: true)
      : _dispatches.orderBy('createdAt', descending: true);

  Stream<List<AuditEvent>> watchAudit(String dispatchId) => _dispatches
      .doc(dispatchId)
      .collection('audit')
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((s) => s.docs.map(AuditEvent.fromDoc).toList());

  Stream<List<AppUser>> watchDrivers() => _db
      .collection('users')
      .where('role', isEqualTo: 'driver')
      .snapshots()
      .map((s) => s.docs.map((d) => AppUser.fromMap(d.id, d.data())).toList());

  /// Admin directory. Firestore Rules authorize this collection read only for
  /// verified admins and dispatch staff; the UI exposes it to admins alone.
  Stream<List<AppUser>> watchTeam() => _db
      .collection('users')
      .orderBy('displayName')
      .snapshots()
      .map(
        (snapshot) => snapshot.docs
            .map((doc) => AppUser.fromMap(doc.id, doc.data()))
            .toList(),
      );

  Stream<List<AdminProfileAudit>> watchAdminProfileAudit(String uid) => _db
      .collection('users')
      .doc(uid)
      .collection('admin_audit')
      .orderBy('createdAt', descending: true)
      .limit(10)
      .snapshots()
      .map(
        (snapshot) => snapshot.docs.map((doc) {
          final data = doc.data();
          final createdAt = data['createdAt'];
          return AdminProfileAudit(
            id: doc.id,
            actorName: data['actorName'] as String? ?? 'Administrator',
            field: data['field'] as String? ?? 'account access',
            before: data['before'],
            after: data['after'],
            createdAt: createdAt is Timestamp ? createdAt.toDate() : null,
          );
        }).toList(),
      );

  /// A single profile field update and its immutable audit record are written
  /// atomically. Firestore Rules independently require admin authorization and
  /// validate the audit's before/after values.
  Future<void> updateTeamMember({
    required AppUser actor,
    required AppUser target,
    required String field,
    required Object value,
  }) async {
    if (actor.role != UserRole.admin) {
      throw StateError('Only an administrator can manage team accounts.');
    }
    if (actor.uid == target.uid) {
      throw StateError('You cannot change your own administrator access.');
    }

    final Object before;
    switch (field) {
      case 'role':
        if (value is! UserRole || value == target.role) return;
        before = target.role.name;
        value = value.name;
      case 'active':
        if (value is! bool || value == target.active) return;
        before = target.active;
      case 'onShift':
        if (target.role != UserRole.driver || value is! bool) {
          throw StateError('Shift availability applies to driver accounts.');
        }
        if (value == target.onShift) return;
        before = target.onShift;
      default:
        throw StateError('This team profile field cannot be changed here.');
    }

    final profile = _db.collection('users').doc(target.uid);
    final audit = profile.collection('admin_audit').doc();
    final batch = _db.batch();
    batch.update(profile, {field: value, 'lastAdminAuditId': audit.id});
    batch.set(audit, {
      'type': 'profile_updated',
      'targetUid': target.uid,
      'actorId': actor.uid,
      'actorName': actor.displayName,
      'actorRole': 'admin',
      'field': field,
      'before': before,
      'after': value,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
  }

  Future<void> create({
    required AppUser actor,
    required String patientName,
    required String pharmacyLocation,
    required String destination,
    required String item,
    required DispatchPriority priority,
    required bool coldChain,
    required bool submit,
    String? notes,
  }) async {
    final ref = _dispatches.doc();
    final audit = ref.collection('audit').doc();
    final status = submit ? DispatchStatus.pendingPickup : DispatchStatus.draft;
    final cleanNotes = (notes == null || notes.trim().isEmpty)
        ? null
        : notes.trim();

    final batch = _db.batch();
    batch.set(ref, {
      'trackingNumber': _trackingNumber(),
      'patientName': patientName.trim(),
      'pharmacyLocation': pharmacyLocation.trim(),
      'destination': destination.trim(),
      'item': item.trim(),
      'priority': priority.wire,
      'coldChain': coldChain,
      'notes': cleanNotes,
      'status': status.wire,
      'assignedDriverId': null,
      'assignedDriverName': null,
      'version': 1,
      'createdAt': FieldValue.serverTimestamp(),
      'createdBy': actor.uid,
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': actor.uid,
      'lastAuditId': audit.id,
    });
    batch.set(
      audit,
      _auditEntry(type: 'created', version: 1, actor: actor, to: status.wire),
    );
    await batch.commit();
  }

  /// Corrects the descriptive fields of a draft with an immutable audit event.
  /// Dispatches become read-only for content edits once submitted for pickup.
  Future<void> editDraft({
    required Dispatch dispatch,
    required AppUser actor,
    required String patientName,
    required String pharmacyLocation,
    required String destination,
    required String item,
    required DispatchPriority priority,
    required bool coldChain,
    String? notes,
  }) async {
    if (!actor.role.isStaff) {
      throw StateError('Only dispatch staff can edit a draft.');
    }
    if (dispatch.status != DispatchStatus.draft) {
      throw StateError('Only drafts can be edited.');
    }
    final values = <String, dynamic>{
      'patientName': patientName.trim(),
      'pharmacyLocation': pharmacyLocation.trim(),
      'destination': destination.trim(),
      'item': item.trim(),
      'priority': priority.wire,
      'coldChain': coldChain,
      'notes': notes == null || notes.trim().isEmpty ? null : notes.trim(),
    };
    final ref = _dispatches.doc(dispatch.id);
    await _db.runTransaction((transaction) async {
      final snapshot = await transaction.get(ref);
      if (!snapshot.exists) throw StateError('This draft no longer exists.');
      final current = Dispatch.fromDoc(snapshot);
      _ensureCurrentVersion(dispatch, current);
      if (current.status != DispatchStatus.draft) {
        throw StateError(
          'This dispatch was submitted and can no longer be edited.',
        );
      }
      final changedFields = values.keys
          .where((key) => values[key] != _dispatchField(current, key))
          .join(', ');
      if (changedFields.isEmpty) throw StateError('No changes to save.');

      final audit = ref.collection('audit').doc();
      final version = current.version + 1;
      transaction.update(ref, {
        ...values,
        'version': version,
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': actor.uid,
        'lastAuditId': audit.id,
      });
      transaction.set(
        audit,
        _auditEntry(
          type: 'details_updated',
          version: version,
          actor: actor,
          from: DispatchStatus.draft.wire,
          to: DispatchStatus.draft.wire,
          note: 'Updated fields: $changedFields',
        ),
      );
    });
  }

  Object? _dispatchField(Dispatch dispatch, String key) => switch (key) {
    'patientName' => dispatch.patientName,
    'pharmacyLocation' => dispatch.pharmacyLocation,
    'destination' => dispatch.destination,
    'item' => dispatch.item,
    'priority' => dispatch.priority.wire,
    'coldChain' => dispatch.coldChain,
    'notes' => dispatch.notes,
    _ => null,
  };

  Future<void> transition({
    required Dispatch dispatch,
    required DispatchStatus to,
    required AppUser actor,
    String? reason,
  }) async {
    if (!actor.role.isStaff && actor.role != UserRole.driver) {
      throw StateError('This account cannot update dispatches.');
    }
    final cleanReason = failureReasonForStatus(to, reason);
    await _functions.httpsCallable('transitionDispatch').call({
      'dispatchId': dispatch.id,
      'to': to.wire,
      'expectedVersion': dispatch.version,
      'reason': cleanReason,
    });
  }

  Future<void> assign({
    required Dispatch dispatch,
    required AppUser driver,
    required AppUser actor,
  }) async {
    if (!actor.role.isStaff) {
      throw StateError('Only dispatch staff can assign a driver.');
    }
    if (driver.role != UserRole.driver || !driver.active || !driver.onShift) {
      throw StateError('Choose an active driver who is on shift.');
    }

    await _functions.httpsCallable('assignDispatchDriver').call({
      'dispatchId': dispatch.id,
      'driverId': driver.uid,
      'expectedVersion': dispatch.version,
    });
  }

  void _ensureCurrentVersion(Dispatch expected, Dispatch current) {
    if (current.version != expected.version) {
      throw StateError(
        'This dispatch changed elsewhere. Refresh it before trying again.',
      );
    }
  }

  Map<String, dynamic> _auditEntry({
    required String type,
    required int version,
    required AppUser actor,
    String? from,
    String? to,
    String? note,
  }) => {
    'type': type,
    'version': version,
    'from': from,
    'to': to,
    'note': note,
    'actorId': actor.uid,
    'actorName': actor.displayName,
    'actorRole': actor.role.name,
    'createdAt': FieldValue.serverTimestamp(),
  };

  // Readable, hard to guess. For guaranteed uniqueness use a counter in a Cloud Function.
  String _trackingNumber() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rng = Random.secure();
    final suffix = List.generate(
      5,
      (_) => chars[rng.nextInt(chars.length)],
    ).join();
    final n = DateTime.now();
    final date =
        '${n.year}${n.month.toString().padLeft(2, '0')}${n.day.toString().padLeft(2, '0')}';
    return 'CD-$date-$suffix';
  }
}
