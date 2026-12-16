import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../../../core/theme/theme.dart';
import 'timio_analytics_models.dart';

// ============================================================================
// SHARED COLOR & ICON RESOLVERS FOR ZERO-REBUILD BLUEPRINTS
// ============================================================================

Color resolveAnalyticsColor(String token) {
  final clean = token.trim().toLowerCase();
  switch (clean) {
    case 'amber':
    case 'gold':
    case 'orange':
      return AppColors.amber;
    case 'cyan':
    case 'teal':
    case 'blue':
      return AppColors.cyan;
    case 'mint':
    case 'green':
    case 'emerald':
      return AppColors.mint;
    case 'indigo':
      return AppColors.indigo;
    case 'purple':
    case 'violet':
    case 'okum':
      return AppColors.okumPurple;
    case 'rose':
    case 'red':
    case 'coral':
    case 'madness':
      return AppColors.rose;
    case 'pink':
    case 'magenta':
      return AppColors.pink;
    case 'slate':
    case 'gray':
    case 'grey':
    case 'muted':
      return AppColors.textMuted;
  }
  // Support custom #RRGGBB or #AARRGGBB hex tokens in future curated editions
  if (clean.startsWith('#')) {
    final hex = clean.substring(1);
    final normalized = hex.length == 6 ? 'ff$hex' : hex;
    final parsed = int.tryParse(normalized, radix: 16);
    if (parsed != null) return Color(parsed);
  }
  return AppColors.cyan;
}

IconData resolveAnalyticsIcon(String token) {
  switch (token.trim().toLowerCase()) {
    case 'bolt':
    case 'energy':
      return Icons.bolt_rounded;
    case 'clock':
    case 'time':
    case 'hourglass':
      return Icons.hourglass_bottom_rounded;
    case 'fire':
    case 'madness':
    case 'flame':
      return Icons.local_fire_department_rounded;
    case 'study':
    case 'book':
      return Icons.menu_book_rounded;
    case 'code':
    case 'build':
      return Icons.code_rounded;
    case 'school':
    case 'lecture':
      return Icons.school_rounded;
    case 'rest':
    case 'sleep':
      return Icons.self_improvement_rounded;
    case 'warn':
    case 'warning':
    case 'alert':
      return Icons.warning_amber_rounded;
    case 'check':
    case 'win':
    case 'verified':
      return Icons.verified_rounded;
    case 'focus':
    case 'room':
      return Icons.spa_rounded;
    case 'doc':
    case 'ulwazi':
      return Icons.description_rounded;
    case 'note':
    case 'notak':
      return Icons.edit_note_rounded;
    case 'brain':
    case 'ai':
    case 'focusy':
      return Icons.psychology_rounded;
    case 'target':
    case 'goal':
      return Icons.track_changes_rounded;
    case 'shield':
    case 'integrity':
      return Icons.shield_rounded;
    case 'leak':
    case 'bug':
      return Icons.water_drop_rounded;
    case 'game':
    case 'gaming':
      return Icons.sports_esports_rounded;
    case 'chart':
    case 'insights':
    default:
      return Icons.insights_rounded;
  }
}

/// Dispatcher rendering any [AnalyticsSection] into its interactive native widget.
class AnalyticsSectionCard extends StatelessWidget {
  final AnalyticsSection section;

  const AnalyticsSectionCard({super.key, required this.section});

  @override
  Widget build(BuildContext context) {
    final accent = resolveAnalyticsColor(section.accent);

    // KPI strips look crispest when rendered as clean standalone tiles (no double card border)
    if (section.type == 'kpi_strip') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (section.title.isNotEmpty) ...[
            _SectionHeaderRow(section: section, accent: accent),
            const SizedBox(height: 10),
          ],
          AnalyticsKpiStrip(data: section.data),
          if (section.footnote.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              section.footnote,
              style: TextStyle(fontSize: 11, color: AppColors.textMuted),
            ),
          ],
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.90),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: accent.withValues(alpha: 0.24),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.14),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (section.title.isNotEmpty) ...[
            _SectionHeaderRow(section: section, accent: accent),
            const SizedBox(height: 14),
          ],
          _buildBody(),
          if (section.footnote.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 13.5,
                    color: AppColors.textMuted,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      section.footnote,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.35,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBody() {
    switch (section.type) {
      case 'donut_pie':
        return AnalyticsDonutPieChart(data: section.data);
      case 'bar_chart':
        return AnalyticsBarChart(data: section.data);
      case 'line_area_chart':
        return AnalyticsLineAreaChart(data: section.data);
      case 'radial_gauges':
        return AnalyticsRadialGauges(data: section.data);
      case 'hour_heatmap':
        return AnalyticsHourHeatmap(data: section.data);
      case 'comparison_split':
        return AnalyticsComparisonSplit(data: section.data);
      case 'callout_grid':
        return AnalyticsCalloutGrid(data: section.data);
      case 'ranked_table':
        return AnalyticsRankedTable(data: section.data);
      case 'timeline_story':
        return AnalyticsTimelineStory(data: section.data);
      default:
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            'Unsupported visual block type "${section.type}" in this build — update Zwanane to unlock this widget.',
            style: TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
        );
    }
  }
}

class _SectionHeaderRow extends StatelessWidget {
  final AnalyticsSection section;
  final Color accent;

