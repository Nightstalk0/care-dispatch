import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

enum DispatchPriority {
  routine('routine', 'Routine', 0),
  urgent('urgent', 'Urgent', 1),
  emergency('emergency', 'Emergency', 2);

  const DispatchPriority(this.wire, this.label, this.weight);
  final String wire;
  final String label;
  final int weight;

  static DispatchPriority parse(String? v) =>
      values.firstWhere((p) => p.wire == v, orElse: () => routine);
}

/// Dispatch lifecycle. Mirrored in firestore.rules (validTransition), so keep
/// the two in sync when you change either one.
///
///   draft -> pendingPickup -> outForDelivery -> completed
///                                            -> failed -> pendingPickup (retry)
///   draft | pendingPickup | failed -> cancelled
enum DispatchStatus {
  draft('draft', 'Draft'),
  pendingPickup('pending_pickup', 'Pending pickup'),
  outForDelivery('out_for_delivery', 'Out for delivery'),
  completed('completed', 'Completed'),
  failed('failed', 'Failed'),
  cancelled('cancelled', 'Cancelled');

  const DispatchStatus(this.wire, this.label);
  final String wire;
  final String label;

  static DispatchStatus parse(String? v) =>
      values.firstWhere((s) => s.wire == v, orElse: () => draft);

  /// Moves allowed for admins and dispatchers. The first entry is the "forward" move.
  Set<DispatchStatus> get next => switch (this) {
    DispatchStatus.draft => {
      DispatchStatus.pendingPickup,
      DispatchStatus.cancelled,
    },
    DispatchStatus.pendingPickup => {
      DispatchStatus.outForDelivery,
      DispatchStatus.cancelled,
    },
    DispatchStatus.outForDelivery => {
      DispatchStatus.completed,
      DispatchStatus.failed,
    },
    DispatchStatus.failed => {
      DispatchStatus.pendingPickup,
      DispatchStatus.cancelled,
    },
    DispatchStatus.completed ||
    DispatchStatus.cancelled => const <DispatchStatus>{},
  };

  /// Moves a driver may make on their own assigned dispatches.
  Set<DispatchStatus> get driverNext => switch (this) {
    DispatchStatus.pendingPickup => {DispatchStatus.outForDelivery},
    DispatchStatus.outForDelivery => {
      DispatchStatus.completed,
      DispatchStatus.failed,
    },
    _ => const <DispatchStatus>{},
  };

  bool canMoveTo(DispatchStatus target) => next.contains(target);
  bool get isTerminal => this == completed || this == cancelled;
  bool get isActive => this == pendingPickup || this == outForDelivery;
}

/// Keeps failure notes attached only to failed records and validates their
/// required length before a Firestore write is attempted.
String? failureReasonForStatus(DispatchStatus status, String? reason) {
  if (status != DispatchStatus.failed) return null;
  final value = reason?.trim();
  if (value == null || value.isEmpty || value.length > 300) {
    throw StateError('Enter a failure reason of 1 to 300 characters.');
  }
  return value;
}

@immutable
class Dispatch {
  const Dispatch({
    required this.id,
    required this.trackingNumber,
    required this.patientName,
    required this.pharmacyLocation,
    required this.destination,
    required this.item,
    required this.priority,
    required this.coldChain,
    required this.status,
    required this.version,
    this.notes,
    this.assignedDriverId,
    this.assignedDriverName,
    this.failureReason,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String trackingNumber;
  final String patientName;
  final String pharmacyLocation;
  final String destination;
  final String item;
  final DispatchPriority priority;
  final bool coldChain;
  final DispatchStatus status;
  final int version;
  final String? notes;
  final String? assignedDriverId;
  final String? assignedDriverName;
  final String? failureReason;

  /// Null briefly while the server timestamp of a fresh write is still pending.
  final DateTime? createdAt;
  final DateTime? updatedAt;

  factory Dispatch.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? const <String, dynamic>{};
    DateTime? ts(Object? v) => v is Timestamp ? v.toDate() : null;
    return Dispatch(
      id: doc.id,
      trackingNumber: d['trackingNumber'] as String? ?? doc.id,
      patientName: d['patientName'] as String? ?? '',
      pharmacyLocation: d['pharmacyLocation'] as String? ?? '',
      destination: d['destination'] as String? ?? '',
      item: d['item'] as String? ?? '',
      priority: DispatchPriority.parse(d['priority'] as String?),
      coldChain: d['coldChain'] as bool? ?? false,
      status: DispatchStatus.parse(d['status'] as String?),
      version: (d['version'] as num?)?.toInt() ?? 1,
      notes: d['notes'] as String?,
      assignedDriverId: d['assignedDriverId'] as String?,
      assignedDriverName: d['assignedDriverName'] as String?,
      failureReason: d['failureReason'] as String?,
      createdAt: ts(d['createdAt']),
      updatedAt: ts(d['updatedAt']),
    );
  }
}

/// One row of a dispatch's append-only history.
@immutable
class AuditEvent {
  const AuditEvent({
    required this.id,
    required this.type,
    required this.actorName,
    required this.actorRole,
    this.from,
    this.to,
    this.note,
    this.createdAt,
  });

  final String id;
  final String type; // created | status_changed | assigned
  final String actorName;
  final String actorRole;
  final String? from;
  final String? to;
  final String? note;
  final DateTime? createdAt;

  factory AuditEvent.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? const <String, dynamic>{};
    final created = d['createdAt'];
    return AuditEvent(
      id: doc.id,
      type: d['type'] as String? ?? 'unknown',
      actorName: d['actorName'] as String? ?? 'Unknown',
      actorRole: d['actorRole'] as String? ?? '',
      from: d['from'] as String?,
      to: d['to'] as String?,
      note: d['note'] as String?,
      createdAt: created is Timestamp ? created.toDate() : null,
    );
  }
}
