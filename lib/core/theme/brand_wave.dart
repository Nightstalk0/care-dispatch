import 'package:flutter/material.dart';

import 'app_theme.dart';

/// A restrained brand surface for authentication and page introductions.
/// Operational content should remain on a plain, high contrast surface.
class BrandWavePanel extends StatelessWidget {
  const BrandWavePanel({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(AppRadii.panel),
    child: Stack(
      fit: StackFit.expand,
      children: [
        const CustomPaint(painter: _BrandWavePainter()),
        Padding(padding: const EdgeInsets.all(24), child: child),
      ],
    ),
  );
}

class _BrandWavePainter extends CustomPainter {
  const _BrandWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final background = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF0757A8), Color(0xFF087FE8)],
      ).createShader(rect);
    canvas.drawRect(rect, background);

    Path wave(double startY, double controlY, double endY) => Path()
      ..moveTo(size.width * .38, size.height)
      ..lineTo(size.width * .38, size.height * startY)
      ..quadraticBezierTo(
        size.width * .62,
        size.height * controlY,
        size.width,
        size.height * endY,
      )
      ..lineTo(size.width, size.height)
      ..close();

    canvas.drawPath(
      wave(.55, .18, .08),
      Paint()..color = const Color(0xFF65B2FF).withValues(alpha: .58),
    );
    canvas.drawPath(
      wave(.78, .38, .37),
      Paint()..color = const Color(0xFF2994F3).withValues(alpha: .72),
    );
    canvas.drawPath(
      wave(.94, .60, .66),
      Paint()..color = const Color(0xFF0067C8).withValues(alpha: .78),
    );
  }

  @override
  bool shouldRepaint(covariant _BrandWavePainter oldDelegate) => false;
}
