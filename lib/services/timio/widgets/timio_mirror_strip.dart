import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/models/timio_model.dart';
import '../../../core/navigation/app_navigation.dart';
import '../../../core/theme/theme.dart';
import '../timio_service.dart';
import 'timio_hourglass_logo.dart';

/// Standard non-intrusive Timio 48h ambient HUD strip mirrored directly below
/// Morning Press on Zwanane's Okum Dashboard (matching Gateway, iLearn & Master Pi Hub).
class TimioMirrorStrip extends StatelessWidget {
  final VoidCallback? onOpenTimio;

  const TimioMirrorStrip({super.key, this.onOpenTimio});

  String _fmtDuration(Duration d) {
    final mins = d.inMinutes.clamp(1, 2880);
    if (mins < 60) return '${mins}m';
    final h = mins ~/ 60;
    final m = mins % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}m';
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
        final upcomingCount = service.activeAndUpcomingAt(now).length;
        final fmt = DateFormat('HH:mm');

        final Color accent;
        final double progress;
        final String badge;
        final String headline;
        final String trailing;

        if (active != null) {
          final meta = TimioBlock.categoryMeta(active.category);
          accent = meta.color;
          progress = active.progressAt(now);
          badge = 'RIGHT NOW • ${meta.label.toUpperCase()}';
          headline = active.title;
          final rem = _fmtDuration(active.remainingAt(now));
          trailing = next != null
              ? '${fmt.format(active.startTime)}–${fmt.format(active.endTime)} • $rem left • Next ${fmt.format(next.startTime)}: ${next.title}'
              : '${fmt.format(active.startTime)}–${fmt.format(active.endTime)} • $rem left • Running low';
        } else if (next != null) {
          final meta = TimioBlock.categoryMeta(next.category);
          accent = meta.color;
          progress = 0.1;
          final until = _fmtDuration(next.startTime.difference(now));
          badge = 'UP NEXT IN ${until.toUpperCase()}';
          headline = next.title;
          trailing = '${fmt.format(next.startTime)}–${fmt.format(next.endTime)} • $upcomingCount block(s) lined up';
        } else {
          accent = AppColors.rose;
          progress = 0.94;
          badge = 'TIMIO • UNCLAIMED TIME';
          headline = 'Set what you must be doing in your 48h timeline';
          trailing = 'Tap to open Timio & lock in a block';
        }

        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onOpenTimio ?? () => AppNavigation.toNust(context, subTab: 0),
            borderRadius: BorderRadius.circular(16),
            child: FrostedGlass(
              useBlur: false,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: accent.withValues(alpha: 0.42),
                width: 1.1,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.13),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: accent.withValues(alpha: 0.32)),
                          ),
                          child: Center(
                            child: TimioHourglassLogo(
                              size: 24,
                              progress: progress,
                              accentColor: accent,
                              isActive: active != null,
                              isUrgent: upcomingCount == 0,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: accent.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      badge,
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.6,
                                        color: accent,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      'TIMIO 48H',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.5,
                                        color: AppColors.textMuted,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                headline,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                trailing,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.amber.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(
                              color: AppColors.amber.withValues(alpha: 0.32),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '$upcomingCount',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.amber,
                                ),
                              ),
                              const SizedBox(width: 3),
                              const Icon(
                                Icons.chevron_right_rounded,
                                size: 15,
                                color: AppColors.amber,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(15),
                    ),
                    child: LinearProgressIndicator(
                      value: active != null ? progress : (upcomingCount == 0 ? 0.0 : 0.08),
                      minHeight: 3,
                      backgroundColor: AppColors.surfaceElevated,
                      color: accent,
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

