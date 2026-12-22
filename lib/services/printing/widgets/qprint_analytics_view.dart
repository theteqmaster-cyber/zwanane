import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/models/print_job_model.dart';
import '../../../core/theme/theme.dart';
import 'qprint_studio_modals.dart';

enum QprintPeriod { today, week, month, all }

extension QprintPeriodExt on QprintPeriod {
  String get label {
    switch (this) {
      case QprintPeriod.today:
        return 'Today';
      case QprintPeriod.week:
        return '7 Days';
      case QprintPeriod.month:
        return '30 Days';
      case QprintPeriod.all:
        return 'All Time';
    }
  }

  DateTime? cutoff(DateTime now) {
    switch (this) {
      case QprintPeriod.today:
        return DateTime(now.year, now.month, now.day);
      case QprintPeriod.week:
        return now.subtract(const Duration(days: 7));
      case QprintPeriod.month:
        return now.subtract(const Duration(days: 30));
      case QprintPeriod.all:
        return null;
    }
  }
}

/// Editorial 2-Column Bento Analytics View for Qprint Studio (refined in Light & Dark mode).
class QprintAnalyticsView extends StatefulWidget {
  final List<PrintJob> jobs;
  final List<PrintResource> resources;
  final List<PrintWithdrawal> withdrawals;
  final double exchangeRate;
  final Color Function(PrintServiceType) getServiceColor;
  final void Function(String clientName)? onClientTap;

  const QprintAnalyticsView({
    super.key,
    required this.jobs,
    required this.resources,
    required this.withdrawals,
    required this.exchangeRate,
    required this.getServiceColor,
    this.onClientTap,
  });

  @override
  State<QprintAnalyticsView> createState() => _QprintAnalyticsViewState();
}

class _QprintAnalyticsViewState extends State<QprintAnalyticsView> {
  QprintPeriod _period = QprintPeriod.all;
  int _donutMetric = 0; // 0 = Revenue, 1 = Orders, 2 = Copies

