import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/export/zwanane_pdf_generator.dart';
import '../../core/models/timio_model.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/theme/theme.dart';
import '../ulwazi/academic_tracker/academic_tracker_screen.dart';
import 'analytics/timio_analytics_screen.dart';
import 'timio_service.dart';
import 'widgets/timio_block_sheet.dart';
import 'widgets/timio_hourglass_logo.dart';
import 'widgets/timio_interactive_timeline.dart';

/// Timio — Time-anchored 48-hour timeline engine ("What must you be doing when?")
/// Hosts ONLY the 5 NUST Academic icons (Notak, Ulwazi, Focus, STrack, LTrack) cleanly at the top,
/// completely replacing the duplicate Okum dashboard inside NUST Academics.
class TimioScreen extends StatefulWidget {
  final void Function(int subTab)? onAcademicTabSelected;
  final bool showAcademicDock;
  final Future<void> Function(BuildContext context, List<TimioBlock> blocks)?
      onExportPdf;

  const TimioScreen({
    super.key,
    this.onAcademicTabSelected,
    this.showAcademicDock = true,
    this.onExportPdf,
  });

  @override
  State<TimioScreen> createState() => _TimioScreenState();
}

class _TimioScreenState extends State<TimioScreen> {
  bool _showAll48h = false;
  bool _interactiveTimeline = true;

  @override
  void initState() {
    super.initState();
    if (!TimioService.instance.isInitialized) {
      TimioService.instance.init();
    } else {
      TimioService.instance.reload();
    }
  }

  void _openAcademicSubTab(int subTab) {
    if (widget.onAcademicTabSelected != null) {
      widget.onAcademicTabSelected!(subTab);
    } else {
      AppNavigation.toNust(context, subTab: subTab);
    }
  }

