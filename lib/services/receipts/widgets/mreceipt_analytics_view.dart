import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/models/receipt_model.dart';
import '../../../core/theme/theme.dart';
import '../mreceipt_workbench_service.dart';

/// Zero-rebuild Spending Analytics tab for mReceipt with USD/ZAR/ZWG currency normalization,
/// data-health completeness score, category donut, monthly spend bars, top merchants & curated insights.
class MReceiptAnalyticsView extends StatefulWidget {
  final List<ReceiptModel> receipts;
  final MReceiptSpendingBlueprint? blueprint;
  final VoidCallback onRefreshWorkbench;
  final VoidCallback onOpenUnsanitized;
  final bool isRefreshing;

  const MReceiptAnalyticsView({
    super.key,
    required this.receipts,
    this.blueprint,
    required this.onRefreshWorkbench,
    required this.onOpenUnsanitized,
    this.isRefreshing = false,
  });

  @override
  State<MReceiptAnalyticsView> createState() => _MReceiptAnalyticsViewState();
}

class _MReceiptAnalyticsViewState extends State<MReceiptAnalyticsView> {
  String _displayCurrency = '\$'; // '$', 'R', 'ZWG'

  static const _palette = [
    AppColors.amber,
    AppColors.cyan,
    AppColors.emerald,
    AppColors.okumPurpleLight,
    AppColors.rose,
    Color(0xFF38BDF8),
    Color(0xFFA78BFA),
  ];

