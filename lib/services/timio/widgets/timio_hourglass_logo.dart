import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../../../core/theme/theme.dart';
import '../../../core/theme/theme_controller.dart';

/// Custom-painted minimalist Hourglass logo for Timio.
/// Reflects live block elapsed progress (`0.0` = full top bulb, `1.0` = fully drained to bottom)
/// and smoothly transitions without using infinite tickers that block widget tests.
class TimioHourglassLogo extends StatelessWidget {
  final double size;
  final double progress;
  final Color accentColor;
  final Color? frameColor;
  final bool isActive;
  final bool isUrgent;

  const TimioHourglassLogo({
    super.key,
    this.size = 48,
    this.progress = 0.35,
    this.accentColor = AppColors.amber,
    this.frameColor,
    this.isActive = false,
    this.isUrgent = false,
  });

  @override
  Widget build(BuildContext context) {
    final clamped = progress.clamp(0.0, 1.0);
    final isDark = ThemeController.instance.isDark;
    final resolvedFrame = frameColor ??
        (isDark ? const Color(0xFFE2E8F0) : const Color(0xFF1E293B));
    final sandColor = isUrgent ? AppColors.rose : accentColor;

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: clamped),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      builder: (context, animatedProgress, _) {
        return SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _TimioHourglassPainter(
              progress: animatedProgress,
              sandColor: sandColor,
              frameColor: resolvedFrame,
              isDark: isDark,
              isActive: isActive,
              isUrgent: isUrgent,
            ),
          ),
        );
      },
    );
  }
}

class _TimioHourglassPainter extends CustomPainter {
  final double progress;
  final Color sandColor;
  final Color frameColor;
  final bool isDark;
  final bool isActive;
  final bool isUrgent;

  _TimioHourglassPainter({
    required this.progress,
    required this.sandColor,
    required this.frameColor,
    required this.isDark,
    required this.isActive,
    required this.isUrgent,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w * 0.5;
    final cy = h * 0.5;

    // 1. Subtle radial ambient halo when active or urgent
    if (isActive || isUrgent) {
      final glowPaint = Paint()
        ..shader = RadialGradient(
          colors: [
            sandColor.withValues(alpha: isUrgent ? 0.28 : 0.22),
            sandColor.withValues(alpha: 0.0),
          ],
        ).createShader(
          Rect.fromCircle(center: Offset(cx, cy), radius: w * 0.52),
        );
      canvas.drawCircle(Offset(cx, cy), w * 0.52, glowPaint);
    }

    // Geometry coordinates
    final capMarginX = w * 0.16;
    final capHeight = math.max(2.4, h * 0.075);
    final topCapY = h * 0.06;
    final botCapY = h * 0.94 - capHeight;

    final bulbTopY = topCapY + capHeight;
    final bulbBotY = botCapY;
    final bulbLeftX = w * 0.23;
    final bulbRightX = w * 0.77;
    final neckHalf = math.max(1.8, w * 0.042);

    // 2. Sculpted upper & lower glass bulb paths
    final upperBulb = Path()
      ..moveTo(bulbLeftX, bulbTopY)
      ..lineTo(bulbRightX, bulbTopY)
      ..cubicTo(
        bulbRightX,
        bulbTopY + (cy - bulbTopY) * 0.58,
        cx + neckHalf * 2.2,
        cy - (cy - bulbTopY) * 0.22,
        cx + neckHalf,
        cy,
      )
      ..lineTo(cx - neckHalf, cy)
      ..cubicTo(
        cx - neckHalf * 2.2,
        cy - (cy - bulbTopY) * 0.22,
        bulbLeftX,
        bulbTopY + (cy - bulbTopY) * 0.58,
        bulbLeftX,
        bulbTopY,
      )
      ..close();

    final lowerBulb = Path()
      ..moveTo(cx - neckHalf, cy)
      ..lineTo(cx + neckHalf, cy)
      ..cubicTo(
        cx + neckHalf * 2.2,
        cy + (bulbBotY - cy) * 0.22,
        bulbRightX,
        bulbBotY - (bulbBotY - cy) * 0.58,
        bulbRightX,
        bulbBotY,
      )
      ..lineTo(bulbLeftX, bulbBotY)
      ..cubicTo(
        bulbLeftX,
        bulbBotY - (bulbBotY - cy) * 0.58,
        cx - neckHalf * 2.2,
        cy + (bulbBotY - cy) * 0.22,
        cx - neckHalf,
        cy,
      )
      ..close();

    // Soft glass chamber backdrop
    final glassFill = Paint()
      ..color = (isDark ? Colors.white : const Color(0xFF0F172A))
          .withValues(alpha: isDark ? 0.06 : 0.05)
      ..style = PaintingStyle.fill;
    canvas.drawPath(upperBulb, glassFill);
    canvas.drawPath(lowerBulb, glassFill);

    // 3. Upper sand volume (drains from top down as progress goes 0 -> 1)
    final remaining = (1.0 - progress).clamp(0.0, 1.0);
    if (remaining > 0.02) {
      canvas.save();
      canvas.clipPath(upperBulb);
      final upperHeight = cy - bulbTopY;
      // Non-linear height curve looks more faithful to a tapered bulb
      final fillHeight = upperHeight * math.pow(remaining, 0.72);
      final sandTop = cy - fillHeight;
      final upperSandRect = Rect.fromLTRB(
        bulbLeftX - 2,
        sandTop,
        bulbRightX + 2,
        cy + 1,
      );
      final upperSandPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(sandColor, Colors.white, 0.28)!,
            sandColor,
          ],
        ).createShader(upperSandRect);

      // Gentle meniscus dip at the center when draining
      final sandPath = Path()
        ..moveTo(bulbLeftX - 2, sandTop)
        ..quadraticBezierTo(
          cx,
          sandTop + (isActive ? upperHeight * 0.08 : 0.0),
          bulbRightX + 2,
          sandTop,
        )
        ..lineTo(bulbRightX + 2, cy + 1)
        ..lineTo(bulbLeftX - 2, cy + 1)
        ..close();
      canvas.drawPath(sandPath, upperSandPaint);
      canvas.restore();
    }