  Future<void> _extendBlockBy15Min(TimioBlock block) async {
    final newEnd = block.endTime.add(const Duration(minutes: 15));
    final err = await TimioService.instance.updateBlock(
      block.copyWith(endTime: newEnd),
      auditEventType: 'extended',
      previousStart: block.startTime,
      previousEnd: block.endTime,
    );
    if (!mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(err),
          backgroundColor: AppColors.rose,
        ),
      );
    }
  }

  Future<void> _commitInteractiveBlockTime(
    TimioBlock block,
    DateTime newStart,
    DateTime newEnd,
  ) async {
    final prevStart = block.startTime;
    final prevEnd = block.endTime;
    final err = await TimioService.instance.resizeBlock(
      block,
      newStartTime: newStart,
      newEndTime: newEnd,
    );
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    if (err != null) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(err),
          backgroundColor: AppColors.rose,
        ),
      );
      return;
    }
    final fmt = DateFormat('HH:mm');
    final moved = newStart != prevStart &&
        newEnd.difference(newStart) == prevEnd.difference(prevStart);
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 4),
        content: Text(
          '${moved ? "Moved" : "Resized"} "${block.title}" → ${fmt.format(newStart)}–${fmt.format(newEnd)} (${_formatDuration(newEnd.difference(newStart))})',
        ),
        action: SnackBarAction(
          label: 'Undo',
          textColor: AppColors.amber,
          onPressed: () {
            TimioService.instance.resizeBlock(
              block.copyWith(startTime: newStart, endTime: newEnd),
              newStartTime: prevStart,
              newEndTime: prevEnd,
            );
          },
        ),
      ),
    );
  }

  String _formatDuration(Duration d) {
    final mins = d.inMinutes.clamp(1, 2880);
    if (mins < 60) return '${mins}m';
    final h = mins ~/ 60;
    final m = mins % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }

  String _daySectionLabel(DateTime dt, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(dt.year, dt.month, dt.day);
    final diff = target.difference(today).inDays;
    final dateStr = DateFormat('EEE, MMM d').format(dt);
    if (diff == 0) return 'Today • $dateStr';
    if (diff == 1) return 'Tomorrow • $dateStr';
    if (diff == 2) return 'In 2 Days • $dateStr';
    return dateStr;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: TimioService.instance,
      builder: (context, _) {
        final service = TimioService.instance;
        final now = DateTime.now();
        final settings = service.settings;
        final active = service.currentBlockAt(now);
        final next = service.nextBlockAt(now);
        final upcoming = service.activeAndUpcomingAt(now);
        final all48h = service.timelineBlocksFor48h(now);
        final interactiveBlocks = service.interactiveTimelineBlocks(now);
        final visibleBlocks = _showAll48h ? all48h : upcoming;
        final canvasBlocks = _showAll48h
            ? interactiveBlocks
            : interactiveBlocks
                .where((b) => b.isScheduled && b.endTime.isAfter(now))
                .toList();
        final isRunningLow = service.isRunningLowAt(now);
        final isQuiet = settings.isQuietNow(now);

        return Scaffold(
          backgroundColor: Colors.transparent,
          body: RefreshIndicator(
            onRefresh: () => service.reload(),
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1180),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // 1. Clean 5-Icon NUST Academic Dock (ONLY Notak, Ulwazi, Focus, STrack, LTrack)
                            if (widget.showAcademicDock) ...[
                              _buildAcademicFiveIconDock(),
                              const SizedBox(height: 16),
                            ],

                            // 2. Timio Brand Header + Controls
                            _buildTimioHeader(
                              active: active,
                              upcomingCount: upcoming.length,
                              settings: settings,
                              isRunningLow: isRunningLow,
                              isQuiet: isQuiet,
                              blocksForExport: all48h,
                            ),
                            const SizedBox(height: 14),

                            // 3. Running-Low / Empty Warning Strip
                            if (upcoming.isEmpty || isRunningLow) ...[
                              _buildWarningBanner(
                                isEmpty: upcoming.isEmpty,
                                remainingCount: upcoming.length,
                                takeoverEnabled: settings.intrusiveTakeoverEnabled,
                              ),
                              const SizedBox(height: 14),
                            ],

                            // 4. Live "RIGHT NOW" Hero Card
                            _buildRightNowHeroCard(
                              now: now,
                              active: active,
                              next: next,
                              upcomingCount: upcoming.length,
                            ),
                            const SizedBox(height: 18),

                            // 5. Timeline Filter & View Header
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      '48-Hour Timeline',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.textPrimary,
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.amber.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        '${_interactiveTimeline ? canvasBlocks.length : visibleBlocks.length}',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.amber,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _FilterChipButton(
                                      label: 'Interactive',
                                      selected: _interactiveTimeline,
                                      onTap: () => setState(
                                        () => _interactiveTimeline = true,
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    _FilterChipButton(
                                      label: 'List',
                                      selected: !_interactiveTimeline,
                                      onTap: () => setState(
                                        () => _interactiveTimeline = false,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    _FilterChipButton(
                                      label: 'Upcoming',
                                      selected: !_showAll48h,
                                      onTap: () =>
                                          setState(() => _showAll48h = false),
                                    ),
                                    const SizedBox(width: 5),
                                    _FilterChipButton(
                                      label: 'All 48h',
                                      selected: _showAll48h,
                                      onTap: () =>
                                          setState(() => _showAll48h = true),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),

                            // 6. Interactive 48h Timeline Canvas (default) OR Classic List Rail
                            if (_interactiveTimeline)
                              TimioInteractiveTimeline(
                                blocks: canvasBlocks,
                                now: now,
                                horizonHours: settings.clampedHorizonHours,
                                onCreateBlockAt: (start, end) =>
                                    showTimioBlockEditorSheet(
                                  context,
                                  initialStartTime: start,
                                  initialDuration: end.difference(start),
                                ),
                                onTapBlock: (block) =>
                                    showTimioBlockEditorSheet(
                                  context,
                                  existing: block,
                                ),
                                onCommitBlockTime: _commitInteractiveBlockTime,
                                onMarkDone: (block) =>
                                    TimioService.instance.markBlockStatus(
                                  block,
                                  'done',
                                ),
                              )
                            else if (visibleBlocks.isEmpty)
                              _buildEmptyTimelineCard()
                            else
                              _buildTimelineRail(visibleBlocks, now),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Renders ONLY the 5 core NUST academic icons at the top of Timio:
  /// Notak, Ulwazi, Focus, STrack, LTrack.
  Widget _buildAcademicFiveIconDock() {
    final items = [
      (
        label: 'Notak',
        tooltip: 'Notak Lecture Notes',
        icon: Icons.edit_note_rounded,
        color: AppColors.indigo,
        onTap: () => _openAcademicSubTab(1),
      ),
      (
        label: 'Ulwazi',
        tooltip: 'Ulwazi Library',
        icon: Icons.local_library_rounded,
        color: AppColors.cyan,
        onTap: () => _openAcademicSubTab(2),
      ),
      (
        label: 'Focus',
        tooltip: 'Focus Room',
        icon: Icons.spa_rounded,
        color: AppColors.mint,
        onTap: () => AppNavigation.toFocusRoom(context),
      ),
      (
        label: 'STrack',
        tooltip: 'Study Sessions Tracker (STrack)',
        icon: Icons.bar_chart_rounded,
        color: AppColors.mint,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => const AcademicTrackerScreen(initialTab: 1),
          ),
        ),
      ),
      (
        label: 'LTrack',
        tooltip: 'Lectures Tracker (LTrack)',
        icon: Icons.fact_check_rounded,
        color: AppColors.amber,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => const AcademicTrackerScreen(initialTab: 0),
          ),
        ),
      ),
    ];

    return FrostedGlass(
      useBlur: false,
      borderRadius: BorderRadius.circular(20),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: Center(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (int i = 0; i < items.length; i++) ...[
                if (i > 0) const SizedBox(width: 14),
                Tooltip(
                  message: items[i].tooltip,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: items[i].onTap,
                      borderRadius: BorderRadius.circular(16),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: items[i].color.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(15),
                                border: Border.all(
                                  color: items[i].color.withValues(alpha: 0.36),
                                  width: 1.2,
                                ),
                              ),
                              child: Icon(
                                items[i].icon,
                                size: 25,
                                color: items[i].color,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              items[i].label,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTimioHeader({
    required TimioBlock? active,
    required int upcomingCount,
    required TimioSettings settings,
    required bool isRunningLow,
    required bool isQuiet,
    required List<TimioBlock> blocksForExport,
  }) {
    final activeMeta =
        active != null ? TimioBlock.categoryMeta(active.category) : null;
    final accent = activeMeta?.color ?? AppColors.amber;

    return Row(
      children: [
        TimioHourglassLogo(
          size: 40,
          progress: active != null ? active.progressAt(DateTime.now()) : 0.25,
          accentColor: accent,
          isActive: active != null,
          isUrgent: upcomingCount == 0 || isRunningLow,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'Timio',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.amber.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: AppColors.amber.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      '${settings.clampedHorizonHours}h cap',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: AppColors.amber,
                      ),
                    ),
                  ),
                  if (isQuiet) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.indigo.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.bedtime_rounded, size: 10, color: AppColors.indigo),
                          SizedBox(width: 3),
                          Text(
                            'Quiet',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.indigo,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              Text(
                settings.intrusiveTakeoverEnabled
                    ? 'Intrusive Timeline Guard • Active'
                    : 'Timeline Guard Paused • Manual Mode',
                style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Export Timeline PDF',
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 36, height: 36),
          icon: Icon(Icons.picture_as_pdf_rounded, size: 20, color: AppColors.textSecondary),
          onPressed: () async {
            if (widget.onExportPdf != null) {
              await widget.onExportPdf!(context, blocksForExport);
              return;
            }
            final bytes = ZwananePdfGenerator.generateTimioTimelinePdf(
              blocksForExport,
              horizonHours: settings.clampedHorizonHours,
            );
            if (!mounted) return;
            await ZwananePdfGenerator.exportAndPresentSheet(
              context: context,
              pdfBytes: bytes,
              rawTitle: 'Timio_${settings.clampedHorizonHours}h_Timeline',
              documentKind: 'Timio Timeline',
            );
          },
        ),
        IconButton(
          key: const Key('timio_analytics_btn'),
          tooltip: 'Timio Analytics',
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 36, height: 36),
          icon: const Icon(Icons.insights_rounded, size: 21, color: AppColors.cyan),
          onPressed: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const TimioAnalyticsScreen(),
              ),
            );
          },
        ),
        IconButton(
          tooltip: 'Timio Settings',
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 36, height: 36),
          icon: Icon(Icons.tune_rounded, size: 20, color: AppColors.textSecondary),
          onPressed: () => showTimioSettingsSheet(context),
        ),
        const SizedBox(width: 4),
        ElevatedButton.icon(
          onPressed: () => showTimioBlockEditorSheet(context),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.amber,
            foregroundColor: const Color(0xFF0F172A),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          icon: const Icon(Icons.add_rounded, size: 17),
          label: const Text(
            'Block',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }

  Widget _buildWarningBanner({
    required bool isEmpty,
    required int remainingCount,
    required bool takeoverEnabled,
  }) {
    final color = isEmpty ? AppColors.rose : AppColors.amber;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(
            isEmpty ? Icons.hourglass_disabled_rounded : Icons.warning_amber_rounded,
            size: 19,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isEmpty
                  ? 'Your 48h timeline is empty! Add a block now so Timio knows what you must be doing.'
                  : 'Running low: only $remainingCount block${remainingCount == 1 ? "" : "s"} left${takeoverEnabled ? " before Timio locks Zwanane" : ""}.',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: () => showTimioBlockEditorSheet(context),
            style: TextButton.styleFrom(
              foregroundColor: color,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            ),
            child: const Text(
              '+ Top Up',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRightNowHeroCard({
    required DateTime now,
    required TimioBlock? active,
    required TimioBlock? next,
    required int upcomingCount,
  }) {
    final fmt = DateFormat('HH:mm');

    if (active != null) {
      final meta = TimioBlock.categoryMeta(active.category);
      final progress = active.progressAt(now);
      final remaining = active.remainingAt(now);

      return FrostedGlass(
        useBlur: false,
        borderRadius: BorderRadius.circular(22),
        padding: const EdgeInsets.all(18),
        border: Border.all(color: meta.color.withValues(alpha: 0.45), width: 1.4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                TimioHourglassLogo(
                  size: 72,
                  progress: progress,
                  accentColor: meta.color,
                  isActive: true,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: meta.color.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              'RIGHT NOW • ${meta.label.toUpperCase()}',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.7,
                                color: meta.color,
                              ),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '${_formatDuration(remaining)} left',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: meta.color,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        active.title,
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${fmt.format(active.startTime)} – ${fmt.format(active.endTime)} • ${_formatDuration(active.duration)}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      if (active.notes.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Text(
                          active.notes,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 6,
                backgroundColor: AppColors.surfaceElevated,
                color: meta.color,
              ),
            ),
            const SizedBox(height: 14),

            // Quick Actions Row
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ElevatedButton.icon(
                  onPressed: () =>
                      TimioService.instance.markBlockStatus(active, 'done'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.mint,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.check_rounded, size: 16),
                  label: const Text('Mark Done', style: TextStyle(fontSize: 12)),
                ),
                OutlinedButton.icon(
                  onPressed: () => _extendBlockBy15Min(active),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.more_time_rounded, size: 16),
                  label: const Text('+15m', style: TextStyle(fontSize: 12)),
                ),
                OutlinedButton.icon(
                  onPressed: () =>
                      TimioService.instance.markBlockStatus(active, 'skipped'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.skip_next_rounded, size: 16),
                  label: const Text('Skip', style: TextStyle(fontSize: 12)),
                ),
                OutlinedButton.icon(
                  onPressed: () => showTimioBlockEditorSheet(context, existing: active),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.edit_outlined, size: 15),
                  label: const Text('Edit', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),

            const SizedBox(height: 12),
            Divider(height: 1, color: AppColors.border),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.arrow_forward_rounded, size: 14, color: AppColors.textMuted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    next != null
                        ? 'Up next at ${fmt.format(next.startTime)}: ${next.title}'
                        : 'No block scheduled after this — add one to stay ahead.',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    if (next != null) {
      final meta = TimioBlock.categoryMeta(next.category);
      final until = next.startTime.difference(now);
      return FrostedGlass(
        useBlur: false,
        borderRadius: BorderRadius.circular(22),
        padding: const EdgeInsets.all(18),
        border: Border.all(color: AppColors.amber.withValues(alpha: 0.35)),
        child: Row(
          children: [
            TimioHourglassLogo(
              size: 64,
              progress: 0.08,
              accentColor: meta.color,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'UP NEXT IN ${_formatDuration(until).toUpperCase()}',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: meta.color,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    next.title,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${fmt.format(next.startTime)} – ${fmt.format(next.endTime)} • $upcomingCount block(s) lined up',
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton(
              onPressed: () => showTimioBlockEditorSheet(context),
              child: const Text('Claim Now'),
            ),
          ],
        ),
      );
    }

    return FrostedGlass(
      useBlur: false,
      borderRadius: BorderRadius.circular(22),
      padding: const EdgeInsets.all(20),
      border: Border.all(color: AppColors.rose.withValues(alpha: 0.4)),
      child: Row(
        children: [
          const TimioHourglassLogo(
            size: 62,
            progress: 0.96,
            accentColor: AppColors.amber,
            isUrgent: true,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Unclaimed Time',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'No active or upcoming blocks in your 48h timeline yet.',
                  style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          ElevatedButton.icon(
            onPressed: () => showTimioBlockEditorSheet(context),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.rose,
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.add_rounded, size: 16),
            label: const Text('Plan Now'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyTimelineCard() {
    return FrostedGlass(
      useBlur: false,
      borderRadius: BorderRadius.circular(18),
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
      child: Column(
        children: [
          const TimioHourglassLogo(size: 52, progress: 0.15, accentColor: AppColors.amber),
          const SizedBox(height: 12),
          Text(
            'Nothing lined up in this view',
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Schedule time-anchored blocks up to 48 hours ahead so Timio guides every hour.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }

  Widget _buildTimelineRail(List<TimioBlock> blocks, DateTime now) {
    final fmt = DateFormat('HH:mm');
    final widgets = <Widget>[];
    String? lastDayHeader;

    for (int i = 0; i < blocks.length; i++) {
      final block = blocks[i];
      final header = _daySectionLabel(block.startTime, now);
      if (header != lastDayHeader) {
        lastDayHeader = header;
        widgets.add(
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 14, bottom: 8),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: AppColors.amber,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  header.toUpperCase(),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.9,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        );
      }

      final isActive = block.isActiveAt(now);
      final meta = TimioBlock.categoryMeta(block.category);
      final isDone = block.isDone;
      final isSkipped = block.isSkipped;
      final dotColor = isActive
          ? meta.color
          : (isDone
              ? AppColors.mint
              : (isSkipped ? AppColors.textMuted : meta.color.withValues(alpha: 0.7)));
      final isLastInList = i == blocks.length - 1;

      widgets.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Time column
              SizedBox(
                width: 56,
                child: Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        fmt.format(block.startTime),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: isActive ? meta.color : AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        fmt.format(block.endTime),
                        style: TextStyle(fontSize: 10.5, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),

              // Rail & Node
              SizedBox(
                width: 20,
                child: Column(
                  children: [
                    const SizedBox(height: 15),
                    Container(
                      width: isActive ? 13 : 10,
                      height: isActive ? 13 : 10,
                      decoration: BoxDecoration(
                        color: dotColor,
                        shape: BoxShape.circle,
                        boxShadow: isActive
                            ? [
                                BoxShadow(
                                  color: meta.color.withValues(alpha: 0.5),
                                  blurRadius: 8,
                                ),
                              ]
                            : null,
                      ),
                    ),
                    if (!isLastInList)
                      Expanded(
                        child: Container(
                          width: 2,
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          color: AppColors.border,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),

              // Block Card
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => showTimioBlockEditorSheet(context, existing: block),
                      borderRadius: BorderRadius.circular(16),
                      child: FrostedGlass(
                        useBlur: false,
                        borderRadius: BorderRadius.circular(16),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        border: Border.all(
                          color: isActive
                              ? meta.color.withValues(alpha: 0.55)
                              : AppColors.border,
                          width: isActive ? 1.3 : 1.0,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: meta.color.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(meta.icon, size: 18, color: meta.color),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          block.title,
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: isDone || isSkipped
                                                ? AppColors.textMuted
                                                : AppColors.textPrimary,
                                            decoration: isDone
                                                ? TextDecoration.lineThrough
                                                : null,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      _StatusBadge(
                                        isActive: isActive,
                                        status: block.status,
                                        accent: meta.color,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${meta.label} • ${_formatDuration(block.duration)}${block.notes.isNotEmpty ? " • ${block.notes}" : ""}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (block.isScheduled)
                              IconButton(
                                tooltip: 'Mark done',
                                icon: const Icon(
                                  Icons.check_circle_outline_rounded,
                                  size: 20,
                                  color: AppColors.mint,
                                ),
                                onPressed: () =>
                                    TimioService.instance.markBlockStatus(block, 'done'),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: widgets,
    );
  }
}

class _FilterChipButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterChipButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.amber.withValues(alpha: 0.16)
              : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? AppColors.amber : AppColors.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? AppColors.amber : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final bool isActive;
  final String status;
  final Color accent;

  const _StatusBadge({
    required this.isActive,
    required this.status,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    late final String label;
    late final Color color;
    if (isActive) {
      label = 'LIVE';
      color = accent;
    } else if (status == 'done') {
      label = 'DONE';
      color = AppColors.mint;
    } else if (status == 'skipped') {
      label = 'SKIPPED';
      color = AppColors.textMuted;
    } else {
      label = 'NEXT';
      color = AppColors.cyan;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
          color: color,
        ),
      ),
    );
  }
}
