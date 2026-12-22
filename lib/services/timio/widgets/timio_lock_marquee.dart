import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/models/course_model.dart';
import '../../../core/models/document_model.dart';
import '../../../core/models/study_log_model.dart';
import '../../../core/theme/theme.dart';
import '../../focus_room/focus_room_models.dart';
import '../../focus_room/widgets/focus_side_panels.dart';
import 'timio_hourglass_logo.dart';

/// A single Ulwazi book candidate surfaced in the Timio Lock Window marquee.
class TimioMarqueeBookPick {
  final DocumentModel doc;
  final CourseModel course;
  final String badgeLabel; // 'TOP READ', 'RECENT', 'WILD PICK'
  final int interactionCount;

  const TimioMarqueeBookPick({
    required this.doc,
    required this.course,
    required this.badgeLabel,
    this.interactionCount = 0,
  });
}

/// Pure, unit-testable unpredictable selector that blends top-interacted,
/// recently touched, and wildcard random Ulwazi docs strictly from active
/// Focus Room courses.
class TimioMarqueeBookSelector {
  TimioMarqueeBookSelector._();

  static List<TimioMarqueeBookPick> pickUnpredictableBooks({
    required List<FocusCourseBundle> activeBundles,
    required List<StudyLog> studyLogs,
    int count = 3,
    math.Random? random,
  }) {
    final rng = random ?? math.Random();
    final docPool = <({DocumentModel doc, CourseModel course})>[];
    final seenIds = <String>{};

    for (final bundle in activeBundles) {
      if (!bundle.course.isActive) continue;
      for (final doc in bundle.documents) {
        if (seenIds.add(doc.id)) {
          docPool.add((doc: doc, course: bundle.course));
        }
      }
    }

    if (docPool.isEmpty) return const [];

    final interactionCounts = <String, int>{};
    final lastTouched = <String, DateTime>{};
    for (final log in studyLogs) {
      if (log.isFocusRoomOpen) continue;
      interactionCounts[log.documentId] =
          (interactionCounts[log.documentId] ?? 0) + 1;
      final existing = lastTouched[log.documentId];
      if (existing == null || log.timestamp.isAfter(existing)) {
        lastTouched[log.documentId] = log.timestamp;
      }
    }

    // Build ranked sub-pools
    final byInteraction = List.of(docPool)
      ..sort((a, b) {
        final cCmp = (interactionCounts[b.doc.id] ?? 0)
            .compareTo(interactionCounts[a.doc.id] ?? 0);
        if (cCmp != 0) return cCmp;
        return b.doc.updatedAt.compareTo(a.doc.updatedAt);
      });

    final byRecent = List.of(docPool)
      ..sort((a, b) {
        final aTime = lastTouched[a.doc.id] ?? a.doc.updatedAt;
        final bTime = lastTouched[b.doc.id] ?? b.doc.updatedAt;
        return bTime.compareTo(aTime);
      });

    final picks = <TimioMarqueeBookPick>[];
    final pickedDocIds = <String>{};
    final pickedCourses = <String>{};

    void addCandidate(
      ({DocumentModel doc, CourseModel course}) cand,
      String badge,
    ) {
      pickedDocIds.add(cand.doc.id);
      pickedCourses.add(cand.course.code.toUpperCase());
      picks.add(
        TimioMarqueeBookPick(
          doc: cand.doc,
          course: cand.course,
          badgeLabel: badge,
          interactionCount: interactionCounts[cand.doc.id] ?? 0,
        ),
      );
    }

    ({DocumentModel doc, CourseModel course})? chooseFromTop(
      List<({DocumentModel doc, CourseModel course})> list, {
      required int topWindow,
      bool preferFreshCourse = false,
    }) {
      final remaining =
          list.where((e) => !pickedDocIds.contains(e.doc.id)).toList();
      if (remaining.isEmpty) return null;

      final window = remaining.take(math.min(topWindow, remaining.length)).toList();
      if (preferFreshCourse) {
        final fresh = window
            .where((e) => !pickedCourses.contains(e.course.code.toUpperCase()))
            .toList();
        if (fresh.isNotEmpty) {
          return fresh[rng.nextInt(fresh.length)];
        }
      }
      return window[rng.nextInt(window.length)];
    }

    // Unpredictable roll order: randomly vary whether slot 1 favors top-interacted or recent
    final leadWithTop = rng.nextBool();
    final hasAnyInteractions = interactionCounts.isNotEmpty;

    // Slot 1: Top Read or Recent (weighted random from top-4 so it never repeats robotically)
    if (picks.length < count) {
      if (leadWithTop && hasAnyInteractions) {
        final c = chooseFromTop(byInteraction, topWindow: 4);
        if (c != null) {
          final isInteracted = (interactionCounts[c.doc.id] ?? 0) > 0;
          addCandidate(c, isInteracted ? 'TOP READ' : 'RECENT');
        }
      } else {
        final c = chooseFromTop(byRecent, topWindow: 5);
        if (c != null) {
          addCandidate(c, 'RECENT');
        }
      }
    }

    // Slot 2: Opposite signal preferring a different active course for diversity
    if (picks.length < count) {
      final c = leadWithTop
          ? chooseFromTop(byRecent, topWindow: 6, preferFreshCourse: true)
          : chooseFromTop(
              hasAnyInteractions ? byInteraction : byRecent,
              topWindow: 5,
              preferFreshCourse: true,
            );
      if (c != null) {
        final cnt = interactionCounts[c.doc.id] ?? 0;
        addCandidate(c, (!leadWithTop && cnt > 0) ? 'TOP READ' : 'RECENT');
      }
    }

    // Slot 3+: Pure unpredictable Wildcard across all remaining active-course books
    while (picks.length < count) {
      final remaining =
          docPool.where((e) => !pickedDocIds.contains(e.doc.id)).toList();
      if (remaining.isEmpty) break;
      final freshCourse = remaining
          .where((e) => !pickedCourses.contains(e.course.code.toUpperCase()))
          .toList();
      final source = (freshCourse.isNotEmpty && rng.nextDouble() < 0.72)
          ? freshCourse
          : remaining;
      final chosen = source[rng.nextInt(source.length)];
      addCandidate(chosen, 'WILD PICK');
    }

    // Shuffle final display order subtly so card positions stay fresh
    if (picks.length > 1) {
      picks.shuffle(rng);
    }

    return picks;
  }
}

