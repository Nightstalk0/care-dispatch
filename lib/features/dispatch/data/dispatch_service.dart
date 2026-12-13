import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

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
  if (e is StateError) return e.message;
  return 'Something went wrong. Try again.';
}

/// All dispatch reads and writes. Every write is a batch containing the change
/// plus an audit entry; firestore.rules rejects any write that lacks one.
class DispatchService {
  DispatchService({FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _dispatches =>
      _db.collection('dispatches');

  /// Staff see everything (latest 300). Drivers only get their own assignments,
  /// which is also what the security rules require for a driver's query.
  Stream<List<Dispatch>> watchDispatches(AppUser actor) {
    final Query<Map<String, dynamic>> query = actor.role == UserRole.driver
        ? _dispatches.where('assignedDriverId', isEqualTo: actor.uid)
        : _dispatches.orderBy('createdAt', descending: true).limit(300);
    return query.snapshots().map((s) => s.docs.map(Dispatch.fromDoc).toList());
  }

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

  Future<void> transition({
    required Dispatch dispatch,
    required DispatchStatus to,
    required AppUser actor,
    String? reason,
  }) async {
    if (!dispatch.status.canMoveTo(to) &&
        !(actor.role == UserRole.driver &&
            dispatch.status.driverNext.contains(to))) {
      throw StateError(
        'A dispatch cannot move from ${dispatch.status.label} to ${to.label}.',
      );
    }
    final ref = _dispatches.doc(dispatch.id);
    final audit = ref.collection('audit').doc();
    final version = dispatch.version + 1;

    final batch = _db.batch();
    batch.update(ref, {
      'status': to.wire,
      'version': version,
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': actor.uid,
      'lastAuditId': audit.id,
      'failureReason': ?reason,
    });
    batch.set(
      audit,
      _auditEntry(
        type: 'status_changed',
        version: version,
        actor: actor,
        from: dispatch.status.wire,
        to: to.wire,
        note: reason,
      ),
    );
    await batch.commit();
  }

  Future<void> assign({
    required Dispatch dispatch,
    required AppUser driver,
    required AppUser actor,
  }) async {
    final ref = _dispatches.doc(dispatch.id);
    final audit = ref.collection('audit').doc();
    final version = dispatch.version + 1;

    final batch = _db.batch();
    batch.update(ref, {
      'assignedDriverId': driver.uid,
      'assignedDriverName': driver.displayName,
      'version': version,
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': actor.uid,
      'lastAuditId': audit.id,
    });
    batch.set(
      audit,
      _auditEntry(
        type: 'assigned',
        version: version,
        actor: actor,
        from: dispatch.assignedDriverName,
        to: driver.displayName,
      ),
    );
    await batch.commit();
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
