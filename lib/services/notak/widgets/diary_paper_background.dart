import 'package:flutter/material.dart';

/// 0-resource CustomPainter rendering smart scroll-synced notebook paper
/// with baseline-aligned horizontal rules and classic double red margin lines.
class DiaryPaperPainter extends CustomPainter {
  final double lineHeight;
  final double leftMarginOffset;
  final double topOffset;
  final Color paperColor;
  final Color lineCol;
  final Color marginCol;
  final bool showDoubleMargin;
  final bool showRuledLines;
  final ScrollController? scrollController;

  DiaryPaperPainter({
    this.lineHeight = 28.0,
    this.leftMarginOffset = 44.0,
    this.topOffset = 4.0,
    this.paperColor = const Color(0xFF141923),
    this.lineCol = const Color(0xFF263044),
    this.marginCol = const Color(0x88DC2626),
    this.showDoubleMargin = true,
    this.showRuledLines = true,
    this.scrollController,
  }) : super(repaint: scrollController);

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Fill notebook paper background
    final bgPaint = Paint()..color = paperColor;
    canvas.drawRect(Offset.zero & size, bgPaint);

    // 2. Draw smart scroll-synced horizontal ruled lines aligned right beneath text lines
    if (showRuledLines && lineHeight > 0) {
      final scrollOffset = (scrollController != null && scrollController!.hasClients)
          ? scrollController!.offset
          : 0.0;
      final rulePaint = Paint()
        ..color = lineCol
        ..strokeWidth = 0.85
        ..style = PaintingStyle.stroke;

      // Align first rule to baseline bottom of first 28px line box (topOffset + lineHeight - 2.5)
      final firstBaseline = topOffset + lineHeight - 2.5;
      final shift = scrollOffset % lineHeight;
      double y = firstBaseline - shift;
      while (y < 0) {
        y += lineHeight;
      }
      while (y <= size.height) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), rulePaint);
        y += lineHeight;
      }
    }

    // 3. Draw vertical red margin lines on the left (exercise-book style)
    final marginPaint = Paint()
      ..color = marginCol
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    canvas.drawLine(
      Offset(leftMarginOffset, 0),
      Offset(leftMarginOffset, size.height),
      marginPaint,
    );

    if (showDoubleMargin) {
      canvas.drawLine(
        Offset(leftMarginOffset - 3.5, 0),
        Offset(leftMarginOffset - 3.5, size.height),
        marginPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant DiaryPaperPainter oldDelegate) {
    return oldDelegate.lineHeight != lineHeight ||
        oldDelegate.leftMarginOffset != leftMarginOffset ||
        oldDelegate.topOffset != topOffset ||
        oldDelegate.paperColor != paperColor ||
        oldDelegate.lineCol != lineCol ||
        oldDelegate.marginCol != marginCol ||
        oldDelegate.showDoubleMargin != showDoubleMargin ||
        oldDelegate.showRuledLines != showRuledLines ||
        oldDelegate.scrollController != scrollController;
  }
}

/// Container rendering child notes over smart scroll-synced ruled diary paper.
class DiaryPaperBackground extends StatelessWidget {
  final Widget child;
  final double lineHeight;
  final double leftMarginOffset;
  final double topOffset;
  final bool showRuledLines;
  final ScrollController? scrollController;

  const DiaryPaperBackground({
    super.key,
    required this.child,
    this.lineHeight = 28.0,
    this.leftMarginOffset = 44.0,
    this.topOffset = 4.0,
    this.showRuledLines = true,
    this.scrollController,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ClipRect(
      child: CustomPaint(
        painter: DiaryPaperPainter(
          lineHeight: lineHeight,
          leftMarginOffset: leftMarginOffset,
          topOffset: topOffset,
          paperColor: isDark ? const Color(0xFF141923) : const Color(0xFFFDFBF7),
          lineCol: isDark ? const Color(0x5A33415C) : const Color(0x99CBD5E1),
          marginCol: isDark ? const Color(0x77EF4444) : const Color(0x77DC2626),
          showRuledLines: showRuledLines,
          scrollController: scrollController,
        ),
        child: child,
      ),
    );
  }
}