/// Netflix-style 3-slide live marquee at the top of [TimioTakeoverGate].
/// Cycles smoothly every [slideInterval] (default 2s) through:
///   0. "What Must You Be Doing?" Timio Guard Hero
///   1. 3 Unpredictable Ulwazi Books across Active Focus Room Courses (tap -> 25m Read)
///   2. Active Focus Room Courses with procedurally generated color themes (tap -> 25m Focus)
class TimioLockMarquee extends StatefulWidget {
  final int maxHorizonHours;
  final List<FocusCourseBundle> activeBundles;
  final List<TimioMarqueeBookPick> bookPicks;
  final bool loadingContent;
  final bool isBusy;
  final Duration slideInterval;
  final bool autoPlay;
  final void Function(DocumentModel doc, CourseModel course) onPickBook;
  final ValueChanged<CourseModel> onPickCourse;
  final VoidCallback? onReshuffleBooks;

  const TimioLockMarquee({
    super.key,
    required this.maxHorizonHours,
    required this.activeBundles,
    required this.bookPicks,
    required this.onPickBook,
    required this.onPickCourse,
    this.loadingContent = false,
    this.isBusy = false,
    this.slideInterval = const Duration(seconds: 2),
    this.autoPlay = true,
    this.onReshuffleBooks,
  });

  @override
  State<TimioLockMarquee> createState() => _TimioLockMarqueeState();
}

class _TimioLockMarqueeState extends State<TimioLockMarquee> {
  static const int _slideCount = 3;
  static const List<({String label, IconData icon})> _slideMeta = [
    (label: 'Guard', icon: Icons.hourglass_top_rounded),
    (label: 'Ulwazi', icon: Icons.auto_stories_rounded),
    (label: 'Courses', icon: Icons.school_rounded),
  ];

