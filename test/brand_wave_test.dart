import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:samplea/core/theme/brand_wave.dart';
import 'package:samplea/core/theme/app_theme.dart';

void main() {
  testWidgets(
    'brand wave renders cleanly at phone, tablet and desktop widths',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      for (final width in [320.0, 400.0, 768.0, 1280.0]) {
        tester.view.physicalSize = Size(width, 720);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: width - 32,
                  height: 180,
                  child: const BrandWavePanel(
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      child: Text('Care Dispatch'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Care Dispatch'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    },
  );
}
