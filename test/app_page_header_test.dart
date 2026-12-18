import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:samplea/core/theme/app_theme.dart';
import 'package:samplea/core/widgets/app_page_header.dart';

void main() {
  testWidgets('page header adapts actions and breadcrumbs to available width', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    for (final width in [360.0, 768.0, 1280.0]) {
      tester.view.physicalSize = Size(width, 720);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: AppPageHeader(
                title: 'Operations overview',
                subtitle: 'A responsive heading for the current workspace.',
                breadcrumbs: const ['Care Dispatch', 'Operations'],
                actions: [
                  OutlinedButton(onPressed: () {}, child: const Text('Filter')),
                  FilledButton(onPressed: () {}, child: const Text('Create')),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Operations overview'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });
}
