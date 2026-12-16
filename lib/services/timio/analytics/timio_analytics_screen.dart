import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/p2p/device_identity.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/theme_controller.dart';
import 'timio_analytics_charts.dart';
import 'timio_analytics_models.dart';
import 'timio_analytics_service.dart';

/// Zero-Rebuild Curated Timio Analytics Command Center.
///
/// Reads `~/Zwanane/timio_analytics/analytics_blueprint.json` (plus archived
/// `editions/*.json`) and dynamically renders a high-impact Bento dashboard
/// with pies, stacked/grouped bars, line/area graphs, 24h circadian rhythm,
/// radial gauges, Raw-vs-Truth splits, Focus × Zwanane correlation, Moment of
/// Madness lost-time audits, normalized typo ledgers, and coaching cards.
class TimioAnalyticsScreen extends StatefulWidget {
  const TimioAnalyticsScreen({super.key});

  @override
  State<TimioAnalyticsScreen> createState() => _TimioAnalyticsScreenState();
}

class _TimioAnalyticsScreenState extends State<TimioAnalyticsScreen> {
  TimioAnalyticsBlueprint? _activeBlueprint;
  List<TimioAnalyticsBlueprint> _editions = [];
  String _selectedTabId = 'all';
  bool _loading = true;
  bool _exportingSnapshot = false;
  int _totalBlocks = 0;
  int _newSinceBlueprint = 0;
  int _totalEvents = 0;

  @override
  void initState() {
    super.initState();
    TimioAnalyticsService.instance.blueprintVersion.addListener(_onBlueprintVersion);
    _loadData(scanDisk: true, fromInitState: true);
  }

  @override
  void dispose() {
    TimioAnalyticsService.instance.blueprintVersion
        .removeListener(_onBlueprintVersion);
    super.dispose();
  }

  void _onBlueprintVersion() {
    if (mounted) _loadData(scanDisk: false);
  }

  Future<void> _loadData({
    bool scanDisk = false,
    bool fromInitState = false,
  }) async {
    if (!fromInitState && mounted) setState(() => _loading = true);
    final svc = TimioAnalyticsService.instance;
    if (scanDisk) {
      await svc.scanDiskToJournal(DeviceIdentity.instance.deviceId);
    }
    final loaded = await Future.wait([
      svc.loadActiveBlueprint(),
      svc.loadArchivedEditions(),
    ]);
    final active = loaded[0] as TimioAnalyticsBlueprint?;
    final archives = loaded[1] as List<TimioAnalyticsBlueprint>;
    final freshness = await svc.computeFreshness(active);

    // Ensure active edition is present in selector list without duplicates
    final combined = <TimioAnalyticsBlueprint>[];
    if (active != null) combined.add(active);
    for (final ed in archives) {
      if (!combined.any((c) => c.editionId == ed.editionId)) {
        combined.add(ed);
      }
    }

    if (!mounted) return;
    setState(() {
      _activeBlueprint = active;
      _editions = combined;
      _totalBlocks = freshness.totalBlocks;
      _newSinceBlueprint = freshness.newSinceBlueprint;
      _totalEvents = freshness.totalEvents;
      _loading = false;
    });
  }