    // 4. Lower sand mound (grows upward as progress goes 0 -> 1)
    if (progress > 0.02) {
      canvas.save();
      canvas.clipPath(lowerBulb);
      final lowerHeight = bulbBotY - cy;
      final moundHeight = lowerHeight * math.pow(progress, 0.78);
      final baseTop = bulbBotY - moundHeight;
      final peakLift =
          (lowerHeight * 0.14) * math.sin(progress * math.pi).clamp(0.0, 1.0);

      final lowerSandRect = Rect.fromLTRB(
        bulbLeftX - 2,
        baseTop - peakLift,
        bulbRightX + 2,
        bulbBotY + 1,
      );
      final lowerSandPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(sandColor, Colors.white, 0.22)!,
            sandColor,
            Color.lerp(sandColor, Colors.black, 0.18)!,
          ],
        ).createShader(lowerSandRect);

      final moundPath = Path()
        ..moveTo(bulbLeftX - 2, bulbBotY + 1)
        ..lineTo(bulbLeftX - 2, baseTop + peakLift * 0.45)
        ..quadraticBezierTo(
          cx,
          baseTop - peakLift,
          bulbRightX + 2,
          baseTop + peakLift * 0.45,
        )
        ..lineTo(bulbRightX + 2, bulbBotY + 1)
        ..close();
      canvas.drawPath(moundPath, lowerSandPaint);
      canvas.restore();
    }

    // 5. Fine falling sand stream through the waist when active
    if (isActive && remaining > 0.03) {
      final streamPaint = Paint()
        ..color = Color.lerp(sandColor, Colors.white, 0.35)!
        ..strokeWidth = math.max(1.2, w * 0.032)
        ..strokeCap = StrokeCap.round;
      final lowerHeight = bulbBotY - cy;
      final streamEndY = bulbBotY - (lowerHeight * math.pow(progress, 0.78));
      canvas.drawLine(
        Offset(cx, cy - 1),
        Offset(cx, math.max(cy + 2, streamEndY)),
        streamPaint,
      );
    }

    // 6. Crisp glass outline
    final strokeW = math.max(1.5, w * 0.044);
    final outlinePaint = Paint()
      ..color = frameColor.withValues(alpha: 0.90)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(upperBulb, outlinePaint);
    canvas.drawPath(lowerBulb, outlinePaint);

    // Subtle glass specular highlight on left shoulder
    final highlightPaint = Paint()
      ..color = Colors.white.withValues(alpha: isDark ? 0.34 : 0.65)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.0, strokeW * 0.45)
      ..strokeCap = StrokeCap.round;
    final sheen = Path()
      ..moveTo(bulbLeftX + w * 0.06, bulbTopY + (cy - bulbTopY) * 0.16)
      ..quadraticBezierTo(
        bulbLeftX + w * 0.07,
        bulbTopY + (cy - bulbTopY) * 0.46,
        cx - neckHalf * 2.2,
        cy - (cy - bulbTopY) * 0.24,
      );
    canvas.drawPath(sheen, highlightPaint);

    // 7. Precision top & bottom hourglass caps with accent trim
    final capPaint = Paint()
      ..color = frameColor
      ..style = PaintingStyle.fill;
    final capRadius = Radius.circular(capHeight * 0.48);

    final topCap = RRect.fromRectAndRadius(
      Rect.fromLTWH(capMarginX, topCapY, w - capMarginX * 2, capHeight),
      capRadius,
    );
    final botCap = RRect.fromRectAndRadius(
      Rect.fromLTWH(capMarginX, botCapY, w - capMarginX * 2, capHeight),
      capRadius,
    );
    canvas.drawRRect(topCap, capPaint);
    canvas.drawRRect(botCap, capPaint);

    // Fine accent bar inset on each cap for signature Timio flair
    final accentBarPaint = Paint()
      ..color = sandColor
      ..strokeWidth = math.max(1.1, capHeight * 0.34)
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(capMarginX + w * 0.14, topCapY + capHeight * 0.5),
      Offset(w - capMarginX - w * 0.14, topCapY + capHeight * 0.5),
      accentBarPaint,
    );
    canvas.drawLine(
      Offset(capMarginX + w * 0.14, botCapY + capHeight * 0.5),
      Offset(w - capMarginX - w * 0.14, botCapY + capHeight * 0.5),
      accentBarPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _TimioHourglassPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.sandColor != sandColor ||
        oldDelegate.frameColor != frameColor ||
        oldDelegate.isDark != isDark ||
        oldDelegate.isActive != isActive ||
        oldDelegate.isUrgent != isUrgent;
  }
}