  @override
  Widget build(BuildContext context) {
    final zarRate = widget.blueprint?.zarPerUsd ?? MReceiptWorkbenchService.defaultZarPerUsd;
    final zwgRate = widget.blueprint?.zwgPerUsd ?? MReceiptWorkbenchService.defaultZwgPerUsd;

    double norm(ReceiptModel r) => MReceiptWorkbenchService.convertAmount(
          amount: r.totalAmount,
          fromCurrency: r.currency,
          targetCurrency: _displayCurrency,
          zarPerUsd: zarRate,
          zwgPerUsd: zwgRate,
        );

    final totalCount = widget.receipts.length;
    final pricedCount = widget.receipts.where((r) => r.totalAmount > 0).length;
    final merchantCount = widget.receipts.where((r) => r.merchant.trim().isNotEmpty).length;
    final unsanitizedCount = widget.receipts
        .where((r) => r.totalAmount <= 0 || r.merchant.trim().isEmpty)
        .length;
    final healthPct = totalCount == 0
        ? 100
        : (((pricedCount + merchantCount) / (totalCount * 2)) * 100).round();

    final totalNormalized = widget.receipts.fold<double>(0.0, (s, r) => s + norm(r));

    // Per-currency native sums
    final nativeSums = <String, double>{};
    for (final r in widget.receipts) {
      if (r.totalAmount <= 0) continue;
      final c = MReceiptWorkbenchService.normalizeCurrency(r.currency);
      nativeSums[c] = (nativeSums[c] ?? 0) + r.totalAmount;
    }

    // Category spend map
    final catMap = <String, double>{};
    for (final r in widget.receipts) {
      final val = norm(r);
      if (val <= 0) continue;
      final g = r.groupName.trim().isEmpty ? 'General' : r.groupName.trim();
      catMap[g] = (catMap[g] ?? 0) + val;
    }
    final catEntries = catMap.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    // Monthly spend trend
    final monthMap = <String, ({double val, int count, DateTime dt})>{};
    for (final r in widget.receipts) {
      final key = DateFormat('MMM yy').format(r.purchasedAt);
      final cur = monthMap[key];
      monthMap[key] = (
        val: (cur?.val ?? 0) + norm(r),
        count: (cur?.count ?? 0) + 1,
        dt: cur == null || r.purchasedAt.isBefore(cur.dt) ? r.purchasedAt : cur.dt,
      );
    }
    final months = monthMap.entries.toList()
      ..sort((a, b) => a.value.dt.compareTo(b.value.dt));

    // Merchant leaderboard
    final merchantMap = <String, ({double val, int count})>{};
    for (final r in widget.receipts) {
      final val = norm(r);
      if (val <= 0) continue;
      final m = r.merchant.trim().isNotEmpty ? r.merchant.trim() : 'Untagged Store';
      final cur = merchantMap[m];
      merchantMap[m] = (val: (cur?.val ?? 0) + val, count: (cur?.count ?? 0) + 1);
    }
    final merchants = merchantMap.entries.toList()
      ..sort((a, b) => b.value.val.compareTo(a.value.val));

    // Potential duplicate detector (same title + same day)
    final dupeGroups = <String, int>{};
    for (final r in widget.receipts) {
      final k = '${r.title.trim().toLowerCase()}|${DateFormat('yyyy-MM-dd').format(r.purchasedAt)}';
      dupeGroups[k] = (dupeGroups[k] ?? 0) + 1;
    }
    final potentialDupes = dupeGroups.values.where((c) => c > 1).fold<int>(0, (s, c) => s + (c - 1));

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        // Workbench Header + Currency Toggle
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.amber.withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.auto_graph_rounded, size: 18, color: AppColors.amber),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.blueprint?.editionTitle ?? 'Normalized Spending Analytics',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                        ),
                        Text(
                          'FX: \$1 = R${zarRate.toStringAsFixed(0)} · ZWG ${zwgRate.toStringAsFixed(0)}',
                          style: TextStyle(fontSize: 10.5, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  // Currency switcher
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: ['\$', 'R', 'ZWG'].map((c) {
                      final active = _displayCurrency == c;
                      return Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: InkWell(
                          onTap: () => setState(() => _displayCurrency = c),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: active ? AppColors.amber.withValues(alpha: 0.2) : AppColors.surfaceElevated,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: active ? AppColors.amber : AppColors.border),
                            ),
                            child: Text(
                              c,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: active ? AppColors.amber : AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          MReceiptWorkbenchService.formatMoney(totalNormalized, _displayCurrency),
                          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: AppColors.emerald),
                        ),
                        if (nativeSums.isNotEmpty)
                          Text(
                            nativeSums.entries
                                .map((e) => MReceiptWorkbenchService.formatMoney(e.value, e.key))
                                .join(' + '),
                            style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                          ),
                      ],
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: widget.isRefreshing ? null : widget.onRefreshWorkbench,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.amber,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                    ),
                    icon: widget.isRefreshing
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                          )
                        : const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('Refresh Clean Data', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Data Health & Sanitization Status Card
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: (unsanitizedCount > 0 ? AppColors.amber : AppColors.emerald).withValues(alpha: 0.4),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    unsanitizedCount == 0 ? Icons.verified_rounded : Icons.cleaning_services_rounded,
                    size: 17,
                    color: unsanitizedCount == 0 ? AppColors.emerald : AppColors.amber,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Sanitization Health · $healthPct% Complete',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                    ),
                  ),
                  if (unsanitizedCount > 0)
                    TextButton(
                      onPressed: widget.onOpenUnsanitized,
                      child: Text('View $unsanitizedCount Unsanitized →', style: const TextStyle(fontSize: 11, color: AppColors.amber)),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: (healthPct / 100).clamp(0.0, 1.0),
                  minHeight: 7,
                  backgroundColor: AppColors.surfaceElevated,
                  valueColor: AlwaysStoppedAnimation(healthPct >= 85 ? AppColors.emerald : AppColors.amber),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  Text('Priced: $pricedCount/$totalCount', style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                  Text('Stores tagged: $merchantCount/$totalCount', style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                  if (potentialDupes > 0)
                    Text('Possible duplicates: $potentialDupes', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.rose)),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Workbench: ~/Zwanane/mreceipt_analytics/sanitized_receipts.csv · Edit in Calc or run Vision OCR, then tap Refresh.',
                style: TextStyle(fontSize: 10.5, color: AppColors.textMuted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Curated Blueprint Insights (when published)
        if (widget.blueprint != null &&
            (widget.blueprint!.headline.isNotEmpty || widget.blueprint!.insights.isNotEmpty)) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.okumPurple.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.okumPurpleLight.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.blueprint!.headline.isNotEmpty)
                  Text(
                    widget.blueprint!.headline,
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                  ),
                for (final ins in widget.blueprint!.insights) ...[
                  const SizedBox(height: 6),
                  Text('• $ins', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                ],
                for (final alert in widget.blueprint!.alerts) ...[
                  const SizedBox(height: 6),
                  Text('⚠ $alert', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.amber)),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        // Category Spend Donut
        _sectionCard(
          title: 'Spending by Category',
          icon: Icons.pie_chart_rounded,
          color: AppColors.cyan,
          child: catEntries.isEmpty
              ? Text('Add prices or sanitize receipts to see category spend.', style: TextStyle(fontSize: 12, color: AppColors.textMuted))
              : Row(
                  children: [
                    SizedBox(
                      width: 108,
                      height: 108,
                      child: CustomPaint(
                        painter: _ReceiptDonutPainter(
                          fractions: catEntries.map((e) => e.value / totalNormalized).toList(),
                          colors: List.generate(catEntries.length, (i) => _palette[i % _palette.length]),
                          trackColor: AppColors.surfaceElevated,
                        ),
                        child: Center(
                          child: Text(
                            '${catEntries.length} cat${catEntries.length == 1 ? "" : "s"}',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        children: List.generate(catEntries.length, (i) {
                          final e = catEntries[i];
                          final col = _palette[i % _palette.length];
                          final pct = totalNormalized > 0 ? (e.value / totalNormalized * 100).round() : 0;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              children: [
                                Container(width: 9, height: 9, decoration: BoxDecoration(color: col, shape: BoxShape.circle)),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    e.key,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 11.5, color: AppColors.textPrimary),
                                  ),
                                ),
                                Text(
                                  '${MReceiptWorkbenchService.formatMoney(e.value, _displayCurrency)} ($pct%)',
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: col),
                                ),
                              ],
                            ),
                          );
                        }),
                      ),
                    ),
                  ],
                ),
        ),
        const SizedBox(height: 12),

        // Monthly Spend Bar Chart
        _sectionCard(
          title: 'Monthly Spend Trend',
          icon: Icons.bar_chart_rounded,
          color: AppColors.emerald,
          child: months.isEmpty
              ? Text('No dated receipt totals yet.', style: TextStyle(fontSize: 12, color: AppColors.textMuted))
              : SizedBox(
                  height: 145,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: months.map((m) {
                      final maxM = months.fold<double>(1.0, (mx, e) => math.max(mx, e.value.val));
                      final frac = (m.value.val / maxM).clamp(0.06, 1.0);
                      return Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                MReceiptWorkbenchService.formatMoney(m.value.val, _displayCurrency),
                                style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: AppColors.emerald),
                              ),
                              const SizedBox(height: 4),
                              Container(
                                height: 86 * frac,
                                width: 26,
                                decoration: BoxDecoration(
                                  color: AppColors.emerald.withValues(alpha: 0.85),
                                  borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text('${m.key} (${m.value.count})', style: TextStyle(fontSize: 9.5, color: AppColors.textMuted)),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
        ),
        const SizedBox(height: 12),

        // Top Stores / Merchants
        _sectionCard(
          title: 'Top Merchants & Stores',
          icon: Icons.storefront_rounded,
          color: AppColors.amber,
          child: merchants.isEmpty
              ? Text('Tag store names via CSV/Vision OCR to unlock merchant analytics.', style: TextStyle(fontSize: 12, color: AppColors.textMuted))
              : Column(
                  children: merchants.take(7).map((m) {
                    final maxM = merchants.first.value.val > 0 ? merchants.first.value.val : 1.0;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('${m.key} (${m.value.count}×)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                              Text(MReceiptWorkbenchService.formatMoney(m.value.val, _displayCurrency),
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.amber)),
                            ],
                          ),
                          const SizedBox(height: 4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: (m.value.val / maxM).clamp(0.06, 1.0),
                              minHeight: 5,
                              backgroundColor: AppColors.surfaceElevated,
                              valueColor: const AlwaysStoppedAnimation(AppColors.amber),
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }

  Widget _sectionCard({
    required String title,
    required IconData icon,
    required Color color,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: color),
              const SizedBox(width: 8),
              Text(title, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _ReceiptDonutPainter extends CustomPainter {
  final List<double> fractions;
  final List<Color> colors;
  final Color trackColor;

  _ReceiptDonutPainter({
    required this.fractions,
    required this.colors,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 8;
    const stroke = 13.0;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    double start = -math.pi / 2;
    for (int i = 0; i < fractions.length; i++) {
      final sweep = fractions[i] * 2 * math.pi;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        start,
        math.max(0.02, sweep - 0.03),
        false,
        Paint()
          ..color = colors[i]
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _ReceiptDonutPainter oldDelegate) => true;
}
