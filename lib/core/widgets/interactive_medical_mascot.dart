import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Interactive, continuous formal & medical cartoonic mascot ("Dr. Nurture").
///
/// Features:
/// - Continuous gentle floating / breathing animation
/// - Expressive face with blinking eyes and warm smile
/// - Continuous waving doctor hand & stethoscope pulse
/// - Interactive tap reaction: spring bounce and pediatric guidance speech bubble
class InteractiveMedicalMascot extends StatefulWidget {
  const InteractiveMedicalMascot({
    super.key,
    this.size = 64,
    this.showSpeechBubble = true,
    this.initialTip,
    this.onTap,
  });

  final double size;
  final bool showSpeechBubble;
  final String? initialTip;
  final VoidCallback? onTap;

  @override
  State<InteractiveMedicalMascot> createState() =>
      _InteractiveMedicalMascotState();
}

class _InteractiveMedicalMascotState extends State<InteractiveMedicalMascot>
    with TickerProviderStateMixin {
  late final AnimationController _floatController;
  late final AnimationController _blinkController;
  late final AnimationController _bounceController;

  bool _bubbleVisible = false;
  int _tipIndex = 0;

  static const List<String> _pediatricTips = [
    'Hi! I am Dr. Nurture 🩺. I am watching over your child\'s developmental steps!',
    'Under 2 years? WHO guidelines recommend zero sedentary screen time! 📱🚫',
    'Interactive talk and eye contact build neural connections every day! 🧸',
    'Tracking milestones early empowers your child to thrive! 🌟',
    'Need quick advice? Tap our AI Guide in the bottom bar anytime! 💬',
  ];

  @override
  void initState() {
    super.initState();
    _floatController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat(reverse: true);

    _blinkController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3200),
    )..repeat();

    _bounceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
  }

  @override
  void dispose() {
    _floatController.dispose();
    _blinkController.dispose();
    _bounceController.dispose();
    super.dispose();
  }

  void _handleTap() {
    _bounceController.forward(from: 0.0);
    setState(() {
      _bubbleVisible = !_bubbleVisible;
      if (_bubbleVisible) {
        _tipIndex = (_tipIndex + 1) % _pediatricTips.length;
      }
    });
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_floatController, _blinkController, _bounceController]),
      builder: (context, _) {
        final floatValue = math.sin(_floatController.value * math.pi);
        final bob = floatValue * (widget.size * 0.06);
        final wave = math.sin(_floatController.value * math.pi * 2) * 0.18;
        final bounce = math.sin(_bounceController.value * math.pi) * 0.15;
        final scale = 1.0 + bounce;

        // Blink logic: eyes close for a brief moment in the cycle
        final blinkProgress = _blinkController.value;
        final isBlinking = blinkProgress > 0.92 && blinkProgress < 0.98;

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (_bubbleVisible && widget.showSpeechBubble)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Material(
                  elevation: 6,
                  borderRadius: BorderRadius.circular(16),
                  color: Colors.white,
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 240),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: AppTheme.primaryTeal.withValues(alpha: 0.3),
                        width: 1.5,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.health_and_safety_rounded,
                          size: 18,
                          color: AppTheme.primaryTeal,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            widget.initialTip ?? _pediatricTips[_tipIndex],
                            style: const TextStyle(
                              fontSize: 12,
                              height: 1.35,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ),
                        InkWell(
                          onTap: () => setState(() => _bubbleVisible = false),
                          child: const Icon(
                            Icons.close_rounded,
                            size: 16,
                            color: Colors.grey,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            Transform.translate(
              offset: Offset(0, -bob),
              child: Transform.scale(
                scale: scale,
                child: GestureDetector(
                  onTap: _handleTap,
                  child: Tooltip(
                    message: 'Dr. Nurture — Tap for developmental guidance',
                    child: Container(
                      width: widget.size,
                      height: widget.size,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: AppTheme.primaryTeal.withValues(alpha: 0.22),
                            blurRadius: 14,
                            spreadRadius: 2,
                            offset: Offset(0, bob + 4),
                          ),
                        ],
                      ),
                      child: CustomPaint(
                        size: Size.square(widget.size),
                        painter: _DoctorMascotPainter(
                          wave: wave,
                          isBlinking: isBlinking,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _DoctorMascotPainter extends CustomPainter {
  _DoctorMascotPainter({
    required this.wave,
    required this.isBlinking,
  });

  final double wave;
  final bool isBlinking;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 100.0;
    canvas.save();
    canvas.scale(s);

    // 1. Soft glowing outer medical ring
    final ringPaint = Paint()
      ..color = AppTheme.mintSurface
      ..style = PaintingStyle.fill;
    canvas.drawCircle(const Offset(50, 50), 48, ringPaint);

    final borderPaint = Paint()
      ..color = AppTheme.primaryTeal.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    canvas.drawCircle(const Offset(50, 50), 48, borderPaint);

    // 2. Doctor Coat (Torso)
    final coatPaint = Paint()..color = Colors.white;
    final coatBorder = Paint()
      ..color = AppTheme.primaryTeal.withValues(alpha: 0.4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    final torso = Path()
      ..moveTo(24, 88)
      ..quadraticBezierTo(28, 56, 50, 56)
      ..quadraticBezierTo(72, 56, 76, 88)
      ..close();
    canvas.drawPath(torso, coatPaint);
    canvas.drawPath(torso, coatBorder);

    // Teal scrub collar inside coat
    final scrubPath = Path()
      ..moveTo(40, 56)
      ..lineTo(50, 72)
      ..lineTo(60, 56)
      ..close();
    canvas.drawPath(scrubPath, Paint()..color = AppTheme.primaryTeal);

    // 3. Stethoscope around neck
    final stethPaint = Paint()
      ..color = AppTheme.deepTeal
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;

    final stethPath = Path()
      ..moveTo(36, 58)
      ..quadraticBezierTo(38, 76, 50, 78)
      ..quadraticBezierTo(62, 76, 64, 58);
    canvas.drawPath(stethPath, stethPaint);

    // Stethoscope bell / chest piece
    canvas.drawCircle(const Offset(50, 80), 3.8, Paint()..color = const Color(0xFFFFB74D));
    canvas.drawCircle(const Offset(50, 80), 2.2, Paint()..color = Colors.white);

    // 4. Waving doctor hand / paw
    canvas.save();
    canvas.translate(72, 64);
    canvas.rotate(wave - 0.25);
    // Arm
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-4, -18, 9, 22),
        const Radius.circular(4.5),
      ),
      Paint()..color = Colors.white,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-4, -18, 9, 22),
        const Radius.circular(4.5),
      ),
      coatBorder,
    );
    // Paw / Hand
    canvas.drawCircle(
      const Offset(0.5, -20),
      5.0,
      Paint()..color = const Color(0xFFFFD1B3),
    );
    canvas.restore();

    // 5. Head (Cartoon Character Face)
    final skinPaint = Paint()..color = const Color(0xFFFFD1B3);
    canvas.drawCircle(const Offset(50, 36), 18, skinPaint);

    // Cute ears
    canvas.drawCircle(const Offset(34, 22), 5.5, skinPaint);
    canvas.drawCircle(const Offset(34, 22), 3.2, Paint()..color = const Color(0xFFFFAB91));
    canvas.drawCircle(const Offset(66, 22), 5.5, skinPaint);
    canvas.drawCircle(const Offset(66, 22), 3.2, Paint()..color = const Color(0xFFFFAB91));

    // Doctor / Nurse Cap
    final capPath = Path()
      ..moveTo(34, 24)
      ..quadraticBezierTo(50, 14, 66, 24)
      ..lineTo(64, 15)
      ..quadraticBezierTo(50, 8, 36, 15)
      ..close();
    canvas.drawPath(capPath, Paint()..color = Colors.white);
    canvas.drawPath(capPath, coatBorder);

    // Medical Red Cross on Cap
    final crossPaint = Paint()..color = const Color(0xFFE53935);
    canvas.drawRect(const Rect.fromLTWH(48.5, 12, 3, 7), crossPaint);
    canvas.drawRect(const Rect.fromLTWH(46.5, 14, 7, 3), crossPaint);

    // 6. Expressive Eyes (Open or Blinking)
    final eyePaint = Paint()..color = const Color(0xFF2E2421);
    if (isBlinking) {
      // Gentle closed curved arc when blinking
      final blinkL = Path()
        ..moveTo(41, 36)
        ..quadraticBezierTo(44, 38, 47, 36);
      final blinkR = Path()
        ..moveTo(53, 36)
        ..quadraticBezierTo(56, 38, 59, 36);
      final blinkPaint = Paint()
        ..color = const Color(0xFF2E2421)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(blinkL, blinkPaint);
      canvas.drawPath(blinkR, blinkPaint);
    } else {
      // Big friendly cartoon eyes with highlight
      canvas.drawCircle(const Offset(44, 35), 2.8, eyePaint);
      canvas.drawCircle(const Offset(43.2, 34.2), 1.0, Paint()..color = Colors.white);

      canvas.drawCircle(const Offset(56, 35), 2.8, eyePaint);
      canvas.drawCircle(const Offset(55.2, 34.2), 1.0, Paint()..color = Colors.white);
    }

    // Cute small button nose
    canvas.drawCircle(const Offset(50, 39), 1.6, Paint()..color = const Color(0xFF8D6E63));

    // Rosy Cheeks
    final cheekPaint = Paint()..color = const Color(0xFFFF8A80).withValues(alpha: 0.5);
    canvas.drawCircle(const Offset(39, 40), 3.2, cheekPaint);
    canvas.drawCircle(const Offset(61, 40), 3.2, cheekPaint);

    // Happy Smiling Mouth
    final mouthPaint = Paint()
      ..color = const Color(0xFFD32F2F)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;

    final mouth = Path()
      ..moveTo(46, 42)
      ..quadraticBezierTo(50, 46, 54, 42);
    canvas.drawPath(mouth, mouthPaint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _DoctorMascotPainter oldDelegate) =>
      oldDelegate.wave != wave || oldDelegate.isBlinking != isBlinking;
}
