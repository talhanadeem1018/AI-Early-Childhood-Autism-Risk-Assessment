import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Smooth, lightweight animated NurtureSteps formal & medical cartoonic logo.
///
/// Features:
/// - Continuous gentle floating / breathing motion
/// - Cartoon pediatric doctor character with blinking eyes and warm smile
/// - Waving doctor hand & stethoscope medical heartbeat glow
/// - Zero performance overhead using optimized CustomPainter
class AnimatedMedicalLogo extends StatefulWidget {
  const AnimatedMedicalLogo({
    super.key,
    this.size = 44,
    this.showGifBadge = false,
  });

  final double size;
  final bool showGifBadge;

  @override
  State<AnimatedMedicalLogo> createState() => _AnimatedMedicalLogoState();
}

class _AnimatedMedicalLogoState extends State<AnimatedMedicalLogo>
    with TickerProviderStateMixin {
  late final AnimationController _controller;
  late final AnimationController _blinkController;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat(reverse: true);

    _blinkController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3200),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    _blinkController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: Listenable.merge([_controller, _blinkController]),
          builder: (context, _) {
            final bob = math.sin(_controller.value * math.pi) * (widget.size * 0.04);
            final wave = math.sin(_controller.value * math.pi * 2) * 0.16;
            final pulse = 1.0 + math.sin(_controller.value * math.pi) * 0.03;

            final blinkProgress = _blinkController.value;
            final isBlinking = blinkProgress > 0.92 && blinkProgress < 0.98;

            return Transform.translate(
              offset: Offset(0, -bob),
              child: Transform.scale(
                scale: pulse,
                child: SizedBox(
                  width: widget.size,
                  height: widget.size,
                  child: CustomPaint(
                    size: Size.square(widget.size),
                    painter: _MedicalNurseBadgePainter(
                      wave: wave,
                      isBlinking: isBlinking,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _MedicalNurseBadgePainter extends CustomPainter {
  _MedicalNurseBadgePainter({
    required this.wave,
    this.isBlinking = false,
  });

  final double wave;
  final bool isBlinking;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 100.0;
    canvas.save();
    canvas.scale(s);

    // 1. Soft glowing outer medical ring
    canvas.drawCircle(
      const Offset(50, 50),
      47,
      Paint()..color = AppTheme.mintSurface,
    );
    canvas.drawCircle(
      const Offset(50, 50),
      47,
      Paint()
        ..color = AppTheme.primaryTeal.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );

    final teal = Paint()..color = AppTheme.primaryTeal;
    final dark = Paint()..color = AppTheme.deepTeal;
    final white = Paint()..color = Colors.white;
    final skin = Paint()..color = const Color(0xFFFFD1B3);
    final purple = Paint()..color = AppTheme.gentlePurple;

    // 2. Doctor Coat / Torso
    final torso = Path()
      ..moveTo(26, 88)
      ..quadraticBezierTo(30, 56, 50, 56)
      ..quadraticBezierTo(70, 56, 74, 88)
      ..close();
    canvas.drawPath(torso, white);
    canvas.drawPath(
      torso,
      Paint()
        ..color = AppTheme.primaryTeal.withValues(alpha: 0.3)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    // Teal scrub collar
    final collar = Path()
      ..moveTo(40, 56)
      ..lineTo(50, 72)
      ..lineTo(60, 56)
      ..close();
    canvas.drawPath(collar, teal);

    // 3. Stethoscope
    final stethPaint = Paint()
      ..color = dark.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;

    final stethPath = Path()
      ..moveTo(37, 58)
      ..quadraticBezierTo(38, 75, 50, 77)
      ..quadraticBezierTo(62, 75, 63, 58);
    canvas.drawPath(stethPath, stethPaint);
    canvas.drawCircle(const Offset(50, 79), 3.2, purple);
    canvas.drawCircle(const Offset(50, 79), 1.5, white);

    // 4. Waving doctor hand
    canvas.save();
    canvas.translate(71, 64);
    canvas.rotate(wave - 0.28);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-4, -17, 9, 21),
        const Radius.circular(4.5),
      ),
      white,
    );
    canvas.drawCircle(const Offset(0.5, -19), 4.8, skin);
    canvas.restore();

    // 5. Head
    canvas.drawCircle(const Offset(50, 36), 17, skin);

    // Ears
    canvas.drawCircle(const Offset(35, 23), 5.0, skin);
    canvas.drawCircle(const Offset(35, 23), 2.8, Paint()..color = const Color(0xFFFFAB91));
    canvas.drawCircle(const Offset(65, 23), 5.0, skin);
    canvas.drawCircle(const Offset(65, 23), 2.8, Paint()..color = const Color(0xFFFFAB91));

    // Doctor / Nurse Cap
    final capPath = Path()
      ..moveTo(35, 24)
      ..quadraticBezierTo(50, 14, 65, 24)
      ..lineTo(63, 14)
      ..quadraticBezierTo(50, 7, 37, 14)
      ..close();
    canvas.drawPath(capPath, white);

    // Medical Red Cross on Cap
    final crossPaint = Paint()..color = const Color(0xFFE53935);
    canvas.drawRect(const Rect.fromLTWH(48.5, 12, 3, 7), crossPaint);
    canvas.drawRect(const Rect.fromLTWH(46.5, 14, 7, 3), crossPaint);

    // 6. Eyes & Cheeks
    final eyePaint = Paint()..color = const Color(0xFF2E2421);
    if (isBlinking) {
      final blinkPaint = Paint()
        ..color = const Color(0xFF2E2421)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round;
      final bL = Path()..moveTo(42, 35)..quadraticBezierTo(44, 37, 46, 35);
      final bR = Path()..moveTo(54, 35)..quadraticBezierTo(56, 37, 58, 35);
      canvas.drawPath(bL, blinkPaint);
      canvas.drawPath(bR, blinkPaint);
    } else {
      canvas.drawCircle(const Offset(44, 35), 2.4, eyePaint);
      canvas.drawCircle(const Offset(43.3, 34.3), 0.8, white);
      canvas.drawCircle(const Offset(56, 35), 2.4, eyePaint);
      canvas.drawCircle(const Offset(55.3, 34.3), 0.8, white);
    }

    // Rosy Cheeks
    final cheekPaint = Paint()..color = const Color(0xFFFF8A80).withValues(alpha: 0.45);
    canvas.drawCircle(const Offset(40, 39), 2.8, cheekPaint);
    canvas.drawCircle(const Offset(60, 39), 2.8, cheekPaint);

    // Sweet Smile
    final mouthPaint = Paint()
      ..color = const Color(0xFFD32F2F)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    final mouth = Path()
      ..moveTo(46, 41)
      ..quadraticBezierTo(50, 44.5, 54, 41);
    canvas.drawPath(mouth, mouthPaint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MedicalNurseBadgePainter oldDelegate) =>
      oldDelegate.wave != wave || oldDelegate.isBlinking != isBlinking;
}
