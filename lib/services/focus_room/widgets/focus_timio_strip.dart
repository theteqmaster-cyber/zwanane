import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/models/course_model.dart';
import '../../../core/models/timio_model.dart';
import '../../../core/navigation/app_navigation.dart';
import '../../../core/theme/theme.dart';
import '../../timio/timio_service.dart';
import '../../timio/widgets/timio_block_sheet.dart';
import '../../timio/widgets/timio_hourglass_logo.dart';
import '../focus_room_models.dart';

String _formatShortDuration(Duration d) {
  final mins = d.inMinutes.clamp(1, 2880);
  if (mins < 60) return '${mins}m';
  final h = mins ~/ 60;
  final m = mins % 60;
  return m == 0 ? '${h}h' : '${h}h ${m}m';
}

/// Calm, clean Timio schedule bar tailored for the Focus Room Lobby.
/// Shows the live active block, up to 3 upcoming blocks cleanly inline on desktop,
/// and quick `+ Block` / `Timeline` triggers without visual clutter.
class FocusTimioLobbyStrip extends StatelessWidget {
  final List<CourseModel> activeCourses;

  const FocusTimioLobbyStrip({
    super.key,
    this.activeCourses = const [],
  });

  CourseModel? _matchedCourse(TimioBlock block) {
    for (final c in activeCourses) {
      if (FocusCourseMatcher.timioBlockMentionsCourse(block, c)) return c;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: TimioService.instance,
      builder: (context, _) {
        final service = TimioService.instance;
        final now = DateTime.now();
        final active = service.currentBlockAt(now);
        final upcomingAll = service.activeAndUpcomingAt(now);
        final upcomingNext = upcomingAll
            .where((b) => active == null || b.id != active.id)
            .take(3)
            .toList();
        final fmt = DateFormat('HH:mm');

        final Color accent;
        final double progress;
        final String statusLabel;
        final String headline;
        final String subline;

        if (active != null) {
          final meta = TimioBlock.categoryMeta(active.category);
          final matched = _matchedCourse(active);
          accent = matched != null ? Color(matched.colorValue) : meta.color;
          progress = active.progressAt(now);
          statusLabel = 'NOW • ${meta.label.toUpperCase()}';
          headline = active.title;
          subline =
              '${fmt.format(active.startTime)}–${fmt.format(active.endTime)}  ·  ${_formatShortDuration(active.remainingAt(now))} left';
        } else if (upcomingNext.isNotEmpty) {
          final first = upcomingNext.first;
          final meta = TimioBlock.categoryMeta(first.category);
          final matched = _matchedCourse(first);
          accent = matched != null ? Color(matched.colorValue) : meta.color;
          progress = 0.08;
          statusLabel =
              'NEXT IN ${_formatShortDuration(first.startTime.difference(now)).toUpperCase()}';
          headline = first.title;
          subline =
              '${fmt.format(first.startTime)}–${fmt.format(first.endTime)}  ·  ${upcomingAll.length} block${upcomingAll.length == 1 ? '' : 's'} queued';
        } else {
          accent = AppColors.amber;
          progress = 0.0;
          statusLabel = 'TIMIO · OPEN SCHEDULE';
          headline = 'No active block right now';
          subline = 'Claim a calm study block so your next hours stay intentional';
        }

        final trailingNext = active != null
            ? upcomingNext
            : upcomingNext.skip(1).toList();

        return FrostedGlass(
          useBlur: false,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: accent.withValues(alpha: 0.28),
            width: 1.0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 13, 14, 12),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth >= 680;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            // Hourglass icon
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: accent.withValues(alpha: 0.28),
                                ),
                              ),
                              child: Center(
                                child: TimioHourglassLogo(
                                  size: 24,
                                  progress: progress,
                                  accentColor: accent,
                                  isActive: active != null,
                                  isUrgent: false,
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),

                            // Primary active/next info
                            Expanded(
                              flex: 3,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: accent.withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          statusLabel,
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 0.6,
                                            color: accent,
                                          ),
                                        ),
                                      ),
                                      if (active != null && _matchedCourse(active) != null) ...[
                                        const SizedBox(width: 6),
                                        Text(
                                          _matchedCourse(active)!.code,
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: accent,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    headline,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textPrimary,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    subline,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            // Inline upcoming pills on desktop
                            if (isWide && trailingNext.isNotEmpty) ...[
                              Container(
                                width: 1,
                                height: 34,
                                margin: const EdgeInsets.symmetric(horizontal: 14),
                                color: AppColors.borderSubtle,
                              ),
                              Expanded(
                                flex: 4,
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    children: [
                                      for (final b in trailingNext)
                                        Padding(
                                          padding: const EdgeInsets.only(right: 8),
                                          child: _buildUpcomingPill(b, fmt),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ],

                            const SizedBox(width: 10),

                            // Clean Actions
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Tooltip(
                                  message: 'Add Timio Block',
                                  child: InkWell(
                                    onTap: () => showTimioBlockEditorSheet(context),
                                    borderRadius: BorderRadius.circular(10),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 7,
                                      ),
                                      decoration: BoxDecoration(
                                        color: accent.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: accent.withValues(alpha: 0.30),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.add_rounded, size: 15, color: accent),
                                          if (isWide) ...[
                                            const SizedBox(width: 4),
                                            Text(
                                              'Block',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                                color: accent,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Tooltip(
                                  message: 'Open Full Timio Timeline',
                                  child: InkWell(
                                    onTap: () => AppNavigation.toNust(context, subTab: 0),
                                    borderRadius: BorderRadius.circular(10),
                                    child: Container(
                                      padding: const EdgeInsets.all(7),
                                      decoration: BoxDecoration(
                                        color: AppColors.surfaceElevated.withValues(alpha: 0.7),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: AppColors.borderSubtle),
                                      ),
                                      child: Icon(
                                        Icons.schedule_rounded,
                                        size: 16,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),

                        // Compact upcoming pills row on narrower widths
                        if (!isWide && trailingNext.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final b in trailingNext)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: _buildUpcomingPill(b, fmt),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
              ClipRRect(
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(17)),
                child: LinearProgressIndicator(
                  value: active != null ? progress : 0.0,
                  minHeight: 2.5,
                  backgroundColor: AppColors.surfaceElevated.withValues(alpha: 0.5),
                  color: accent.withValues(alpha: 0.8),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildUpcomingPill(TimioBlock block, DateFormat fmt) {
    final meta = TimioBlock.categoryMeta(block.category);
    final matched = _matchedCourse(block);
    final dotColor = matched != null ? Color(matched.colorValue) : meta.color;

    return Container(
      constraints: const BoxConstraints(maxWidth: 200),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 7),
          Text(
            fmt.format(block.startTime),
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textMuted,
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              block.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Ultra-minimal ambient Timio pill for the top bar inside a Course Workspace.
/// Clicking opens a calm quick-peek dialog to view upcoming blocks, mark done,
/// extend +15m, or schedule a block without leaving your study studio.
class FocusTimioAmbientPill extends StatelessWidget {
  const FocusTimioAmbientPill({super.key});

  void _openQuickPeek(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => const _FocusTimioQuickDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: TimioService.instance,
      builder: (context, _) {
        final service = TimioService.instance;
        final now = DateTime.now();
        final active = service.currentBlockAt(now);
        final next = service.nextBlockAt(now);
        final fmt = DateFormat('HH:mm');

        final Color accent;
        final String label;

        if (active != null) {
          accent = TimioBlock.categoryMeta(active.category).color;
          final rem = _formatShortDuration(active.remainingAt(now));
          label = '$rem · ${active.title}';
        } else if (next != null) {
          accent = AppColors.amber;
          label = 'Next ${fmt.format(next.startTime)} · ${next.title}';
        } else {
          accent = AppColors.textMuted;
          label = 'Timio · Free';
        }

        return Tooltip(
          message: 'Timio Blocks (click to peek or add)',
          child: InkWell(
            onTap: () => _openQuickPeek(context),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 220),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.11),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: accent.withValues(alpha: 0.3)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    active != null
                        ? Icons.hourglass_bottom_rounded
                        : Icons.schedule_rounded,
                    size: 14,
                    color: accent,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: active != null ? accent : AppColors.textSecondary,
                      ),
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
}

class _FocusTimioQuickDialog extends StatelessWidget {
  const _FocusTimioQuickDialog();

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('HH:mm');
    return AnimatedBuilder(
      animation: TimioService.instance,
      builder: (context, _) {
        final service = TimioService.instance;
        final now = DateTime.now();
        final active = service.currentBlockAt(now);
        final upcoming = service.activeAndUpcomingAt(now).take(6).toList();

        return AlertDialog(
          backgroundColor: AppColors.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          titlePadding: const EdgeInsets.fromLTRB(20, 18, 12, 8),
          contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          title: Row(
            children: [
              const Icon(Icons.hourglass_bottom_rounded, size: 20, color: AppColors.amber),
              const SizedBox(width: 8),
              Text(
                'Timio Focus Blocks',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  showTimioBlockEditorSheet(context);
                },
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('Add Block'),
              ),
            ],
          ),
          content: SizedBox(
            width: 420,
            child: upcoming.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    child: Text(
                      'No active or upcoming Timio blocks scheduled yet.',
                      style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                    ),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final block in upcoming) ...[
                        _buildBlockRow(context, block, active?.id == block.id, now, fmt),
                        const SizedBox(height: 8),
                      ],
                    ],
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                AppNavigation.toNust(context, subTab: 0);
              },
              child: const Text('Full Timio Timeline'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildBlockRow(
    BuildContext context,
    TimioBlock block,
    bool isNow,
    DateTime now,
    DateFormat fmt,
  ) {
    final meta = TimioBlock.categoryMeta(block.category);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isNow
            ? meta.color.withValues(alpha: 0.12)
            : AppColors.surfaceElevated.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isNow ? meta.color.withValues(alpha: 0.45) : AppColors.borderSubtle,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: meta.color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  block.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  isNow
                      ? '${fmt.format(block.startTime)}–${fmt.format(block.endTime)} · ${_formatShortDuration(block.remainingAt(now))} left'
                      : '${fmt.format(block.startTime)}–${fmt.format(block.endTime)} · ${meta.label}',
                  style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          if (isNow) ...[
            IconButton(
              tooltip: 'Extend +15m',
              icon: const Icon(Icons.more_time_rounded, size: 18, color: AppColors.amber),
              onPressed: () {
                TimioService.instance.updateBlock(
                  block.copyWith(endTime: block.endTime.add(const Duration(minutes: 15))),
                );
              },
            ),
            IconButton(
              tooltip: 'Mark Done',
              icon: const Icon(Icons.check_circle_outline_rounded, size: 18, color: AppColors.mint),
              onPressed: () {
                TimioService.instance.markBlockStatus(block, 'done');
              },
            ),
          ],
        ],
      ),
    );
  }
}

