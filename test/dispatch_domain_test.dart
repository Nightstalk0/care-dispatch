import 'package:flutter_test/flutter_test.dart';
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
}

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