  Future<void> _exportFreshSnapshot() async {
    if (_exportingSnapshot) return;
    setState(() => _exportingSnapshot = true);
    final file = await TimioAnalyticsService.instance.exportRawSnapshot();
    final freshness =
        await TimioAnalyticsService.instance.computeFreshness(_activeBlueprint);
    if (!mounted) return;
    setState(() {
      _exportingSnapshot = false;
      _totalBlocks = freshness.totalBlocks;
      _newSinceBlueprint = freshness.newSinceBlueprint;
      _totalEvents = freshness.totalEvents;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          file != null
              ? 'Raw telemetry snapshot updated (${freshness.totalBlocks} blocks, ${freshness.totalEvents} events).'
              : 'Could not export snapshot.',
        ),
        backgroundColor: file != null ? AppColors.mint : AppColors.rose,
      ),
    );
  }

  Future<void> _showDataPipelineSheet() async {
    final svc = TimioAnalyticsService.instance;
    final bpFile = await svc.blueprintFile;
    final snapFile = await svc.rawSnapshotFile;
    final eventsFile = await svc.rawEventsFile;
    final playbookFile = await svc.playbookFile;
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.hub_rounded,
                      size: 20,
                      color: AppColors.cyan,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        'Curated Analytics Pipeline',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: Icon(Icons.close_rounded, color: AppColors.textMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Timio captures raw blocks & Zwanane activity continuously. When you update analytics_blueprint.json using ANALYTICS_PLAYBOOK.md, hit Reload — zero rebuilds, zero version bumps, and automatic P2P sync to Android.',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 14),
                _pathRow('Active Blueprint', bpFile.path, AppColors.amber),
                _pathRow('Raw Snapshot', snapFile.path, AppColors.cyan),
                _pathRow('Live Event Ledger', eventsFile.path, AppColors.okumPurple),
                _pathRow('Curation Playbook', playbookFile.path, AppColors.mint),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _loadData(scanDisk: true);
                        },
                        icon: const Icon(Icons.refresh_rounded, size: 17),
                        label: const Text('Reload Blueprint'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _exportFreshSnapshot();
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.cyan,
                          foregroundColor: const Color(0xFF0B1120),
                        ),
                        icon: const Icon(Icons.dataset_rounded, size: 17),
                        label: const Text(
                          'Export Snapshot',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _pathRow(String label, String path, Color color) {
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            path,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontFamily: 'monospace',
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = ThemeController.instance.isDark;
    final bp = _activeBlueprint;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF070B14) : const Color(0xFFF3F6FB),
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(bp),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : bp == null
                      ? _buildEmptyAwaitingCurationState()
                      : RefreshIndicator(
                          onRefresh: () => _loadData(scanDisk: true),
                          child: _buildDashboardBody(bp),
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(TimioAnalyticsBlueprint? bp) {
    final freshnessColor =
        _newSinceBlueprint > 0 ? AppColors.amber : AppColors.mint;
    final freshnessLabel = _newSinceBlueprint > 0
        ? '+$_newSinceBlueprint new blocks'
        : 'Synced · $_totalBlocks blocks';

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.94),
        border: Border(bottom: BorderSide(color: AppColors.borderSubtle)),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back to Timio',
            icon: Icon(Icons.arrow_back_rounded, color: AppColors.textPrimary),
            onPressed: () => Navigator.of(context).pop(),
          ),
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  AppColors.cyan.withValues(alpha: 0.24),
                  AppColors.amber.withValues(alpha: 0.22),
                ],
              ),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: AppColors.cyan.withValues(alpha: 0.4)),
            ),
            child: const Icon(
              Icons.insights_rounded,
              size: 18,
              color: AppColors.cyan,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 3,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Timio Analytics',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.3,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: freshnessColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                          color: freshnessColor.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Text(
                        freshnessLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: freshnessColor,
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  bp != null
                      ? '${bp.editionLabel} • ${bp.periodLabel}'
                      : 'Curated Time & Focus Intelligence',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
          if (_editions.length > 1)
            PopupMenuButton<TimioAnalyticsBlueprint>(
              key: const Key('timio_analytics_edition_picker'),
              tooltip: 'Switch Curated Edition',
              color: AppColors.surface,
              onSelected: (selected) {
                setState(() {
                  _activeBlueprint = selected;
                  _selectedTabId = 'all';
                });
              },
              itemBuilder: (_) => _editions.map((ed) {
                final isSel = ed.editionId == bp?.editionId;
                return PopupMenuItem<TimioAnalyticsBlueprint>(
                  value: ed,
                  child: Row(
                    children: [
                      Icon(
                        isSel
                            ? Icons.check_circle_rounded
                            : Icons.history_rounded,
                        size: 16,
                        color: isSel ? AppColors.cyan : AppColors.textMuted,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${ed.editionLabel} (${ed.periodLabel})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight:
                                isSel ? FontWeight.w800 : FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                margin: const EdgeInsets.only(right: 4),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.layers_rounded,
                      size: 14,
                      color: AppColors.amber,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${_editions.length}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          IconButton(
            key: const Key('timio_analytics_info_btn'),
            tooltip: 'Data Pipeline & Snapshot',
            icon: Icon(Icons.hub_outlined, color: AppColors.textSecondary, size: 20),
            onPressed: _showDataPipelineSheet,
          ),
          IconButton(
            key: const Key('timio_analytics_reload_btn'),
            tooltip: 'Reload Curated Blueprint',
            icon: const Icon(Icons.refresh_rounded, color: AppColors.cyan, size: 21),
            onPressed: () => _loadData(scanDisk: true),
          ),
        ],
      ),
    );
  }

  Widget _buildDashboardBody(TimioAnalyticsBlueprint bp) {
    final visibleSections = _selectedTabId == 'all'
        ? bp.sections
        : bp.sections.where((s) => s.tab == _selectedTabId).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 860;
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1220),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. Hero Verdict & Integrity Ring Banner
                  _buildHeroBanner(bp, isDesktop: isDesktop),
                  const SizedBox(height: 16),

                  // 2. Section Filter Tabs (All + Blueprint-Defined Tabs)
                  if (bp.tabs.isNotEmpty) ...[
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _buildTabChip(
                            id: 'all',
                            label: 'All Views (${bp.sections.length})',
                            icon: Icons.dashboard_rounded,
                          ),
                          ...bp.tabs.map((t) {
                            final count = bp.sections
                                .where((s) => s.tab == t.id)
                                .length;
                            return Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: _buildTabChip(
                                id: t.id,
                                label: '$count · ${t.label}',
                                icon: resolveAnalyticsIcon(t.icon),
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // 3. Responsive Bento Command Grid
                  ..._buildBentoRows(visibleSections, isDesktop: isDesktop),

                  // 4. Footer Curated Metadata Strip
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surface.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.borderSubtle),
                    ),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          bp.footerNote.isNotEmpty
                              ? bp.footerNote
                              : 'Curated via ${bp.curatedBy} • ${DateFormat('MMM d, yyyy · HH:mm').format(bp.generatedAt.toLocal())}',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.textMuted,
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _exportingSnapshot ? null : _exportFreshSnapshot,
                          icon: const Icon(Icons.dataset_rounded, size: 15),
                          label: Text(
                            _exportingSnapshot
                                ? 'Exporting...'
                                : 'Refresh Raw Snapshot',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeroBanner(
    TimioAnalyticsBlueprint bp, {
    required bool isDesktop,
  }) {
    final h = bp.headline;
    final accent = resolveAnalyticsColor(h.accent);
    final w = bp.dataWindow;

    final scoreWidget = Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 96,
            height: 96,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CustomPaint(
                  size: const Size(96, 96),
                  painter: _HeroScoreRingPainter(
                    fraction: (h.scoreValue / 100.0).clamp(0.0, 1.0),
                    color: accent,
                    trackColor: AppColors.borderSubtle,
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${h.scoreValue}',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.8,
                        color: accent,
                      ),
                    ),
                    Text(
                      '/ 100',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            h.scoreLabel,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          if (h.scoreNote.isNotEmpty) ...[
            const SizedBox(height: 2),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Text(
                h.scoreNote,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10,
                  height: 1.25,
                  color: AppColors.textMuted,
                ),
              ),
            ),
          ],
        ],
      ),
    );

    final copyColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: accent.withValues(alpha: 0.45)),
              ),
              child: Text(
                h.verdictBadge,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.7,
                  color: accent,
                ),
              ),
            ),
            Text(
              '${bp.editionLabel} • ${bp.periodLabel}',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textMuted,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          h.title,
          style: TextStyle(
            fontSize: isDesktop ? 23 : 19,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.4,
            height: 1.18,
            color: AppColors.textPrimary,
          ),
        ),
        if (h.subtitle.isNotEmpty) ...[
          const SizedBox(height: 7),
          Text(
            h.subtitle,
            style: TextStyle(
              fontSize: 13,
              height: 1.45,
              color: AppColors.textSecondary,
            ),
          ),
        ],
        const SizedBox(height: 13),
        Wrap(
          spacing: 8,
          runSpacing: 7,
          children: [
            _metaPill(
              Icons.layers_rounded,
              '${w.blocksAnalyzed} blocks across ${w.uniqueDays}d',
              AppColors.cyan,
            ),
            _metaPill(
              Icons.hourglass_bottom_rounded,
              '${w.deduplicatedHours.toStringAsFixed(1)}h real (${w.rawHours.toStringAsFixed(1)}h raw)',
              AppColors.amber,
            ),
            if (w.zwananeEventsMatched > 0)
              _metaPill(
                Icons.spa_rounded,
                '${w.zwananeEventsMatched} Zwanane actions matched',
                AppColors.mint,
              ),
            if (w.madnessCount > 0 || w.madnessMinutes > 0)
              _metaPill(
                Icons.local_fire_department_rounded,
                '${w.madnessCount} bypass/madness (${w.madnessMinutes.toStringAsFixed(0)}m)',
                AppColors.rose,
              ),
          ],
        ),
      ],
    );

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: 0.16),
            AppColors.surface.withValues(alpha: 0.94),
            AppColors.cyan.withValues(alpha: 0.08),
          ],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: accent.withValues(alpha: 0.36), width: 1.2),
      ),
      child: isDesktop
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: copyColumn),
                const SizedBox(width: 20),
                scoreWidget,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                copyColumn,
                const SizedBox(height: 14),
                Center(child: scoreWidget),
              ],
            ),
    );
  }

  Widget _metaPill(IconData icon, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabChip({
    required String id,
    required String label,
    required IconData icon,
  }) {
    final selected = _selectedTabId == id;
    return InkWell(
      key: Key('timio_analytics_tab_$id'),
      borderRadius: BorderRadius.circular(11),
      onTap: () => setState(() => _selectedTabId = id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.cyan.withValues(alpha: 0.18)
              : AppColors.surface.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: selected ? AppColors.cyan : AppColors.borderSubtle,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: selected ? AppColors.cyan : AppColors.textMuted,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                color: selected ? AppColors.cyan : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildBentoRows(
    List<AnalyticsSection> sections, {
    required bool isDesktop,
  }) {
    final widgets = <Widget>[];
    int i = 0;
    while (i < sections.length) {
      final current = sections[i];
      if (isDesktop &&
          current.isHalf &&
          i + 1 < sections.length &&
          sections[i + 1].isHalf) {
        final next = sections[i + 1];
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: AnalyticsSectionCard(section: current)),
                const SizedBox(width: 14),
                Expanded(child: AnalyticsSectionCard(section: next)),
              ],
            ),
          ),
        );
        i += 2;
      } else {
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: AnalyticsSectionCard(section: current),
          ),
        );
        i += 1;
      }
    }
    return widgets;
  }

  Widget _buildEmptyAwaitingCurationState() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: AppColors.surface.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: AppColors.cyan.withValues(alpha: 0.32)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.cyan.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.insights_rounded,
                    size: 36,
                    color: AppColors.cyan,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Awaiting Curated Edition',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Timio has captured $_totalBlocks blocks and $_totalEvents live events ready for processing. Run the Curation Playbook to generate analytics_blueprint.json — then tap Reload to render immediately with zero app rebuilds.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    ElevatedButton.icon(
                      onPressed: _exportingSnapshot ? null : _exportFreshSnapshot,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.cyan,
                        foregroundColor: const Color(0xFF0B1120),
                      ),
                      icon: const Icon(Icons.dataset_rounded, size: 17),
                      label: Text(
                        _exportingSnapshot
                            ? 'Exporting...'
                            : 'Export Raw Snapshot',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _loadData(scanDisk: true),
                      icon: const Icon(Icons.refresh_rounded, size: 17),
                      label: const Text('Reload Blueprint'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HeroScoreRingPainter extends CustomPainter {
  final double fraction;
  final Color color;
  final Color trackColor;

  _HeroScoreRingPainter({
    required this.fraction,
    required this.color,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 7;
    const startAngle = -math.pi / 2;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor.withValues(alpha: 0.45)
        ..strokeWidth = 8
        ..style = PaintingStyle.stroke,
    );

    if (fraction > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        2 * math.pi * fraction,
        false,
        Paint()
          ..color = color.withValues(alpha: 0.25)
          ..strokeWidth = 12
          ..style = PaintingStyle.stroke
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        2 * math.pi * fraction,
        false,
        Paint()
          ..color = color
          ..strokeWidth = 8
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HeroScoreRingPainter oldDelegate) =>
      oldDelegate.fraction != fraction || oldDelegate.color != color;
}

