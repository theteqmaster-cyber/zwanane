import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../../../core/theme/theme.dart';

/// HD, calm custom-painted 3-Day Reading & Study Pulse Graph delivered directly
/// as a visual media card inside Uplite chat bubbles.
class Uplite3DayGraphCard extends StatelessWidget {
  final Map<String, dynamic> payload;

  const Uplite3DayGraphCard({super.key, required this.payload});

  @override
  Widget build(BuildContext context) {
    final rawDays = (payload['days'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final totalReads = (payload['total_reads'] as num?)?.toInt() ?? 0;
    final totalNotes = (payload['total_notes'] as num?)?.toInt() ?? 0;
    final totalFocus = (payload['total_focus'] as num?)?.toInt() ?? 0;

    final points = rawDays.isNotEmpty
        ? rawDays
        : const [
            {'label': '2d ago', 'reads': 0, 'notes': 0, 'focus': 0},
            {'label': 'Yesterday', 'reads': 0, 'notes': 0, 'focus': 0},
            {'label': 'Today', 'reads': 0, 'notes': 0, 'focus': 0},
          ];

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFF0F172A),
            AppColors.cyan.withValues(alpha: 0.14),
            AppColors.okumPurple.withValues(alpha: 0.14),
          ],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cyan.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_graph_rounded, size: 15, color: AppColors.cyan),
              const SizedBox(width: 6),
              const Text(
                '3-DAY READING & STUDY PULSE',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.7,
                  color: AppColors.cyan,
                ),
              ),
              const Spacer(),
              Text(
                '${totalReads + totalNotes + totalFocus} actions',
                style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 112,
            width: double.infinity,
            child: CustomPaint(
              painter: _Uplite3DayPainter(days: points),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: points
                .map((d) => Text(
                      (d['label'] as String?) ?? '',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                    ))
                .toList(),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 6,
            children: [
              _legendPill('Docs Read', totalReads, AppColors.cyan),
              _legendPill('Notes', totalNotes, AppColors.okumPurpleLight),
              _legendPill('Focus Room', totalFocus, AppColors.emerald),
            ],
          ),
        ],
      ),
    );
  }

  Widget _legendPill(String label, int val, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 5),
          Text(
            '$label: $val',
            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: color),
          ),
        ],
      ),
    );
  }
}

class _Uplite3DayPainter extends CustomPainter {
  final List<Map<String, dynamic>> days;

  _Uplite3DayPainter({required this.days});

  @override
  void paint(Canvas canvas, Size size) {
    final reads = days.map((d) => ((d['reads'] as num?)?.toDouble() ?? 0.0)).toList();
    final notes = days.map((d) => ((d['notes'] as num?)?.toDouble() ?? 0.0)).toList();
    final focus = days.map((d) => ((d['focus'] as num?)?.toDouble() ?? 0.0)).toList();

    final maxVal = math.max(
      3.0,
      [...reads, ...notes, ...focus].fold<double>(0.0, math.max),
    );

    // Subtle horizontal gridlines
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..strokeWidth = 1;
    for (int g = 0; g <= 3; g++) {
      final y = size.height * (g / 3);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    void drawSeries(List<double> vals, Color color, {bool fillArea = false}) {
      if (vals.isEmpty) return;
      final n = vals.length;
      final padX = 18.0;
      final usableW = math.max(1.0, size.width - padX * 2);
      final pts = List.generate(n, (i) {
        final x = n == 1 ? size.width / 2 : padX + (usableW * i / (n - 1));
        final y = size.height - 10 - ((vals[i] / maxVal) * (size.height - 22));
        return Offset(x, y);
      });

      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (int i = 0; i < pts.length - 1; i++) {
        final p0 = pts[i];
        final p1 = pts[i + 1];
        final cx = (p0.dx + p1.dx) / 2;
        path.cubicTo(cx, p0.dy, cx, p1.dy, p1.dx, p1.dy);
      }

      if (fillArea) {
        final area = Path.from(path)
          ..lineTo(pts.last.dx, size.height)
          ..lineTo(pts.first.dx, size.height)
          ..close();
        canvas.drawPath(
          area,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [color.withValues(alpha: 0.28), color.withValues(alpha: 0.0)],
            ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
        );
      }

      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..strokeWidth = 2.4
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );

      for (final p in pts) {
        canvas.drawCircle(p, 4.2, Paint()..color = color);
        canvas.drawCircle(p, 2.0, Paint()..color = const Color(0xFF0F172A));
      }
    }

    drawSeries(reads, AppColors.cyan, fillArea: true);
    drawSeries(notes, AppColors.okumPurpleLight);
    drawSeries(focus, AppColors.emerald);
  }

  @override
  bool shouldRepaint(covariant _Uplite3DayPainter oldDelegate) => true;
}
