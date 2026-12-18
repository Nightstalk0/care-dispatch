import 'package:flutter_test/flutter_test.dart';
import 'package:samplea/features/auth/domain/app_user.dart';
import 'package:samplea/features/dispatch/domain/auto_assigner.dart';
import 'package:samplea/features/dispatch/domain/dispatch.dart';
import 'package:samplea/features/dispatch/domain/dispatch_filter.dart';

void main() {
  test('allows only documented dispatch lifecycle transitions', () {
    expect(
      DispatchStatus.draft.canMoveTo(DispatchStatus.pendingPickup),
      isTrue,
    );
    expect(DispatchStatus.draft.canMoveTo(DispatchStatus.cancelled), isTrue);
    expect(DispatchStatus.draft.canMoveTo(DispatchStatus.completed), isFalse);
    expect(
      DispatchStatus.outForDelivery.canMoveTo(DispatchStatus.failed),
      isTrue,
    );
    expect(
      DispatchStatus.completed.canMoveTo(DispatchStatus.pendingPickup),
      isFalse,
    );
  });

  test(
    'failure notes are required only for failed status and retry clears them',
    () {
      expect(
        failureReasonForStatus(DispatchStatus.failed, '  No one home  '),
        'No one home',
      );
      expect(
        () => failureReasonForStatus(DispatchStatus.failed, '  '),
        throwsStateError,
      );
      expect(
        failureReasonForStatus(DispatchStatus.pendingPickup, 'stale reason'),
        isNull,
      );
    },
  );

  test('filters dispatches and orders emergency priorities first', () {
    final routine = _dispatch('Routine', DispatchPriority.routine);
    final emergency = _dispatch('Emergency', DispatchPriority.emergency);
    final urgent = _dispatch('Urgent', DispatchPriority.urgent);

    expect(
      const DispatchFilter()
          .apply([routine, emergency, urgent])
          .map((dispatch) => dispatch.item),
      ['Emergency', 'Urgent', 'Routine'],
    );
    expect(
      const DispatchFilter(priorities: {DispatchPriority.emergency})
          .apply([routine, emergency, urgent])
          .map((dispatch) => dispatch.item),
      ['Emergency'],
    );
  });

  test('auto assignment picks the least loaded available driver', () {
    final drivers = [
      _driver('driver-a', 'Alex'),
      _driver('driver-b', 'Blair'),
      _driver('off-shift', 'Casey', onShift: false),
    ];
    final open = [
      for (var i = 0; i < 3; i++) _assigned('driver-a', 'a-$i'),
      _assigned('driver-b', 'b-1'),
    ];

    expect(
      AutoAssigner.pickDriver(
        dispatch: _dispatch('New', DispatchPriority.routine),
        drivers: drivers,
        openDispatches: open,
      )?.uid,
      'driver-b',
    );
  });

  test(
    'routine work respects the load cap while emergencies may exceed it',
    () {
      final drivers = [_driver('driver-a', 'Alex')];
      final open = [
        for (var i = 0; i < AutoAssigner.maxActivePerDriver; i++)
          _assigned('driver-a', 'active-$i'),
      ];

      expect(
        AutoAssigner.pickDriver(
          dispatch: _dispatch('Routine', DispatchPriority.routine),
          drivers: drivers,
          openDispatches: open,
        ),
        isNull,
      );
      expect(
        AutoAssigner.pickDriver(
          dispatch: _dispatch('Emergency', DispatchPriority.emergency),
          drivers: drivers,
          openDispatches: open,
        )?.uid,
        'driver-a',
      );
    },
  );

  test('auto assignment ignores inactive and off-shift drivers', () {
    expect(
      AutoAssigner.pickDriver(
        dispatch: _dispatch('New', DispatchPriority.urgent),
        drivers: [
          _driver('inactive', 'Inactive', active: false),
          _driver('off-shift', 'Off shift', onShift: false),
        ],
        openDispatches: const [],
      ),
      isNull,
    );
  });
}

AppUser _driver(
  String uid,
  String displayName, {
  bool active = true,
  bool onShift = true,
}) => AppUser(
  uid: uid,
  email: '$uid@example.com',
  displayName: displayName,
  role: UserRole.driver,
  active: active,
  onShift: onShift,
);

Dispatch _assigned(String driverId, String id) => Dispatch(
  id: id,
  trackingNumber: id,
  patientName: 'Patient',
  pharmacyLocation: 'Pharmacy',
  destination: 'Clinic',
  item: 'Medication',
  priority: DispatchPriority.routine,
  coldChain: false,
  status: DispatchStatus.pendingPickup,
  version: 1,
  assignedDriverId: driverId,
);

Dispatch _dispatch(String item, DispatchPriority priority) {
  return Dispatch(
    id: item,
    trackingNumber: item,
    patientName: 'Jordan Lee',
    pharmacyLocation: 'North Pharmacy',
    destination: 'North Clinic',
    item: item,
    priority: priority,
    coldChain: false,
    status: DispatchStatus.pendingPickup,
    version: 1,
  );
}
