import 'package:flutter/material.dart';

class StudyGraphPainter extends CustomPainter {
  final List<Map<String, dynamic>> data;
  final bool isDark;

  StudyGraphPainter({
    required this.data,
    this.isDark = true,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;

    const double paddingLeft = 36.0;
    const double paddingRight = 16.0;
    const double paddingTop = 20.0;
    const double paddingBottom = 30.0;

    final double chartWidth = size.width - paddingLeft - paddingRight;
    final double chartHeight = size.height - paddingTop - paddingBottom;

    if (chartWidth <= 0 || chartHeight <= 0) return;

    // Find max value across day, night, and focusRoom opens
    int maxVal = 0;
    for (final item in data) {
      final d = (item['day'] as num?)?.toInt() ?? 0;
      final n = (item['night'] as num?)?.toInt() ?? 0;
      final f = (item['focusRoom'] as num?)?.toInt() ?? 0;
      if (d > maxVal) maxVal = d;
      if (n > maxVal) maxVal = n;
      if (f > maxVal) maxVal = f;
    }
    if (maxVal < 4) maxVal = 4; // minimum y-axis height for good aesthetics

    // Draw horizontal grid lines & Y labels
    final gridPaint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08)
      ..strokeWidth = 1;

    final textStyle = TextStyle(
      color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.45),
      fontSize: 10,
      fontWeight: FontWeight.w600,
    );

    const int steps = 4;
    for (int i = 0; i <= steps; i++) {
      final yVal = (maxVal * i / steps).round();
      final y = paddingTop + chartHeight - (chartHeight * i / steps);

      // Grid line
      canvas.drawLine(
        Offset(paddingLeft, y),
        Offset(size.width - paddingRight, y),
        gridPaint,
      );

      // Y-axis label
      final textSpan = TextSpan(text: '$yVal', style: textStyle);
      final textPainter = TextPainter(
        text: textSpan,
        textDirection: TextDirection.ltr,
      )..layout();
      textPainter.paint(
        canvas,
        Offset(paddingLeft - textPainter.width - 8, y - textPainter.height / 2),
      );
    }

    final int count = data.length;
    final double dx = count > 1 ? chartWidth / (count - 1) : chartWidth;

    final List<Offset> dayPoints = [];
    final List<Offset> nightPoints = [];
    final List<Offset> focusPoints = [];

    for (int i = 0; i < count; i++) {
      final x = paddingLeft + (i * dx);
      final d = (data[i]['day'] as num?)?.toInt() ?? 0;
      final n = (data[i]['night'] as num?)?.toInt() ?? 0;
      final f = (data[i]['focusRoom'] as num?)?.toInt() ?? 0;

      final dy = paddingTop + chartHeight - (chartHeight * d / maxVal);
      final ny = paddingTop + chartHeight - (chartHeight * n / maxVal);
      final fy = paddingTop + chartHeight - (chartHeight * f / maxVal);

      dayPoints.add(Offset(x, dy));
      nightPoints.add(Offset(x, ny));
      focusPoints.add(Offset(x, fy));

      // X-axis label
      final label = data[i]['label']?.toString() ?? '';
      final xSpan = TextSpan(text: label, style: textStyle);
      final xPainter = TextPainter(
        text: xSpan,
        textDirection: TextDirection.ltr,
      )..layout();
      xPainter.paint(
        canvas,
        Offset(x - xPainter.width / 2, size.height - paddingBottom + 8),
      );
    }

    // Helper to draw smooth bezier curve with gradient fill
    void drawSeries(
      List<Offset> points,
      Color strokeColor,
      Color gradientStart,
    ) {
      if (points.isEmpty) return;

      final path = Path();
      path.moveTo(points[0].dx, points[0].dy);

      for (int i = 0; i < points.length - 1; i++) {
        final p0 = points[i];
        final p1 = points[i + 1];
        final cx = (p0.dx + p1.dx) / 2;
        path.cubicTo(cx, p0.dy, cx, p1.dy, p1.dx, p1.dy);
      }

      // Draw gradient fill area under the line
      final fillPath = Path.from(path)
        ..lineTo(points.last.dx, paddingTop + chartHeight)
        ..lineTo(points.first.dx, paddingTop + chartHeight)
        ..close();

      final fillPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            gradientStart.withValues(alpha: 0.25),
            gradientStart.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromLTWH(paddingLeft, paddingTop, chartWidth, chartHeight));

      canvas.drawPath(fillPath, fillPaint);

      // Draw stroke line
      final strokePaint = Paint()
        ..color = strokeColor
        ..strokeWidth = 2.8
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      canvas.drawPath(path, strokePaint);

      // Draw data point circles
      final dotPaint = Paint()..color = strokeColor;
      final innerDotPaint = Paint()..color = isDark ? const Color(0xFF1E293B) : Colors.white;

      for (final p in points) {
        canvas.drawCircle(p, 4.0, dotPaint);
        canvas.drawCircle(p, 2.0, innerDotPaint);
      }
    }

    // Series 1: Day Study (Sun Amber)
    drawSeries(
      dayPoints,
      const Color(0xFFF59E0B),
      const Color(0xFFF59E0B),
    );

    // Series 2: Night Study (Neon Cyan / Indigo)
    drawSeries(
      nightPoints,
      const Color(0xFF06B6D4),
      const Color(0xFF06B6D4),
    );

    // Series 3: Focus Room Opens (Emerald Mint)
    drawSeries(
      focusPoints,
      const Color(0xFF10B981),
      const Color(0xFF10B981),
    );
  }

  @override
  bool shouldRepaint(covariant StudyGraphPainter oldDelegate) {
    return oldDelegate.data != data || oldDelegate.isDark != isDark;
  }
}