  int _currentSlide = 0;
  bool _isHovered = false;
  DateTime? _manualPauseUntil;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  @override
  void didUpdateWidget(covariant TimioLockMarquee oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.autoPlay != widget.autoPlay ||
        oldWidget.slideInterval != widget.slideInterval) {
      _timer?.cancel();
      _startTimer();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startTimer() {
    if (!widget.autoPlay) return;
    _timer?.cancel();
    _timer = Timer.periodic(widget.slideInterval, (_) {
      if (!mounted || _isHovered || widget.isBusy) return;
      final pauseUntil = _manualPauseUntil;
      if (pauseUntil != null && DateTime.now().isBefore(pauseUntil)) {
        return;
      }
      setState(() {
        _currentSlide = (_currentSlide + 1) % _slideCount;
      });
    });
  }

  void _jumpToSlide(int index) {
    setState(() {
      _currentSlide = index % _slideCount;
      // Pause auto-advance briefly after explicit manual selection so user can read/tap calmly
      _manualPauseUntil = DateTime.now().add(const Duration(seconds: 5));
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screenW = MediaQuery.sizeOf(context).width;
    final isCompact = screenW < 460;

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragEnd: (details) {
          final v = details.primaryVelocity ?? 0;
          if (v < -180) {
            _jumpToSlide((_currentSlide + 1) % _slideCount);
          } else if (v > 180) {
            _jumpToSlide((_currentSlide - 1 + _slideCount) % _slideCount);
          }
        },
        child: Column(
          key: const Key('timio_lock_marquee'),
          mainAxisSize: MainAxisSize.min,
          children: [
            // Fixed-height cinematic marquee showcase stage (zero vertical jitter on slide swap!)
            SizedBox(
              height: isCompact ? 236 : 228,
              width: double.infinity,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 520),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) {
                  final slide = Tween<Offset>(
                    begin: const Offset(0.06, 0),
                    end: Offset.zero,
                  ).animate(animation);
                  final scale = Tween<double>(begin: 0.97, end: 1.0)
                      .animate(animation);
                  return FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: slide,
                      child: ScaleTransition(scale: scale, child: child),
                    ),
                  );
                },
                child: _buildSlide(_currentSlide, isDark, isCompact),
              ),
            ),
            const SizedBox(height: 10),

            // Sleek Netflix-style Slide Indicator Pills
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(_slideCount, (i) {
                final active = i == _currentSlide;
                final meta = _slideMeta[i];
                final activeColor = i == 0
                    ? AppColors.amber
                    : (i == 1 ? AppColors.cyan : AppColors.mint);

                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: InkWell(
                    key: Key('timio_marquee_dot_$i'),
                    onTap: () => _jumpToSlide(i),
                    borderRadius: BorderRadius.circular(20),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 280),
                      curve: Curves.easeOutCubic,
                      padding: EdgeInsets.symmetric(
                        horizontal: active ? 11 : 8,
                        vertical: 4.5,
                      ),
                      decoration: BoxDecoration(
                        color: active
                            ? activeColor.withValues(alpha: isDark ? 0.20 : 0.14)
                            : AppColors.surface.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: active
                              ? activeColor.withValues(alpha: 0.65)
                              : AppColors.borderSubtle,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            meta.icon,
                            size: 12,
                            color: active ? activeColor : AppColors.textMuted,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            meta.label,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight:
                                  active ? FontWeight.w800 : FontWeight.w600,
                              color: active ? activeColor : AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSlide(int index, bool isDark, bool isCompact) {
    switch (index) {
      case 0:
        return _buildGuardHeroSlide(isDark);
      case 1:
        return _buildUlwaziBooksSlide(isDark, isCompact);
      default:
        return _buildActiveCoursesSlide(isDark, isCompact);
    }
  }

  // =========================================================================
  // SLIDE 0: Classic Timio Guard Prompt ("What Must You Be Doing?")
  // =========================================================================
  Widget _buildGuardHeroSlide(bool isDark) {
    return Container(
      key: const ValueKey('marquee_slide_guard'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [
                  AppColors.amber.withValues(alpha: 0.10),
                  AppColors.surface.withValues(alpha: 0.72),
                  AppColors.okumPurple.withValues(alpha: 0.12),
                ]
              : [
                  const Color(0xFFFFFBEB),
                  Colors.white.withValues(alpha: 0.92),
                  const Color(0xFFF5F3FF),
                ],
        ),
        border: Border.all(
          color: AppColors.amber.withValues(alpha: isDark ? 0.30 : 0.38),
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const TimioHourglassLogo(
            size: 72,
            progress: 0.92,
            accentColor: AppColors.amber,
            isUrgent: true,
          ),
          const SizedBox(height: 12),
          Text(
            'What Must You Be Doing?',
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Your ${widget.maxHorizonHours}h Timio timeline is empty. Lock in 1 block below — or tap an Ulwazi book / active course to unlock 25m instantly.',
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.38,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // SLIDE 1: Unpredictable 3-Book Ulwazi Showcase (1-Tap 25m Unlock & Open)
  // =========================================================================
  Widget _buildUlwaziBooksSlide(bool isDark, bool isCompact) {
    return Container(
      key: const ValueKey('marquee_slide_ulwazi'),
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [
                  AppColors.cyan.withValues(alpha: 0.13),
                  const Color(0xFF0E1628).withValues(alpha: 0.90),
                  AppColors.indigo.withValues(alpha: 0.14),
                ]
              : [
                  const Color(0xFFECFEFF),
                  Colors.white.withValues(alpha: 0.95),
                  const Color(0xFFEEF2FF),
                ],
        ),
        border: Border.all(
          color: AppColors.cyan.withValues(alpha: isDark ? 0.34 : 0.40),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.cyan.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.cyan.withValues(alpha: 0.4)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.auto_stories_rounded, size: 12, color: AppColors.cyan),
                        SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            'ULWAZI · 25M QUICK READ',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                              color: AppColors.cyan,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              if (widget.onReshuffleBooks != null && widget.bookPicks.isNotEmpty)
                InkWell(
                  key: const Key('timio_marquee_shuffle_books'),
                  onTap: () {
                    _manualPauseUntil =
                        DateTime.now().add(const Duration(seconds: 5));
                    widget.onReshuffleBooks?.call();
                  },
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.casino_outlined,
                          size: 13,
                          color: AppColors.textSecondary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Shuffle',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 9),
          Expanded(
            child: widget.loadingContent
                ? const Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: AppColors.cyan,
                      ),
                    ),
                  )
                : widget.bookPicks.isEmpty
                    ? Center(
                        child: Text(
                          'Add books to your Active Focus Room courses in Ulwazi to unlock 1-tap 25m reading cards here.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      )
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          final picks = widget.bookPicks.take(3).toList();
                          if (constraints.maxWidth < 360) {
                            return ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: picks.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 9),
                              itemBuilder: (context, i) => SizedBox(
                                width: 146,
                                child: _buildBookCard(picks[i], isDark),
                              ),
                            );
                          }
                          return Row(
                            children: [
                              for (int i = 0; i < picks.length; i++) ...[
                                if (i > 0) const SizedBox(width: 9),
                                Expanded(
                                  child: _buildBookCard(picks[i], isDark),
                                ),
                              ],
                            ],
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildBookCard(TimioMarqueeBookPick pick, bool isDark) {
    final courseColor = Color(pick.course.colorValue);
    final badgeColor = pick.badgeLabel == 'WILD PICK'
        ? AppColors.amber
        : (pick.badgeLabel == 'TOP READ' ? AppColors.mint : AppColors.cyan);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: Key('timio_marquee_book_${pick.doc.id}'),
        onTap: widget.isBusy
            ? null
            : () => widget.onPickBook(pick.doc, pick.course),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: isDark
                ? const Color(0xFF131D33).withValues(alpha: 0.92)
                : Colors.white.withValues(alpha: 0.96),
            border: Border.all(
              color: courseColor.withValues(alpha: isDark ? 0.40 : 0.32),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.06),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Cover Thumbnail Banner
              Expanded(
                flex: 5,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    FocusDocThumbnail(
                      doc: pick.doc,
                      width: 180,
                      height: 92,
                      borderRadius: 0,
                      showExtBadge: false,
                    ),
                    // Subtle cinematic scrim
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.35),
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.55),
                          ],
                        ),
                      ),
                    ),
                    // Top Course + Unpredictable Pick Tag
                    Positioned(
                      top: 5,
                      left: 5,
                      right: 5,
                      child: Row(
                        children: [
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: courseColor.withValues(alpha: 0.88),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                pick.course.code,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4.5,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.62),
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: badgeColor.withValues(alpha: 0.7),
                                  width: 0.7,
                                ),
                              ),
                              child: Text(
                                pick.badgeLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 7.5,
                                  fontWeight: FontWeight.w800,
                                  color: badgeColor,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Book Title + 25m Unlock Cue
              Expanded(
                flex: 5,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          pick.doc.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            height: 1.22,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Icon(
                            Icons.play_circle_fill_rounded,
                            size: 13,
                            color: courseColor,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              'Unlock 25m',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: courseColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // =========================================================================
  // SLIDE 2: Active Focus Room Courses ($X Procedurally Themed Cards)
  // =========================================================================
  Widget _buildActiveCoursesSlide(bool isDark, bool isCompact) {
    final bundles = widget.activeBundles;
    return Container(
      key: const ValueKey('marquee_slide_courses'),
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [
                  AppColors.mint.withValues(alpha: 0.12),
                  const Color(0xFF0E1628).withValues(alpha: 0.90),
                  AppColors.okumPurple.withValues(alpha: 0.14),
                ]
              : [
                  const Color(0xFFECFDF5),
                  Colors.white.withValues(alpha: 0.95),
                  const Color(0xFFF5F3FF),
                ],
        ),
        border: Border.all(
          color: AppColors.mint.withValues(alpha: isDark ? 0.34 : 0.40),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.mint.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.mint.withValues(alpha: 0.4)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.school_rounded, size: 12, color: AppColors.mint),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            'ACTIVE COURSES · FOCUS ROOM (${bundles.length})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                              color: AppColors.mint,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '25m studio',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Expanded(
            child: widget.loadingContent
                ? const Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: AppColors.mint,
                      ),
                    ),
                  )
                : bundles.isEmpty
                    ? Center(
                        child: Text(
                          'Set active modules in Course Settings to see your live Focus Room course deck here.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      )
                    : ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: bundles.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 10),
                        itemBuilder: (context, i) => _ProceduralCourseThemeCard(
                          bundle: bundles[i],
                          isBusy: widget.isBusy,
                          onTap: () => widget.onPickCourse(bundles[i].course),
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}

/// Procedurally themed Focus Room course card generated dynamically from
/// `course.colorValue`: rich color-matched gradient, geometric CustomPainter art,
/// prominent Course Code, and full Course Name truncated neatly with `...`.
class _ProceduralCourseThemeCard extends StatelessWidget {
  final FocusCourseBundle bundle;
  final bool isBusy;
  final VoidCallback onTap;

  const _ProceduralCourseThemeCard({
    required this.bundle,
    required this.isBusy,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final course = bundle.course;
    final base = Color(course.colorValue);
    final hsl = HSLColor.fromColor(base);
    final deep = hsl
        .withLightness((hsl.lightness * 0.34).clamp(0.10, 0.28))
        .withSaturation((hsl.saturation * 0.92).clamp(0.35, 0.90))
        .toColor();
    final mid = hsl
        .withLightness((hsl.lightness * 0.56).clamp(0.18, 0.44))
        .toColor();
    final glow = hsl
        .withHue((hsl.hue + 24) % 360)
        .withLightness((hsl.lightness * 1.18).clamp(0.45, 0.78))
        .toColor();

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: Key('timio_marquee_course_${course.code}'),
        onTap: isBusy ? null : onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          width: 162,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [mid, deep],
            ),
            border: Border.all(
              color: glow.withValues(alpha: 0.45),
              width: 1.1,
            ),
            boxShadow: [
              BoxShadow(
                color: base.withValues(alpha: 0.24),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              // Procedurally painted theme artwork based on course color & code
              Positioned.fill(
                child: CustomPaint(
                  painter: _CourseThemeArtworkPainter(
                    accentColor: glow,
                    seed: course.code.hashCode,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 11, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'ACTIVE',
                            style: TextStyle(
                              fontSize: 8,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const Spacer(),
                        const Icon(
                          Icons.arrow_forward_rounded,
                          size: 14,
                          color: Colors.white70,
                        ),
                      ],
                    ),
                    const Spacer(),
                    // Prominent Course Code
                    Text(
                      course.code,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.3,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    // Full Course Name with ... below
                    Text(
                      course.name.trim().isEmpty
                          ? 'Active Study Module'
                          : course.name.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: Colors.white.withValues(alpha: 0.86),
                      ),
                    ),
                    const SizedBox(height: 8),
                    // Compact counts + 25m cue
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${bundle.documents.length} docs · ${bundle.notes.length} notes',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.white.withValues(alpha: 0.74),
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5.5,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.26),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            '25m',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Zero-asset procedural geometric artwork generated from each course's color & hash.
class _CourseThemeArtworkPainter extends CustomPainter {
  final Color accentColor;
  final int seed;

  const _CourseThemeArtworkPainter({
    required this.accentColor,
    required this.seed,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final variant = seed.abs() % 3;

    // Soft radial aura in upper-right corner
    final auraCenter = Offset(
      size.width * (variant == 1 ? 0.18 : 0.86),
      size.height * (variant == 2 ? 0.80 : 0.16),
    );
    final auraPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          accentColor.withValues(alpha: 0.34),
          accentColor.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: auraCenter, radius: size.width * 0.72));
    canvas.drawCircle(auraCenter, size.width * 0.72, auraPaint);

    // Subtle concentric orbital arcs
    final ringPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.11)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    canvas.drawCircle(auraCenter, size.width * 0.30, ringPaint);
    canvas.drawCircle(auraCenter, size.width * 0.48, ringPaint);

    // Subtle dot matrix motif
    final dotPaint = Paint()..color = Colors.white.withValues(alpha: 0.10);
    final startX = variant == 1 ? size.width * 0.56 : 12.0;
    for (int r = 0; r < 3; r++) {
      for (int c = 0; c < 4; c++) {
        canvas.drawCircle(
          Offset(startX + c * 11.0, size.height * 0.28 + r * 11.0),
          1.2,
          dotPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CourseThemeArtworkPainter oldDelegate) {
    return oldDelegate.accentColor != accentColor || oldDelegate.seed != seed;
  }
}