  const _SectionHeaderRow({required this.section, required this.accent});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 4,
          height: section.subtitle.isNotEmpty ? 32 : 20,
          margin: const EdgeInsets.only(top: 2, right: 10),
          decoration: BoxDecoration(
            color: accent,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                section.title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                  color: AppColors.textPrimary,
                ),
              ),
              if (section.subtitle.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  section.subtitle,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.3,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (section.badge.isNotEmpty) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: accent.withValues(alpha: 0.35)),
            ),
            child: Text(
              section.badge,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
                color: accent,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

// ============================================================================
// 1. KPI STRIP WITH OPTIONAL SPARKLINES (`kpi_strip`)
// ============================================================================

class AnalyticsKpiStrip extends StatelessWidget {
  final Map<String, dynamic> data;

  const AnalyticsKpiStrip({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final rawItems = data['items'] as List<dynamic>? ?? const [];
    final items = rawItems
        .whereType<Map<String, dynamic>>()
        .map(KpiItem.fromJson)
        .toList();
    if (items.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final cols = width >= 960
            ? math.min(items.length, 4)
            : (width >= 560 ? 2 : 1);
        const spacing = 10.0;
        final cardWidth = (width - spacing * (cols - 1)) / cols;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: items.map((item) {
            final color = resolveAnalyticsColor(item.color);
            final deltaColor = switch (item.deltaTone) {
              'good' => AppColors.mint,
              'warn' => AppColors.amber,
              'bad' => AppColors.rose,
              _ => AppColors.textSecondary,
            };

            return SizedBox(
              width: cardWidth,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.surface.withValues(alpha: 0.90),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: color.withValues(alpha: 0.25)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Icon(
                            resolveAnalyticsIcon(item.icon),
                            size: 15,
                            color: color,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            item.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                        if (item.delta.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: deltaColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              item.delta,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: deltaColor,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Flexible(
                                child: Text(
                                  item.value,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: -0.6,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ),
                              if (item.unit.isNotEmpty) ...[
                                const SizedBox(width: 4),
                                Text(
                                  item.unit,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: color,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (item.sparkline.length >= 2)
                          SizedBox(
                            width: 68,
                            height: 26,
                            child: CustomPaint(
                              painter: _MiniSparklinePainter(
                                values: item.sparkline,
                                color: color,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (item.sublabel.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        item.sublabel,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.25,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }
}

class _MiniSparklinePainter extends CustomPainter {
  final List<double> values;
  final Color color;

  _MiniSparklinePainter({required this.values, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final minV = values.reduce(math.min);
    final maxV = values.reduce(math.max);
    final range = (maxV - minV) <= 0.0001 ? 1.0 : (maxV - minV);

    final path = Path();
    final fill = Path();
    for (int i = 0; i < values.length; i++) {
      final x = (i / (values.length - 1)) * size.width;
      final norm = (values[i] - minV) / range;
      final y = size.height - 3 - norm * (size.height - 6);
      if (i == 0) {
        path.moveTo(x, y);
        fill.moveTo(x, size.height);
        fill.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        fill.lineTo(x, y);
      }
    }
    fill.lineTo(size.width, size.height);
    fill.close();

    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: 0.30),
            color.withValues(alpha: 0.0),
          ],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = 1.9
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _MiniSparklinePainter oldDelegate) =>
      oldDelegate.values != values || oldDelegate.color != color;
}

// ============================================================================
// 2. INTERACTIVE DONUT / PIE CHART (`donut_pie`)
// ============================================================================

class AnalyticsDonutPieChart extends StatefulWidget {
  final Map<String, dynamic> data;

  const AnalyticsDonutPieChart({super.key, required this.data});

  @override
  State<AnalyticsDonutPieChart> createState() => _AnalyticsDonutPieChartState();
}

class _AnalyticsDonutPieChartState extends State<AnalyticsDonutPieChart> {
  int _selectedIndex = -1;

  @override
  Widget build(BuildContext context) {
    final rawSlices = widget.data['slices'] as List<dynamic>? ?? const [];
    final slices = rawSlices
        .whereType<Map<String, dynamic>>()
        .map(DonutSlice.fromJson)
        .where((s) => s.value > 0)
        .toList();
    if (slices.isEmpty) {
      return Text(
        'No slice data in this edition.',
        style: TextStyle(fontSize: 12, color: AppColors.textMuted),
      );
    }

    final total = slices.fold<double>(0, (s, e) => s + e.value);
    final unit = widget.data['unit']?.toString() ?? 'h';
    final centerValue =
        widget.data['center_value']?.toString() ?? '${total.toStringAsFixed(1)}$unit';
    final centerLabel = widget.data['center_label']?.toString() ?? 'Total';
    final isPie = widget.data['style']?.toString() == 'pie';

    final selected = (_selectedIndex >= 0 && _selectedIndex < slices.length)
        ? slices[_selectedIndex]
        : null;
    final selectedPct = selected != null && total > 0
        ? (selected.value / total) * 100
        : 0.0;

    final donutVisual = SizedBox(
      width: 192,
      height: 192,
      child: GestureDetector(
        onTapUp: (details) {
          final center = const Offset(96, 96);
          final dx = details.localPosition.dx - center.dx;
          final dy = details.localPosition.dy - center.dy;
          final dist = math.sqrt(dx * dx + dy * dy);
          if (dist < (isPie ? 0 : 42) || dist > 96) {
            setState(() => _selectedIndex = -1);
            return;
          }
          var angle = math.atan2(dy, dx) + math.pi / 2;
          if (angle < 0) angle += 2 * math.pi;
          double cursor = 0;
          for (int i = 0; i < slices.length; i++) {
            final sweep = (slices[i].value / total) * 2 * math.pi;
            if (angle >= cursor && angle <= cursor + sweep) {
              setState(() => _selectedIndex = _selectedIndex == i ? -1 : i);
              return;
            }
            cursor += sweep;
          }
        },
        child: Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              size: const Size(192, 192),
              painter: _DonutPiePainter(
                slices: slices,
                total: total,
                selectedIndex: _selectedIndex,
                isPie: isPie,
              ),
            ),
            if (!isPie)
              SizedBox(
                width: 98,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      selected != null
                          ? '${selectedPct.toStringAsFixed(0)}%'
                          : centerValue,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        color: selected != null
                            ? resolveAnalyticsColor(selected.color)
                            : AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      selected != null ? selected.label : centerLabel,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );

    final legendColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...List.generate(slices.length, (i) {
          final s = slices[i];
          final pct = total > 0 ? (s.value / total) * 100 : 0.0;
          final c = resolveAnalyticsColor(s.color);
          final active = _selectedIndex == i;
          final valText = s.displayValue.isNotEmpty
              ? s.displayValue
              : '${s.value.toStringAsFixed(1)}$unit';

          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => setState(
                () => _selectedIndex = _selectedIndex == i ? -1 : i,
              ),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: active
                      ? c.withValues(alpha: 0.16)
                      : AppColors.surfaceElevated.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: active ? c.withValues(alpha: 0.55) : Colors.transparent,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: c,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            s.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight:
                                  active ? FontWeight.w800 : FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          valText,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: c,
                          ),
                        ),
                        const SizedBox(width: 6),
                        SizedBox(
                          width: 36,
                          child: Text(
                            '${pct.toStringAsFixed(0)}%',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (active && s.note.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        s.blockCount > 0
                            ? '${s.blockCount} blocks • ${s.note}'
                            : s.note,
                        style: TextStyle(
                          fontSize: 10.5,
                          height: 1.3,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 460) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              donutVisual,
              const SizedBox(width: 18),
              Expanded(child: legendColumn),
            ],
          );
        }
        return Column(
          children: [
            Center(child: donutVisual),
            const SizedBox(height: 14),
            legendColumn,
          ],
        );
      },
    );
  }
}

class _DonutPiePainter extends CustomPainter {
  final List<DonutSlice> slices;
  final double total;
  final int selectedIndex;
  final bool isPie;

  _DonutPiePainter({
    required this.slices,
    required this.total,
    required this.selectedIndex,
    required this.isPie,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (total <= 0) return;
    final center = Offset(size.width / 2, size.height / 2);
    final baseRadius = math.min(size.width, size.height) / 2 - 12;
    final strokeWidth = isPie ? baseRadius : 28.0;
    final gapRad = slices.length > 1 ? 0.025 : 0.0;

    double startAngle = -math.pi / 2;
    for (int i = 0; i < slices.length; i++) {
      final slice = slices[i];
      final rawSweep = (slice.value / total) * 2 * math.pi;
      final sweep = math.max(0.015, rawSweep - gapRad);
      final color = resolveAnalyticsColor(slice.color);
      final isSelected = i == selectedIndex;
      final isDimmed = selectedIndex >= 0 && !isSelected;

      final radius = isSelected ? baseRadius + 4 : baseRadius;
      final drawColor = isDimmed ? color.withValues(alpha: 0.32) : color;

      if (isSelected) {
        final glowPaint = Paint()
          ..color = color.withValues(alpha: 0.25)
          ..style = isPie ? PaintingStyle.fill : PaintingStyle.stroke
          ..strokeWidth = strokeWidth + 8
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
        if (isPie) {
          canvas.drawArc(
            Rect.fromCircle(center: center, radius: radius + 2),
            startAngle,
            sweep,
            true,
            glowPaint,
          );
        } else {
          canvas.drawArc(
            Rect.fromCircle(center: center, radius: radius - strokeWidth / 2),
            startAngle,
            sweep,
            false,
            glowPaint,
          );
        }
      }

      final paint = Paint()
        ..color = drawColor
        ..style = isPie ? PaintingStyle.fill : PaintingStyle.stroke
        ..strokeWidth = isSelected ? strokeWidth + 3 : strokeWidth
        ..strokeCap = StrokeCap.butt;

      if (isPie) {
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: radius),
          startAngle,
          sweep,
          true,
          paint,
        );
      } else {
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: radius - strokeWidth / 2),
          startAngle,
          sweep,
          false,
          paint,
        );
      }

      startAngle += rawSweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPiePainter oldDelegate) =>
      oldDelegate.slices != slices ||
      oldDelegate.selectedIndex != selectedIndex ||
      oldDelegate.isPie != isPie;
}

// ============================================================================
// 3. INTERACTIVE BAR CHART — VERTICAL / HORIZONTAL / STACKED / GROUPED (`bar_chart`)
// ============================================================================

class AnalyticsBarChart extends StatefulWidget {
  final Map<String, dynamic> data;

  const AnalyticsBarChart({super.key, required this.data});

  @override
  State<AnalyticsBarChart> createState() => _AnalyticsBarChartState();
}

class _AnalyticsBarChartState extends State<AnalyticsBarChart> {
  int _selectedIdx = -1;

  @override
  Widget build(BuildContext context) {
    final labels = (widget.data['labels'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList();
    final rawSeries = widget.data['series'] as List<dynamic>? ?? const [];
    final series = rawSeries
        .whereType<Map<String, dynamic>>()
        .map(ChartSeries.fromJson)
        .toList();
    final unit = widget.data['unit']?.toString() ?? 'h';
    final orientation = widget.data['orientation']?.toString() ?? 'vertical';
    final mode = widget.data['mode']?.toString() ??
        (series.length > 1 ? 'stacked' : 'single');

    if (labels.isEmpty || series.isEmpty) {
      return Text(
        'No bar chart data.',
        style: TextStyle(fontSize: 12, color: AppColors.textMuted),
      );
    }

    if (orientation == 'horizontal') {
      return _buildHorizontalBars(labels, series, unit);
    }

    // Compute Y max
    double maxY = 0;
    for (int i = 0; i < labels.length; i++) {
      if (mode == 'stacked') {
        double sum = 0;
        for (final s in series) {
          if (i < s.values.length) sum += math.max(0, s.values[i]);
        }
        if (sum > maxY) maxY = sum;
      } else {
        for (final s in series) {
          if (i < s.values.length && s.values[i] > maxY) maxY = s.values[i];
        }
      }
    }
    if (maxY <= 0) maxY = 1;
    final niceMaxY = _niceCeiling(maxY);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Series Legend
        if (series.length > 1) ...[
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: series.map((s) {
              final c = resolveAnalyticsColor(s.color);
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: c,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    s.name,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
        ],

        // Interactive Vertical Canvas
        LayoutBuilder(
          builder: (context, constraints) {
            final chartW = constraints.maxWidth;
            const chartH = 210.0;
            const leftPad = 36.0;
            const rightPad = 8.0;
            final usableW = math.max(10.0, chartW - leftPad - rightPad);

            return GestureDetector(
              onTapUp: (details) {
                final x = details.localPosition.dx - leftPad;
                if (x < 0 || x > usableW) {
                  setState(() => _selectedIdx = -1);
                  return;
                }
                final idx = ((x / usableW) * labels.length)
                    .floor()
                    .clamp(0, labels.length - 1);
                setState(() => _selectedIdx = _selectedIdx == idx ? -1 : idx);
              },
              child: SizedBox(
                height: chartH,
                width: chartW,
                child: CustomPaint(
                  painter: _VerticalBarChartPainter(
                    labels: labels,
                    series: series,
                    mode: mode,
                    maxY: niceMaxY,
                    unit: unit,
                    selectedIndex: _selectedIdx,
                    textColor: AppColors.textMuted,
                    gridColor: AppColors.borderSubtle,
                  ),
                ),
              ),
            );
          },
        ),

        // Selected Column Inspector Strip
        if (_selectedIdx >= 0 && _selectedIdx < labels.length) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.surfaceElevated.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.border),
            ),
            child: Wrap(
              spacing: 12,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  labels[_selectedIdx],
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
                ...series.map((s) {
                  final v = _selectedIdx < s.values.length
                      ? s.values[_selectedIdx]
                      : 0.0;
                  final c = resolveAnalyticsColor(s.color);
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${s.name}: ${v.toStringAsFixed(1)}$unit',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: c,
                        ),
                      ),
                    ],
                  );
                }),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildHorizontalBars(
    List<String> labels,
    List<ChartSeries> series,
    String unit,
  ) {
    final primary = series.first;
    final maxV = primary.values.isEmpty
        ? 1.0
        : math.max(0.1, primary.values.reduce(math.max));
    final colorsList = (widget.data['bar_colors'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: List.generate(labels.length, (i) {
        final v = i < primary.values.length ? primary.values[i] : 0.0;
        final frac = (v / maxV).clamp(0.0, 1.0);
        final color = i < colorsList.length
            ? resolveAnalyticsColor(colorsList[i])
            : resolveAnalyticsColor(primary.color);

        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      labels[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${v.toStringAsFixed(v == v.roundToDouble() ? 0 : 1)}$unit',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: color,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  height: 10,
                  child: Stack(
                    children: [
                      Container(
                        color: AppColors.surfaceElevated.withValues(alpha: 0.7),
                      ),
                      FractionallySizedBox(
                        widthFactor: frac,
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                color.withValues(alpha: 0.72),
                                color,
                              ],
                            ),
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      }),
    );
  }
}

class _VerticalBarChartPainter extends CustomPainter {
  final List<String> labels;
  final List<ChartSeries> series;
  final String mode;
  final double maxY;
  final String unit;
  final int selectedIndex;
  final Color textColor;
  final Color gridColor;

  _VerticalBarChartPainter({
    required this.labels,
    required this.series,
    required this.mode,
    required this.maxY,
    required this.unit,
    required this.selectedIndex,
    required this.textColor,
    required this.gridColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 36.0;
    const rightPad = 8.0;
    const topPad = 14.0;
    const bottomPad = 28.0;
    final plotW = size.width - leftPad - rightPad;
    final plotH = size.height - topPad - bottomPad;
    if (plotW <= 10 || plotH <= 10) return;

    // Gridlines + Y-axis labels
    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.55)
      ..strokeWidth = 0.8;
    const steps = 4;
    for (int s = 0; s <= steps; s++) {
      final frac = s / steps;
      final y = topPad + plotH * (1 - frac);
      canvas.drawLine(Offset(leftPad, y), Offset(size.width - rightPad, y), gridPaint);
      final tickVal = maxY * frac;
      final tp = TextPainter(
        text: TextSpan(
          text: '${tickVal.toStringAsFixed(tickVal == tickVal.roundToDouble() ? 0 : 1)}$unit',
          style: TextStyle(fontSize: 9.5, color: textColor, fontWeight: FontWeight.w600),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(leftPad - tp.width - 6, y - tp.height / 2));
    }

    final slotW = plotW / labels.length;
    final barGroupW = (slotW * 0.66).clamp(8.0, 42.0);

    for (int i = 0; i < labels.length; i++) {
      final centerX = leftPad + slotW * (i + 0.5);
      final isSelected = i == selectedIndex;

      if (isSelected) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              leftPad + slotW * i + 2,
              topPad - 4,
              slotW - 4,
              plotH + 6,
            ),
            const Radius.circular(8),
          ),
          Paint()..color = AppColors.amber.withValues(alpha: 0.08),
        );
      }

      if (mode == 'stacked' || series.length == 1) {
        double yCursor = topPad + plotH;
        for (int sIdx = 0; sIdx < series.length; sIdx++) {
          final s = series[sIdx];
          final v = i < s.values.length ? math.max(0.0, s.values[i]) : 0.0;
          if (v <= 0) continue;
          final segH = (v / maxY) * plotH;
          final c = resolveAnalyticsColor(s.color);
          final isTop = sIdx == series.length - 1 ||
              series.skip(sIdx + 1).every((next) =>
                  i >= next.values.length || next.values[i] <= 0);

          final rect = Rect.fromLTWH(
            centerX - barGroupW / 2,
            yCursor - segH,
            barGroupW,
            segH,
          );
          final paint = Paint()
            ..color = (selectedIndex >= 0 && !isSelected)
                ? c.withValues(alpha: 0.40)
                : c;
          if (isTop) {
            canvas.drawRRect(
              RRect.fromRectAndCorners(
                rect,
                topLeft: const Radius.circular(5),
                topRight: const Radius.circular(5),
              ),
              paint,
            );
          } else {
            canvas.drawRect(rect, paint);
          }
          yCursor -= segH;
        }
      } else {
        // Grouped bars
        final subW = (barGroupW / series.length).clamp(4.0, 18.0);
        final startX = centerX - (subW * series.length) / 2;
        for (int sIdx = 0; sIdx < series.length; sIdx++) {
          final s = series[sIdx];
          final v = i < s.values.length ? math.max(0.0, s.values[i]) : 0.0;
          if (v <= 0) continue;
          final barH = (v / maxY) * plotH;
          final c = resolveAnalyticsColor(s.color);
          canvas.drawRRect(
            RRect.fromRectAndCorners(
              Rect.fromLTWH(
                startX + sIdx * subW + 1,
                topPad + plotH - barH,
                math.max(2.0, subW - 2),
                barH,
              ),
              topLeft: const Radius.circular(4),
              topRight: const Radius.circular(4),
            ),
            Paint()
              ..color = (selectedIndex >= 0 && !isSelected)
                  ? c.withValues(alpha: 0.38)
                  : c,
          );
        }
      }

      // X-axis label (auto-thin if crowded)
      final showEvery = labels.length > 10 ? 2 : 1;
      if (i % showEvery == 0 || isSelected || i == labels.length - 1) {
        final tp = TextPainter(
          text: TextSpan(
            text: labels[i],
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
              color: isSelected ? AppColors.textPrimary : textColor,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: slotW * 1.6);
        tp.paint(
          canvas,
          Offset(
            (centerX - tp.width / 2).clamp(0.0, size.width - tp.width),
            topPad + plotH + 7,
          ),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _VerticalBarChartPainter oldDelegate) =>
      oldDelegate.selectedIndex != selectedIndex ||
      oldDelegate.series != series ||
      oldDelegate.labels != labels;
}

// ============================================================================
// 4. MULTI-SERIES LINE & AREA GRAPH (`line_area_chart`)
// ============================================================================

class AnalyticsLineAreaChart extends StatefulWidget {
  final Map<String, dynamic> data;

  const AnalyticsLineAreaChart({super.key, required this.data});

  @override
  State<AnalyticsLineAreaChart> createState() => _AnalyticsLineAreaChartState();
}

class _AnalyticsLineAreaChartState extends State<AnalyticsLineAreaChart> {
  int _selectedIdx = -1;

  @override
  Widget build(BuildContext context) {
    final labels = (widget.data['labels'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList();
    final rawSeries = widget.data['series'] as List<dynamic>? ?? const [];
    final series = rawSeries
        .whereType<Map<String, dynamic>>()
        .map(ChartSeries.fromJson)
        .toList();
    final unit = widget.data['unit']?.toString() ?? 'h';
    final targetVal = widget.data['target_value'] is num
        ? (widget.data['target_value'] as num).toDouble()
        : null;
    final targetLabel = widget.data['target_label']?.toString() ?? '';

    if (labels.length < 2 || series.isEmpty) {
      return Text(
        'Not enough points for trend graph.',
        style: TextStyle(fontSize: 12, color: AppColors.textMuted),
      );
    }

    double maxY = targetVal ?? 0;
    for (final s in series) {
      for (final v in s.values) {
        if (v > maxY) maxY = v;
      }
    }
    if (maxY <= 0) maxY = 1;
    final niceMaxY = _niceCeiling(maxY);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 6,
          children: [
            ...series.map((s) {
              final c = resolveAnalyticsColor(s.color);
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 12,
                    height: 3,
                    decoration: BoxDecoration(
                      color: c,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    s.name,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              );
            }),
            if (targetVal != null && targetLabel.isNotEmpty)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 12,
                    height: 2,
                    color: AppColors.amber.withValues(alpha: 0.7),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    targetLabel,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.amber,
                    ),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            const leftPad = 36.0;
            const rightPad = 14.0;
            final w = constraints.maxWidth;
            final usableW = math.max(10.0, w - leftPad - rightPad);

            return GestureDetector(
              onTapUp: (details) {
                final x = (details.localPosition.dx - leftPad).clamp(0.0, usableW);
                final idx = ((x / usableW) * (labels.length - 1))
                    .round()
                    .clamp(0, labels.length - 1);
                setState(() => _selectedIdx = _selectedIdx == idx ? -1 : idx);
              },
              child: SizedBox(
                height: 200,
                width: w,
                child: CustomPaint(
                  painter: _LineAreaChartPainter(
                    labels: labels,
                    series: series,
                    maxY: niceMaxY,
                    unit: unit,
                    targetValue: targetVal,
                    selectedIndex: _selectedIdx,
                    textColor: AppColors.textMuted,
                    gridColor: AppColors.borderSubtle,
                  ),
                ),
              ),
            );
          },
        ),
        if (_selectedIdx >= 0 && _selectedIdx < labels.length) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: AppColors.surfaceElevated.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.border),
            ),
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                Text(
                  labels[_selectedIdx],
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
                ...series.map((s) {
                  final v = _selectedIdx < s.values.length
                      ? s.values[_selectedIdx]
                      : 0.0;
                  final c = resolveAnalyticsColor(s.color);
                  return Text(
                    '${s.name}: ${v.toStringAsFixed(1)}$unit',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: c,
                    ),
                  );
                }),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _LineAreaChartPainter extends CustomPainter {
  final List<String> labels;
  final List<ChartSeries> series;
  final double maxY;
  final String unit;
  final double? targetValue;
  final int selectedIndex;
  final Color textColor;
  final Color gridColor;

  _LineAreaChartPainter({
    required this.labels,
    required this.series,
    required this.maxY,
    required this.unit,
    this.targetValue,
    required this.selectedIndex,
    required this.textColor,
    required this.gridColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 36.0;
    const rightPad = 14.0;
    const topPad = 12.0;
    const bottomPad = 26.0;
    final plotW = size.width - leftPad - rightPad;
    final plotH = size.height - topPad - bottomPad;
    if (plotW <= 10 || plotH <= 10) return;

    // Horizontal gridlines
    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.5)
      ..strokeWidth = 0.8;
    const steps = 4;
    for (int i = 0; i <= steps; i++) {
      final frac = i / steps;
      final y = topPad + plotH * (1 - frac);
      canvas.drawLine(Offset(leftPad, y), Offset(size.width - rightPad, y), gridPaint);
      final val = maxY * frac;
      final tp = TextPainter(
        text: TextSpan(
          text: '${val.toStringAsFixed(val == val.roundToDouble() ? 0 : 1)}$unit',
          style: TextStyle(fontSize: 9.5, color: textColor, fontWeight: FontWeight.w600),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(leftPad - tp.width - 6, y - tp.height / 2));
    }

    // Optional dashed target reference line
    if (targetValue != null && targetValue! <= maxY) {
      final ty = topPad + plotH * (1 - (targetValue! / maxY));
      final dashPaint = Paint()
        ..color = AppColors.amber.withValues(alpha: 0.65)
        ..strokeWidth = 1.2;
      double x = leftPad;
      while (x < size.width - rightPad) {
        canvas.drawLine(
          Offset(x, ty),
          Offset(math.min(x + 6, size.width - rightPad), ty),
          dashPaint,
        );
        x += 10;
      }
    }

    // Draw each series smooth path + translucent area
    for (final s in series) {
      final c = resolveAnalyticsColor(s.color);
      final pts = <Offset>[];
      for (int i = 0; i < labels.length; i++) {
        final v = i < s.values.length ? math.max(0.0, s.values[i]) : 0.0;
        final x = leftPad + (i / (labels.length - 1)) * plotW;
        final y = topPad + plotH * (1 - (v / maxY));
        pts.add(Offset(x, y));
      }
      if (pts.length < 2) continue;

      final linePath = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (int i = 0; i < pts.length - 1; i++) {
        final p0 = pts[i];
        final p1 = pts[i + 1];
        final ctrlX = (p0.dx + p1.dx) / 2;
        linePath.cubicTo(ctrlX, p0.dy, ctrlX, p1.dy, p1.dx, p1.dy);
      }

      final areaPath = Path.from(linePath)
        ..lineTo(pts.last.dx, topPad + plotH)
        ..lineTo(pts.first.dx, topPad + plotH)
        ..close();

      canvas.drawPath(
        areaPath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              c.withValues(alpha: 0.22),
              c.withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromLTWH(leftPad, topPad, plotW, plotH)),
      );

      canvas.drawPath(
        linePath,
        Paint()
          ..color = c
          ..strokeWidth = 2.3
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );

      for (int i = 0; i < pts.length; i++) {
        final isSel = i == selectedIndex;
        canvas.drawCircle(
          pts[i],
          isSel ? 5.2 : 3.0,
          Paint()..color = c,
        );
        if (isSel) {
          canvas.drawCircle(
            pts[i],
            8.5,
            Paint()..color = c.withValues(alpha: 0.25),
          );
        }
      }
    }

    // Selected vertical crosshair
    if (selectedIndex >= 0 && selectedIndex < labels.length) {
      final sx = leftPad + (selectedIndex / (labels.length - 1)) * plotW;
      canvas.drawLine(
        Offset(sx, topPad),
        Offset(sx, topPad + plotH),
        Paint()
          ..color = AppColors.textMuted.withValues(alpha: 0.55)
          ..strokeWidth = 1.0,
      );
    }

    // X-axis labels
    final step = labels.length > 8 ? 2 : 1;
    for (int i = 0; i < labels.length; i++) {
      if (i % step != 0 && i != labels.length - 1 && i != selectedIndex) continue;
      final x = leftPad + (i / (labels.length - 1)) * plotW;
      final tp = TextPainter(
        text: TextSpan(
          text: labels[i],
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: i == selectedIndex ? FontWeight.w800 : FontWeight.w600,
            color: i == selectedIndex ? AppColors.textPrimary : textColor,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(
          (x - tp.width / 2).clamp(0.0, size.width - tp.width),
          topPad + plotH + 7,
        ),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LineAreaChartPainter oldDelegate) =>
      oldDelegate.selectedIndex != selectedIndex ||
      oldDelegate.series != series ||
      oldDelegate.labels != labels;
}

// ============================================================================
// 5. CIRCULAR PROGRESS ARC GAUGES (`radial_gauges`)
// ============================================================================

class AnalyticsRadialGauges extends StatelessWidget {
  final Map<String, dynamic> data;

  const AnalyticsRadialGauges({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final raw = data['gauges'] as List<dynamic>? ?? const [];
    final gauges = raw
        .whereType<Map<String, dynamic>>()
        .map(RadialGaugeItem.fromJson)
        .toList();
    if (gauges.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 700
            ? math.min(gauges.length, 4)
            : (constraints.maxWidth >= 340 ? 2 : 1);
        const spacing = 10.0;
        final tileW = (constraints.maxWidth - spacing * (cols - 1)) / cols;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: gauges.map((g) {
            final c = resolveAnalyticsColor(g.color);
            final displayVal = g.valueLabel.isNotEmpty
                ? g.valueLabel
                : '${g.percent.toStringAsFixed(0)}%';
            return SizedBox(
              width: tileW,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: c.withValues(alpha: 0.22)),
                ),
                child: Column(
                  children: [
                    SizedBox(
                      width: 82,
                      height: 82,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          CustomPaint(
                            size: const Size(82, 82),
                            painter: _RadialArcPainter(
                              fraction: (g.percent / 100).clamp(0.0, 1.0),
                              color: c,
                              trackColor: AppColors.borderSubtle,
                            ),
                          ),
                          Text(
                            displayVal,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: c,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      g.label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    if (g.sublabel.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        g.sublabel,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          height: 1.25,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }
}

class _RadialArcPainter extends CustomPainter {
  final double fraction;
  final Color color;
  final Color trackColor;

  _RadialArcPainter({
    required this.fraction,
    required this.color,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 6;
    const startAngle = math.pi * 0.75;
    const fullSweep = math.pi * 1.5;

    final trackPaint = Paint()
      ..color = trackColor.withValues(alpha: 0.55)
      ..strokeWidth = 7.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      fullSweep,
      false,
      trackPaint,
    );

    if (fraction > 0) {
      final activePaint = Paint()
        ..color = color
        ..strokeWidth = 7.5
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        fullSweep * fraction,
        false,
        activePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RadialArcPainter oldDelegate) =>
      oldDelegate.fraction != fraction || oldDelegate.color != color;
}

// ============================================================================
// 6. 24-HOUR CIRCADIAN HEATMAP SPECTRUM (`hour_heatmap`)
// ============================================================================

class AnalyticsHourHeatmap extends StatefulWidget {
  final Map<String, dynamic> data;

  const AnalyticsHourHeatmap({super.key, required this.data});

  @override
  State<AnalyticsHourHeatmap> createState() => _AnalyticsHourHeatmapState();
}

class _AnalyticsHourHeatmapState extends State<AnalyticsHourHeatmap> {
  int _selectedHour = -1;

  @override
  Widget build(BuildContext context) {
    final rawHours = widget.data['hours'] as List<dynamic>? ?? const [];
    final byHour = <int, HeatmapHourSlot>{};
    for (final item in rawHours.whereType<Map<String, dynamic>>()) {
      final slot = HeatmapHourSlot.fromJson(item);
      byHour[slot.hour] = slot;
    }
    final slots = List.generate(
      24,
      (h) => byHour[h] ?? HeatmapHourSlot(hour: h, value: 0),
    );
    final maxVal = slots.fold<double>(0.1, (m, s) => math.max(m, s.value));
    final unit = widget.data['unit']?.toString() ?? 'h';

    // 4-quadrant breakdown
    double sumRange(int from, int to) => slots
        .where((s) => s.hour >= from && s.hour <= to)
        .fold(0.0, (a, b) => a + b.value);

    final quadrants = [
      ('Late Night 00–05', sumRange(0, 5), AppColors.indigo),
      ('Morning 06–11', sumRange(6, 11), AppColors.amber),
      ('Afternoon 12–17', sumRange(12, 17), AppColors.cyan),
      ('Evening 18–23', sumRange(18, 23), AppColors.okumPurple),
    ];

    final sel = (_selectedHour >= 0 && _selectedHour < 24)
        ? slots[_selectedHour]
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 116,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: slots.map((slot) {
              final frac = (slot.value / maxVal).clamp(0.0, 1.0);
              final c = resolveAnalyticsColor(slot.color);
              final active = _selectedHour == slot.hour;
              final barH = slot.value <= 0 ? 6.0 : (14.0 + frac * 70.0);

              return Expanded(
                child: GestureDetector(
                  onTap: () => setState(
                    () => _selectedHour = _selectedHour == slot.hour ? -1 : slot.hour,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 1.5),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          height: barH,
                          decoration: BoxDecoration(
                            color: slot.value <= 0
                                ? AppColors.surfaceElevated.withValues(alpha: 0.45)
                                : c.withValues(alpha: active ? 1.0 : 0.35 + frac * 0.65),
                            borderRadius: BorderRadius.circular(4),
                            border: active
                                ? Border.all(color: Colors.white, width: 1.3)
                                : null,
                          ),
                        ),
                        const SizedBox(height: 5),
                        SizedBox(
                          height: 14,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              slot.hour % 3 == 0
                                  ? slot.hour.toString().padLeft(2, '0')
                                  : '',
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                                color: active ? AppColors.textPrimary : AppColors.textMuted,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        if (sel != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            decoration: BoxDecoration(
              color: resolveAnalyticsColor(sel.color).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: resolveAnalyticsColor(sel.color).withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.schedule_rounded,
                  size: 14,
                  color: resolveAnalyticsColor(sel.color),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    '${sel.hour.toString().padLeft(2, '0')}:00 – ${((sel.hour + 1) % 24).toString().padLeft(2, '0')}:00  •  ${sel.value.toStringAsFixed(1)}$unit${sel.dominantLabel.isNotEmpty ? "  •  Dominant: ${sel.dominantLabel}" : ""}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: quadrants.map((q) {
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: q.$3.withValues(alpha: 0.11),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: q.$3.withValues(alpha: 0.28)),
              ),
              child: Text(
                '${q.$1}: ${q.$2.toStringAsFixed(1)}$unit',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: q.$3,
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }
}

// ============================================================================
// 7. RAW VS TRUTH REALITY COMPARISON SPLIT (`comparison_split`)
// ============================================================================

class AnalyticsComparisonSplit extends StatelessWidget {
  final Map<String, dynamic> data;

  const AnalyticsComparisonSplit({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final rawTracks = data['tracks'] as List<dynamic>? ?? const [];
    final tracks = rawTracks
        .whereType<Map<String, dynamic>>()
        .map(ComparisonTrack.fromJson)
        .toList();
    if (tracks.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: tracks.map((track) {
        final totalPct = track.segments.fold<double>(0, (s, e) => s + e.percent);
        final norm = totalPct <= 0 ? 1.0 : totalPct;

        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      track.title,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  if (track.badge.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Text(
                        track.badge,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                ],
              ),
              if (track.subtitle.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  track.subtitle,
                  style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                ),
              ],
              const SizedBox(height: 7),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  height: 26,
                  child: Row(
                    children: track.segments.where((s) => s.percent > 0).map((seg) {
                      final flex = math.max(1, ((seg.percent / norm) * 1000).round());
                      final c = resolveAnalyticsColor(seg.color);
                      return Expanded(
                        flex: flex,
                        child: Container(
                          color: c,
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: seg.percent >= 10
                              ? Text(
                                  '${seg.percent.toStringAsFixed(0)}%',
                                  maxLines: 1,
                                  overflow: TextOverflow.clip,
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF0B1120),
                                  ),
                                )
                              : null,
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
              const SizedBox(height: 7),
              Wrap(
                spacing: 10,
                runSpacing: 5,
                children: track.segments.map((seg) {
                  final c = resolveAnalyticsColor(seg.color);
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: c,
                          borderRadius: BorderRadius.circular(2.5),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${seg.label} (${seg.valueLabel.isNotEmpty ? seg.valueLabel : "${seg.percent.toStringAsFixed(0)}%"})',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

// ============================================================================
// 8. HONEST INSIGHTS & COACHING CALLOUT GRID (`callout_grid`)
// ============================================================================

class AnalyticsCalloutGrid extends StatelessWidget {
  final Map<String, dynamic> data;

  const AnalyticsCalloutGrid({super.key, required this.data});

  ({Color color, IconData icon, String tag}) _toneStyle(String tone) {
    switch (tone.toLowerCase()) {
      case 'win':
        return (color: AppColors.mint, icon: Icons.verified_rounded, tag: 'WIN');
      case 'warning':
        return (color: AppColors.amber, icon: Icons.warning_amber_rounded, tag: 'WATCH');
      case 'leak':
        return (color: AppColors.rose, icon: Icons.local_fire_department_rounded, tag: 'TIME LEAK');
      case 'coaching':
        return (color: AppColors.okumPurple, icon: Icons.psychology_rounded, tag: 'COACHING');
      case 'pattern':
      default:
        return (color: AppColors.cyan, icon: Icons.auto_graph_rounded, tag: 'PATTERN');
    }
  }

  @override
  Widget build(BuildContext context) {
    final raw = data['cards'] as List<dynamic>? ?? const [];
    final cards = raw
        .whereType<Map<String, dynamic>>()
        .map(InsightCalloutItem.fromJson)
        .toList();
    if (cards.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 680 ? 2 : 1;
        const spacing = 10.0;
        final w = (constraints.maxWidth - spacing * (cols - 1)) / cols;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: cards.map((card) {
            final style = _toneStyle(card.tone);
            return SizedBox(
              width: w,
              child: Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: style.color.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: style.color.withValues(alpha: 0.30)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(style.icon, size: 15, color: style.color),
                        const SizedBox(width: 6),
                        Text(
                          style.tag,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.6,
                            color: style.color,
                          ),
                        ),
                        const Spacer(),
                        if (card.metricPill.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: style.color.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Text(
                              card.metricPill,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: style.color,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Text(
                      card.title,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      card.body,
                      style: TextStyle(
                        fontSize: 11.8,
                        height: 1.4,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    if (card.action.isNotEmpty) ...[
                      const SizedBox(height: 9),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surface.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.arrow_forward_rounded,
                              size: 13,
                              color: style.color,
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                card.action,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  height: 1.3,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }
}

// ============================================================================
// 9. NORMALIZED ACTIVITY & ALIAS CLUSTER LEDGER TABLE (`ranked_table`)
// ============================================================================

class AnalyticsRankedTable extends StatelessWidget {
  final Map<String, dynamic> data;

  const AnalyticsRankedTable({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final raw = data['rows'] as List<dynamic>? ?? const [];
    final rows = raw
        .whereType<Map<String, dynamic>>()
        .map(RankedLedgerRow.fromJson)
        .toList();
    if (rows.isEmpty) return const SizedBox.shrink();

    final maxShare = rows.fold<double>(1.0, (m, r) => math.max(m, r.sharePercent));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows.map((row) {
        final c = resolveAnalyticsColor(row.color);
        final barFrac = (row.sharePercent / maxShare).clamp(0.05, 1.0);

        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: c,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          row.cluster,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        if (row.zwananeBadge.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.cyan.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              row.zwananeBadge,
                              style: const TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: AppColors.cyan,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${row.hours.toStringAsFixed(1)}h',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                      color: c,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '(${row.sharePercent.toStringAsFixed(0)}%)',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  height: 6,
                  child: Stack(
                    children: [
                      Container(color: AppColors.surface.withValues(alpha: 0.8)),
                      FractionallySizedBox(
                        widthFactor: barFrac,
                        child: Container(color: c),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(
                    '${row.blocks} blocks${row.avgDuration.isNotEmpty ? " • avg ${row.avgDuration}" : ""}',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  if (row.rawAliases.isNotEmpty)
                    Text(
                      'Merged: ${row.rawAliases.join(" · ")}',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

// ============================================================================
// 10. PERIOD CHAPTER TIMELINE & NEXT-CYCLE TARGETS (`timeline_story`)
// ============================================================================

class AnalyticsTimelineStory extends StatelessWidget {
  final Map<String, dynamic> data;

  const AnalyticsTimelineStory({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final rawChapters = data['chapters'] as List<dynamic>? ?? const [];
    final chapters = rawChapters
        .whereType<Map<String, dynamic>>()
        .map(StoryChapterItem.fromJson)
        .toList();
    final rawTargets = data['targets'] as List<dynamic>? ?? const [];
    final targets = rawTargets
        .whereType<Map<String, dynamic>>()
        .map(FocusTargetItem.fromJson)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (chapters.isNotEmpty) ...[
          ...List.generate(chapters.length, (i) {
            final ch = chapters[i];
            final c = resolveAnalyticsColor(ch.color);
            final isLast = i == chapters.length - 1;
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 22,
                    child: Column(
                      children: [
                        Container(
                          width: 11,
                          height: 11,
                          margin: const EdgeInsets.only(top: 4),
                          decoration: BoxDecoration(
                            color: c,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: c.withValues(alpha: 0.45),
                                blurRadius: 6,
                              ),
                            ],
                          ),
                        ),
                        if (!isLast)
                          Expanded(
                            child: Container(
                              width: 2,
                              margin: const EdgeInsets.symmetric(vertical: 3),
                              color: AppColors.border,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      margin: EdgeInsets.only(bottom: isLast ? 0 : 10),
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: c.withValues(alpha: 0.24)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                ch.dateRange,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  color: c,
                                ),
                              ),
                              if (ch.tag.isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: c.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    ch.tag,
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      color: c,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            ch.title,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            ch.summary,
                            style: TextStyle(
                              fontSize: 11.5,
                              height: 1.35,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
        if (targets.isNotEmpty) ...[
          if (chapters.isNotEmpty) const SizedBox(height: 14),
          Text(
            'NEXT-CYCLE FOCUS TARGETS',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
              color: AppColors.textMuted,
            ),
          ),
          const SizedBox(height: 8),
          ...targets.map((t) {
            final c = resolveAnalyticsColor(t.color);
            return Container(
              margin: const EdgeInsets.only(bottom: 7),
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: c.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.withValues(alpha: 0.30)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.track_changes_rounded, size: 17, color: c),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                t.title,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            if (t.metricGoal.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: c.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: Text(
                                  t.metricGoal,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: c,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        if (t.why.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            t.why,
                            style: TextStyle(
                              fontSize: 11.2,
                              height: 1.35,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ],
    );
  }
}

double _niceCeiling(double v) {
  if (v <= 2) return 2;
  if (v <= 4) return 4;
  if (v <= 8) return 8;
  if (v <= 12) return 12;
  if (v <= 16) return 16;
  if (v <= 20) return 20;
  return ((v / 5).ceil() * 5).toDouble();
}