  String _fmtDual(double zar) {
    final safeRate = widget.exchangeRate > 0 ? widget.exchangeRate : 15.0;
    final usd = zar / safeRate;
    return 'R${zar.toStringAsFixed(0)} (\$${usd.toStringAsFixed(2)})';
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final cutoff = _period.cutoff(now);

    final scopedJobs = cutoff == null
        ? widget.jobs
        : widget.jobs.where((j) => !j.createdAt.isBefore(cutoff)).toList();
    final scopedResources = cutoff == null
        ? widget.resources
        : widget.resources.where((r) => !r.purchasedAt.isBefore(cutoff)).toList();
    final scopedWithdrawals = cutoff == null
        ? widget.withdrawals
        : widget.withdrawals.where((w) => !w.withdrawnAt.isBefore(cutoff)).toList();

    final activeJobs = scopedJobs
        .where((j) => j.status != PrintJobStatus.cancelled && j.status != PrintJobStatus.inquiry)
        .toList();
    final inquiries = scopedJobs.where((j) => j.status == PrintJobStatus.inquiry).toList();
    final unavailableJobs = scopedJobs.where((j) => j.status == PrintJobStatus.cancelled).toList();

    final grossBilled = activeJobs.fold<double>(0.0, (s, j) => s + j.totalPrice);
    final cashCollected = activeJobs.fold<double>(0.0, (s, j) => s + j.amountPaid);
    final unpaidDebt = activeJobs.fold<double>(0.0, (s, j) => s + j.balance);
    final supplyCost = scopedResources.fold<double>(0.0, (s, r) => s + r.totalCost);
    final withdrawn = scopedWithdrawals.fold<double>(0.0, (s, w) => s + w.amount);
    final netCash = cashCollected - supplyCost - withdrawn;
    final lostDemandValue = unavailableJobs.fold<double>(0.0, (s, j) => s + j.totalPrice);
    final collectionRate = grossBilled > 0 ? (cashCollected / grossBilled).clamp(0.0, 1.0) : 1.0;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1320),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 44),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Editorial Top Strip: Title + Period Switcher
              Container(
                padding: const EdgeInsets.all(16),
                decoration: QprintStyle.studioCard(context),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LayoutBuilder(
                      builder: (_, hdrBox) {
                        final titleBlock = Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppColors.amber.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: const Icon(Icons.insights_rounded, size: 18, color: AppColors.amber),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Qprint Business Intelligence',
                                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                                  ),
                                  Text(
                                    'Real cashflow, workflow conversion & demand heatmaps · \$1 = R${widget.exchangeRate.toStringAsFixed(0)}',
                                    style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                        final periodSwitcher = SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceElevated,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.border.withValues(alpha: 0.7)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: QprintPeriod.values.map((p) {
                                final sel = _period == p;
                                return InkWell(
                                  onTap: () => setState(() => _period = p),
                                  borderRadius: BorderRadius.circular(9),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 160),
                                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: sel ? AppColors.surface : Colors.transparent,
                                      borderRadius: BorderRadius.circular(9),
                                      boxShadow: sel
                                          ? [
                                              BoxShadow(
                                                color: Colors.black.withValues(alpha: 0.06),
                                                blurRadius: 6,
                                                offset: const Offset(0, 2),
                                              ),
                                            ]
                                          : null,
                                    ),
                                    child: Text(
                                      p.label,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: sel ? FontWeight.w800 : FontWeight.w600,
                                        color: sel ? AppColors.textPrimary : AppColors.textMuted,
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        );

                        if (hdrBox.maxWidth >= 760) {
                          return Row(
                            children: [
                              Expanded(child: titleBlock),
                              const SizedBox(width: 12),
                              periodSwitcher,
                            ],
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            titleBlock,
                            const SizedBox(height: 12),
                            periodSwitcher,
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 14),
                    LayoutBuilder(
                      builder: (_, box) {
                        final cols = box.maxWidth >= 700 ? 4 : 2;
                        final w = (box.maxWidth - (cols - 1) * 10) / cols;
                        return Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            SizedBox(
                              width: w,
                              child: _kpiTile(
                                'Cash Collected',
                                'R ${cashCollected.toStringAsFixed(0)}',
                                '${(collectionRate * 100).toStringAsFixed(0)}% of R${grossBilled.toStringAsFixed(0)} billed',
                                AppColors.emerald,
                              ),
                            ),
                            SizedBox(
                              width: w,
                              child: _kpiTile(
                                'Net Cash Profit',
                                'R ${netCash.toStringAsFixed(0)}',
                                '\$${(netCash / (widget.exchangeRate > 0 ? widget.exchangeRate : 15)).toStringAsFixed(2)} USD',
                                netCash >= 0 ? AppColors.cyan : AppColors.rose,
                              ),
                            ),
                            SizedBox(
                              width: w,
                              child: _kpiTile(
                                'Unpaid Client Debt',
                                'R ${unpaidDebt.toStringAsFixed(0)}',
                                '${activeJobs.where((j) => !j.isFullyPaid).length} open balance(s)',
                                unpaidDebt > 0 ? AppColors.rose : AppColors.emerald,
                              ),
                            ),
                            SizedBox(
                              width: w,
                              child: _kpiTile(
                                'Missed / Outage',
                                'R ${lostDemandValue.toStringAsFixed(0)}',
                                '${unavailableJobs.length} lost · ${inquiries.length} inquiries',
                                AppColors.amber,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 2-Column Editorial Bento Grid
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: LayoutBuilder(
                  key: ValueKey('${_period.name}_$_donutMetric'),
                  builder: (ctx, box) {
                    final twoCol = box.maxWidth >= 880;
                    final cards = [
                      _bentoCard(
                        context,
                        title: 'Revenue vs Cash Collected',
                        subtitle: 'Billed total (amber) vs actual cash received (emerald)',
                        icon: Icons.bar_chart_rounded,
                        iconColor: AppColors.amber,
                        child: _buildRevenueTrendChart(activeJobs),
                      ),
                      _bentoCard(
                        context,
                        title: 'True Cash P&L Breakdown',
                        subtitle: 'Cash collected minus \$5 ink/paper restocks & withdrawals',
                        icon: Icons.account_balance_rounded,
                        iconColor: AppColors.emerald,
                        child: _buildPnlWaterfall(
                          cashCollected: cashCollected,
                          supplyCost: supplyCost,
                          withdrawn: withdrawn,
                          netCash: netCash,
                          unpaidDebt: unpaidDebt,
                        ),
                      ),
                      _bentoCard(
                        context,
                        title: '3-Workflow Funnel & Lost Demand',
                        subtitle: 'Fulfilled jobs vs curious quotes vs unavailable outages',
                        icon: Icons.radar_rounded,
                        iconColor: AppColors.rose,
                        child: _buildWorkflowFunnel(
                          completedCount: activeJobs.length,
                          completedValue: grossBilled,
                          inquiries: inquiries,
                          unavailable: unavailableJobs,
                          lostValue: lostDemandValue,
                        ),
                      ),
                      _bentoCard(
                        context,
                        title: 'Service Mix Donut',
                        subtitle: 'Distribution across B&W, Colour, Typing, CV & Projects',
                        icon: Icons.donut_large_rounded,
                        iconColor: AppColors.okumPurpleLight,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _miniToggle('Rev', 0),
                            const SizedBox(width: 4),
                            _miniToggle('Jobs', 1),
                            const SizedBox(width: 4),
                            _miniToggle('Qty', 2),
                          ],
                        ),
                        child: _buildServiceDonut(activeJobs),
                      ),
                      _bentoCard(
                        context,
                        title: 'Peak Business Days & Hours',
                        subtitle: 'When walk-in demand spikes across Mon–Sun',
                        icon: Icons.grid_view_rounded,
                        iconColor: AppColors.cyan,
                        child: _buildPeakHeatmap(scopedJobs),
                      ),
                      _bentoCard(
                        context,
                        title: 'Top Clients & Aging Debtors',
                        subtitle: 'Tap any client to filter their jobs on Counter',
                        icon: Icons.groups_rounded,
                        iconColor: AppColors.amber,
                        child: _buildClientLeaderboard(activeJobs),
                      ),
                    ];

                    if (!twoCol) {
                      return Column(
                        children: [
                          for (int i = 0; i < cards.length; i++) ...[
                            cards[i],
                            if (i < cards.length - 1) const SizedBox(height: 14),
                          ],
                        ],
                      );
                    }

                    return Column(
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: cards[0]),
                            const SizedBox(width: 14),
                            Expanded(child: cards[1]),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: cards[2]),
                            const SizedBox(width: 14),
                            Expanded(child: cards[3]),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: cards[4]),
                            const SizedBox(width: 14),
                            Expanded(child: cards[5]),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _miniToggle(String label, int idx) {
    final active = _donutMetric == idx;
    return InkWell(
      onTap: () => setState(() => _donutMetric = idx),
      borderRadius: BorderRadius.circular(7),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: active ? AppColors.okumPurple.withValues(alpha: 0.2) : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: active ? AppColors.okumPurpleLight : AppColors.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: active ? AppColors.okumPurpleLight : AppColors.textMuted,
          ),
        ),
      ),
    );
  }

  Widget _kpiTile(String label, String main, String sub, Color accent) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.26)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: AppColors.textMuted)),
          const SizedBox(height: 4),
          Text(main, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: accent)),
          const SizedBox(height: 2),
          Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: AppColors.textSecondary)),
        ],
      ),
    );
  }

  Widget _bentoCard(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
    Widget? trailing,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: QprintStyle.studioCard(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: iconColor),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                    Text(subtitle, style: TextStyle(fontSize: 10.5, color: AppColors.textMuted)),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }

  Widget _buildRevenueTrendChart(List<PrintJob> jobs) {
    if (jobs.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 26),
        child: Center(
          child: Text('No completed or active jobs in this period.', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
        ),
      );
    }

    final Map<String, ({double billed, double paid, int count, DateTime dt})> buckets = {};
    for (final j in jobs) {
      final key = _period == QprintPeriod.all
          ? DateFormat('MMM d').format(j.createdAt)
          : DateFormat('E d').format(j.createdAt);
      final cur = buckets[key];
      buckets[key] = (
        billed: (cur?.billed ?? 0) + j.totalPrice,
        paid: (cur?.paid ?? 0) + j.amountPaid,
        count: (cur?.count ?? 0) + 1,
        dt: cur == null || j.createdAt.isBefore(cur.dt) ? j.createdAt : cur.dt,
      );
    }
    final ordered = buckets.entries.toList()..sort((a, b) => a.value.dt.compareTo(b.value.dt));
    final display = ordered.length > 7 ? ordered.sublist(ordered.length - 7) : ordered;
    final maxVal = display.fold<double>(10.0, (m, e) => math.max(m, e.value.billed));

    return SizedBox(
      height: 160,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: display.map((e) {
          final bFrac = (e.value.billed / maxVal).clamp(0.06, 1.0);
          final pFrac = (e.value.paid / maxVal).clamp(0.0, 1.0);
          return Expanded(
            child: Tooltip(
              message: '${e.key}: ${e.value.count} job(s)\nBilled ${_fmtDual(e.value.billed)}\nCollected ${_fmtDual(e.value.paid)}',
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      'R${e.value.billed.toStringAsFixed(0)}',
                      style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 5),
                    SizedBox(
                      height: 102,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Container(
                              width: 12,
                              height: 100 * bFrac,
                              decoration: BoxDecoration(
                                color: AppColors.amber.withValues(alpha: 0.78),
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
                              ),
                            ),
                            const SizedBox(width: 3),
                            Container(
                              width: 12,
                              height: math.max(3, 100 * pFrac),
                              decoration: BoxDecoration(
                                color: AppColors.emerald,
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      e.key,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 9.5, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildPnlWaterfall({
    required double cashCollected,
    required double supplyCost,
    required double withdrawn,
    required double netCash,
    required double unpaidDebt,
  }) {
    final maxRef = [cashCollected, supplyCost, withdrawn, netCash.abs(), unpaidDebt, 10.0].reduce(math.max);
    final marginPct = cashCollected > 0
        ? ((cashCollected - supplyCost) / cashCollected * 100).clamp(-100.0, 100.0)
        : 0.0;

    Widget rowBar(String label, double val, Color color, {String prefix = ''}) {
      final frac = (val.abs() / maxRef).clamp(0.0, 1.0);
      return Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '$prefix${_fmtDual(val.abs())}',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: color),
                ),
              ],
            ),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(
                value: frac,
                minHeight: 7,
                backgroundColor: AppColors.surfaceElevated,
                valueColor: AlwaysStoppedAnimation(color),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        rowBar('Cash Collected', cashCollected, AppColors.emerald, prefix: '+'),
        rowBar('Ink & Paper Supplies', supplyCost, AppColors.amber, prefix: '−'),
        rowBar('Owner Withdrawals', withdrawn, AppColors.okumPurpleLight, prefix: '−'),
        rowBar('Net Cash Profit', netCash, netCash >= 0 ? AppColors.cyan : AppColors.rose, prefix: netCash < 0 ? '−' : ''),
        if (unpaidDebt > 0) rowBar('Client Receivables (Unpaid)', unpaidDebt, AppColors.rose),
        const SizedBox(height: 4),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            'Operating Margin (after supplies): ${marginPct.toStringAsFixed(1)}%',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
          ),
        ),
      ],
    );
  }

  Widget _buildWorkflowFunnel({
    required int completedCount,
    required double completedValue,
    required List<PrintJob> inquiries,
    required List<PrintJob> unavailable,
    required double lostValue,
  }) {
    final totalTraffic = completedCount + inquiries.length + unavailable.length;
    final convRate = totalTraffic > 0 ? (completedCount / totalTraffic * 100) : 0.0;

    final Map<String, ({int count, double zar})> reasonMap = {};
    for (final u in unavailable) {
      final reason = (u.lostReason ?? '').trim().isNotEmpty ? u.lostReason!.trim() : 'Service Unavailable';
      final cur = reasonMap[reason];
      reasonMap[reason] = (count: (cur?.count ?? 0) + 1, zar: (cur?.zar ?? 0) + u.totalPrice);
    }
    final reasons = reasonMap.entries.toList()..sort((a, b) => b.value.zar.compareTo(a.value.zar));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: _funnelPill('Fulfilled', '$completedCount', _fmtDual(completedValue), AppColors.emerald)),
            const SizedBox(width: 8),
            Expanded(child: _funnelPill('Inquiries', '${inquiries.length}', '${convRate.toStringAsFixed(0)}% win', AppColors.cyan)),
            const SizedBox(width: 8),
            Expanded(child: _funnelPill('Lost', '${unavailable.length}', _fmtDual(lostValue), AppColors.rose)),
          ],
        ),
        if (reasons.isNotEmpty) ...[
          const SizedBox(height: 12),
          ...reasons.map((r) => Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded, size: 14, color: AppColors.rose),
                    const SizedBox(width: 6),
                    Expanded(child: Text('${r.key} (${r.value.count}×)', style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary))),
                    Text(_fmtDual(r.value.zar), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: AppColors.rose)),
                  ],
                ),
              )),
        ] else ...[
          const SizedBox(height: 10),
          Text(
            'Tap "Unavailable" on Counter whenever ink/paper outage turns away a client to quantify exact missed revenue.',
            style: TextStyle(fontSize: 11, color: AppColors.textMuted),
          ),
        ],
      ],
    );
  }

  Widget _funnelPill(String label, String big, String sub, Color color) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color)),
          const SizedBox(height: 2),
          Text(big, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: AppColors.textPrimary)),
          Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, color: AppColors.textSecondary)),
        ],
      ),
    );
  }

  Widget _buildServiceDonut(List<PrintJob> jobs) {
    final Map<PrintServiceType, double> values = {};
    for (final j in jobs) {
      final add = _donutMetric == 0 ? j.totalPrice : (_donutMetric == 1 ? 1.0 : j.quantity.toDouble());
      values[j.serviceType] = (values[j.serviceType] ?? 0) + add;
    }
    final entries = values.entries.where((e) => e.value > 0).toList()..sort((a, b) => b.value.compareTo(a.value));
    final total = entries.fold<double>(0, (s, e) => s + e.value);

    if (entries.isEmpty || total <= 0) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Text('No service distribution data yet.', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
        ),
      );
    }

    final slices = entries
        .map((e) => _DonutSlice(color: widget.getServiceColor(e.key), fraction: e.value / total))
        .toList();

    return Row(
      children: [
        SizedBox(
          width: 112,
          height: 112,
          child: CustomPaint(
            painter: _QprintDonutPainter(slices: slices, trackColor: AppColors.surfaceElevated),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _donutMetric == 0 ? 'R${total.toStringAsFixed(0)}' : total.toStringAsFixed(0),
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: AppColors.textPrimary),
                  ),
                  Text(
                    _donutMetric == 0 ? 'Billed' : (_donutMetric == 1 ? 'Jobs' : 'Copies'),
                    style: TextStyle(fontSize: 9.5, color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            children: entries.map((e) {
              final pct = (e.value / total * 100).toStringAsFixed(0);
              final col = widget.getServiceColor(e.key);
              final formatted = _donutMetric == 0 ? 'R${e.value.toStringAsFixed(0)}' : e.value.toStringAsFixed(0);
              return Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Row(
                  children: [
                    Container(width: 9, height: 9, decoration: BoxDecoration(color: col, shape: BoxShape.circle)),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(e.key.label, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: AppColors.textPrimary)),
                    ),
                    Text('$formatted ($pct%)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: col)),
                  ],
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _buildPeakHeatmap(List<PrintJob> jobs) {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const slots = ['Morn', 'Mid', 'Aft', 'Eve'];
    final grid = List.generate(7, (_) => List.filled(4, 0));
    int maxCell = 1;

    for (final j in jobs) {
      final d = (j.createdAt.weekday - 1).clamp(0, 6);
      final h = j.createdAt.hour;
      final s = h < 11 ? 0 : (h < 14 ? 1 : (h < 18 ? 2 : 3));
      grid[d][s]++;
      if (grid[d][s] > maxCell) maxCell = grid[d][s];
    }

    return Column(
      children: [
        Row(
          children: [
            const SizedBox(width: 38),
            ...slots.map((s) => Expanded(child: Center(child: Text(s, style: TextStyle(fontSize: 10, color: AppColors.textMuted))))),
          ],
        ),
        const SizedBox(height: 6),
        ...List.generate(7, (d) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                SizedBox(width: 38, child: Text(days[d], style: TextStyle(fontSize: 10, color: AppColors.textSecondary))),
                ...List.generate(4, (s) {
                  final val = grid[d][s];
                  final intensity = val == 0 ? 0.0 : (0.22 + 0.78 * (val / maxCell));
                  return Expanded(
                    child: Container(
                      height: 21,
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      decoration: BoxDecoration(
                        color: val == 0
                            ? AppColors.surfaceElevated.withValues(alpha: 0.65)
                            : AppColors.cyan.withValues(alpha: intensity),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      alignment: Alignment.center,
                      child: val > 0
                          ? Text(
                              '$val',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: intensity > 0.55 ? Colors.black87 : AppColors.textPrimary,
                              ),
                            )
                          : null,
                    ),
                  );
                }),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _buildClientLeaderboard(List<PrintJob> jobs) {
    if (jobs.isEmpty) {
      return Text('No client activity yet.', style: TextStyle(fontSize: 12, color: AppColors.textMuted));
    }

    final Map<String, ({String name, int visits, double spend, double debt, DateTime? oldestDebt})> stats = {};
    for (final j in jobs) {
      final key = j.clientName.trim().toLowerCase();
      final cur = stats[key];
      DateTime? oldest = cur?.oldestDebt;
      if (!j.isFullyPaid && (oldest == null || j.createdAt.isBefore(oldest))) oldest = j.createdAt;
      stats[key] = (
        name: cur?.name ?? j.clientName.trim(),
        visits: (cur?.visits ?? 0) + 1,
        spend: (cur?.spend ?? 0) + j.totalPrice,
        debt: (cur?.debt ?? 0) + j.balance,
        oldestDebt: oldest,
      );
    }

    final sorted = stats.values.toList()..sort((a, b) => b.spend.compareTo(a.spend));
    final repeatCount = sorted.where((c) => c.visits >= 2).length;
    final maxSpend = sorted.first.spend > 0 ? sorted.first.spend : 1.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              const Icon(Icons.repeat_rounded, size: 14, color: AppColors.emerald),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Repeat Clients: $repeatCount / ${sorted.length} (${(repeatCount / sorted.length * 100).toStringAsFixed(0)}%)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        ...sorted.take(7).map((c) {
          final agingDays = c.oldestDebt != null ? DateTime.now().difference(c.oldestDebt!).inDays : 0;
          final barFrac = (c.spend / maxSpend).clamp(0.06, 1.0);
          return InkWell(
            onTap: widget.onClientTap != null ? () => widget.onClientTap!(c.name) : null,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${c.name} · ${c.visits} job${c.visits == 1 ? "" : "s"}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                        ),
                      ),
                      if (c.debt > 0)
                        Container(
                          margin: const EdgeInsets.only(right: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColors.rose.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'Owes R${c.debt.toStringAsFixed(0)}${agingDays >= 7 ? " (${agingDays}d!)" : ""}',
                            style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: AppColors.rose),
                          ),
                        ),
                      Text('R${c.spend.toStringAsFixed(0)}',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.amber)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: barFrac,
                      minHeight: 5,
                      backgroundColor: AppColors.surfaceElevated,
                      valueColor: AlwaysStoppedAnimation(c.debt > 0 ? AppColors.rose : AppColors.amber),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}

class _DonutSlice {
  final Color color;
  final double fraction;
  const _DonutSlice({required this.color, required this.fraction});
}

class _QprintDonutPainter extends CustomPainter {
  final List<_DonutSlice> slices;
  final Color trackColor;

  _QprintDonutPainter({required this.slices, required this.trackColor});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 8;
    const stroke = 14.0;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );

    double startAngle = -math.pi / 2;
    for (final s in slices) {
      final sweep = s.fraction * 2 * math.pi;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        math.max(0.02, sweep - 0.03),
        false,
        Paint()
          ..color = s.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke,
      );
      startAngle += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _QprintDonutPainter oldDelegate) => true;
}
