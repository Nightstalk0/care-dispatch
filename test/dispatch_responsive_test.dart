import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:samplea/core/theme/app_theme.dart';
import 'package:samplea/features/dispatch/domain/dispatch.dart';
import 'package:samplea/features/dispatch/presentation/dispatch_widgets.dart';

void main() {
  final dispatch = Dispatch(
    id: 'dispatch-1',
    trackingNumber: 'CD-20261218-ABCDE',
    patientName: 'Jordan Lee',
    pharmacyLocation: 'Northside Pharmacy',
    destination: 'Community Health Clinic, 41 West Medical Avenue',
    item: 'Temperature-controlled medication',
    priority: DispatchPriority.emergency,
    coldChain: true,
    status: DispatchStatus.outForDelivery,
    version: 2,
    assignedDriverName: 'Alex Driver',
    createdAt: DateTime(2026, 12, 18, 10),
    updatedAt: DateTime(2026, 12, 18, 11),
  );

  testWidgets('dispatch card remains readable at target breakpoints', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    for (final width in [360.0, 390.0, 768.0, 1280.0, 1440.0]) {
      tester.view.physicalSize = Size(width, 900);
      for (final status in [
        DispatchStatus.pendingPickup,
        DispatchStatus.outForDelivery,
        DispatchStatus.completed,
        DispatchStatus.failed,
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: width - 32,
                  child: DispatchCard(
                    dispatch: Dispatch(
                      id: dispatch.id,
                      trackingNumber: dispatch.trackingNumber,
                      patientName: dispatch.patientName,
                      pharmacyLocation: dispatch.pharmacyLocation,
                      destination: dispatch.destination,
                      item: dispatch.item,
                      priority: dispatch.priority,
                      coldChain: dispatch.coldChain,
                      status: status,
                      version: dispatch.version,
                      assignedDriverName: dispatch.assignedDriverName,
                      createdAt: dispatch.createdAt,
                      updatedAt: dispatch.updatedAt,
                    ),
                    onTap: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(dispatch.trackingNumber), findsOneWidget);
        expect(find.text(status.label), findsOneWidget);
        expect(
          tester.takeException(),
          isNull,
          reason: 'width: $width, status: ${status.label}',
        );
      }
    }
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });
}
