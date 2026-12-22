import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/models/course_model.dart';
import '../../../core/models/document_model.dart';
import '../../../core/models/study_log_model.dart';
import '../../../core/models/timio_model.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/theme_controller.dart';
import '../../focus_room/focus_room_models.dart';
import '../../focus_room/focus_room_service.dart';
import '../analytics/timio_analytics_service.dart';
import '../timio_service.dart';
import 'timio_block_sheet.dart';
import 'timio_lock_marquee.dart';

/// Full-screen intrusive takeover overlay rendered above [MainShell] whenever
/// Timio Guard is enabled and the user has 0 active or upcoming blocks.
/// Unlocks Zwanane immediately as soon as 1 valid block (within 48h) is added,
/// or via a 1-tap 25-minute Ulwazi book / Active Course launch from the Netflix marquee.
class TimioTakeoverGate extends StatefulWidget {
  final void Function(
    DocumentModel doc,
    CourseModel course,
    List<CourseModel> activeCourses,
  )? onQuickOpenBook;
  final void Function(
    CourseModel course,
    List<CourseModel> activeCourses,
  )? onQuickOpenCourse;
  final bool autoPlayMarquee;
  final Duration marqueeInterval;

  const TimioTakeoverGate({
    super.key,
    this.onQuickOpenBook,
    this.onQuickOpenCourse,
    this.autoPlayMarquee = true,
    this.marqueeInterval = const Duration(seconds: 2),
  });

  @override
  State<TimioTakeoverGate> createState() => _TimioTakeoverGateState();
}

class _TimioTakeoverGateState extends State<TimioTakeoverGate> {
  static const String _generalCourseKey = 'GENERAL';
  static const int _quickStudyUnlockMinutes = 25;

  final TextEditingController _titleController = TextEditingController();
  String _selectedCourseCode = _generalCourseKey;
  String _category = 'study';
  int _startDelayMinutes = 0; // 0 = Now, 15 = +15m, 30 = +30m, -1 = custom
  DateTime? _customStart;
  int _durationMinutes = 60;
  String? _errorText;
  bool _submitting = false;

  bool _loadingFocusData = true;
  List<FocusCourseBundle> _activeBundles = const [];
  List<StudyLog> _studyLogs = const [];
  List<TimioMarqueeBookPick> _bookPicks = const [];

  @override
  void initState() {
    super.initState();
    _loadActiveFocusContext();
  }

  Future<void> _loadActiveFocusContext() async {
    try {
      final results = await Future.wait([
        FocusRoomService.loadLobbySnapshot(),
        DatabaseHelper.instance.getAllStudyLogs(),
      ]);
      final snapshot = results[0] as ({
        List<FocusCourseBundle> bundles,
        int totalCourses,
        int totalLibraryDocs,
      });
      final logs = results[1] as List<StudyLog>;
      final picks = TimioMarqueeBookSelector.pickUnpredictableBooks(
        activeBundles: snapshot.bundles,
        studyLogs: logs,
        count: 3,
      );
      if (!mounted) return;
      setState(() {
        _activeBundles = snapshot.bundles;
        _studyLogs = logs;
        _bookPicks = picks;
        _loadingFocusData = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingFocusData = false);
    }
  }

  void _reshuffleBooks() {
    if (_activeBundles.isEmpty) return;
    setState(() {
      _bookPicks = TimioMarqueeBookSelector.pickUnpredictableBooks(
        activeBundles: _activeBundles,
        studyLogs: _studyLogs,
        count: 3,
      );
    });
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  DateTime _resolveStart() {
    if (_startDelayMinutes == -1 && _customStart != null) {
      return _customStart!;
    }
    return DateTime.now().add(Duration(minutes: _startDelayMinutes));
  }

  Future<void> _pickCustomStart() async {
    final now = DateTime.now();
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_customStart ?? now),
    );
    if (picked == null || !mounted) return;
    var candidate =
        DateTime(now.year, now.month, now.day, picked.hour, picked.minute);
    if (candidate.isBefore(now.subtract(const Duration(minutes: 2)))) {
      candidate = candidate.add(const Duration(days: 1));
    }
    setState(() {
      _customStart = candidate;
      _startDelayMinutes = -1;
      _errorText = null;
    });
  }

  bool _titleMentionsCourse(String title, String courseCode) {
    final normTitle = title.toUpperCase().replaceAll(RegExp(r'\s+'), '');
    final normCourse = courseCode.toUpperCase().replaceAll(RegExp(r'\s+'), '');
    return normCourse.isNotEmpty && normTitle.contains(normCourse);
  }

  Future<void> _lockInAndUnlock() async {
    if (_submitting) return;
    final start = _resolveStart();
    final end = start.add(Duration(minutes: _durationMinutes));
    final rawTitle = _titleController.text.trim();
    final meta = TimioBlock.categoryMeta(_category);

    String effectiveTitle = rawTitle;
    String notes = '';

    if (_selectedCourseCode != _generalCourseKey) {
      notes = '#course:$_selectedCourseCode';
      if (effectiveTitle.isEmpty) {
        effectiveTitle = '$_selectedCourseCode · ${meta.label}';
      } else if (!_titleMentionsCourse(effectiveTitle, _selectedCourseCode)) {
        effectiveTitle = '$_selectedCourseCode · $effectiveTitle';
      }
    }

    setState(() {
      _submitting = true;
      _errorText = null;
    });

    final err = await TimioService.instance.addBlock(
      title: effectiveTitle,
      category: _category,
      notes: notes,
      startTime: start,
      endTime: end,
    );

    if (!mounted) return;
    if (err != null) {
      setState(() {
        _submitting = false;
        _errorText = err;
      });
    }
  }

  /// 1-tap 25-minute unlock from Slide 2: logs a 25m Ulwazi reading block so
  /// Zwanane stays open for notes, then navigates straight to the chosen book.
  Future<void> _unlockForUlwaziBook(DocumentModel doc, CourseModel course) async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _errorText = null;
    });

    final now = DateTime.now();
    final end = now.add(const Duration(minutes: _quickStudyUnlockMinutes));
    final activeCourses = _activeBundles.map((b) => b.course).toList();

    final err = await TimioService.instance.addBlock(
      title: 'Reading: ${doc.title} (${course.code})',
      category: 'study',
      notes: '#course:${course.code} #ulwazi_quick_read doc_id=${doc.id}',
      startTime: now,
      endTime: end,
    );

    if (err == null) {
      // Fire navigation immediately so unlocking into the book feels instant,
      // while recording the study session in the background.
      widget.onQuickOpenBook?.call(doc, course, activeCourses);
      DatabaseHelper.instance.recordStudySession(doc);
      TimioAnalyticsService.instance.logAppActivity(
        tool: 'ulwazi',
        action: 'lock_window_read',
        courseCode: course.code,
        targetId: doc.id,
        targetTitle: doc.title,
      );
    } else if (mounted) {
      setState(() {
        _submitting = false;
        _errorText = err;
      });
    }
  }

  /// 1-tap 25-minute unlock from Slide 3: logs a 25m Focus Room study block and
  /// launches straight into that active course's Focus Room studio.
  Future<void> _unlockForActiveCourse(CourseModel course) async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _errorText = null;
    });

    final now = DateTime.now();
    final end = now.add(const Duration(minutes: _quickStudyUnlockMinutes));
    final activeCourses = _activeBundles.map((b) => b.course).toList();

    final err = await TimioService.instance.addBlock(
      title: '${course.code} · Focus Room Study',
      category: 'study',
      notes: '#course:${course.code} #focus_room_quick_launch',
      startTime: now,
      endTime: end,
    );

    if (err == null) {
      TimioAnalyticsService.instance.logAppActivity(
        tool: 'focus_room',
        action: 'lock_window_course_launch',
        courseCode: course.code,
        targetId: course.code,
        targetTitle: course.name,
      );
      widget.onQuickOpenCourse?.call(course, activeCourses);
    } else if (mounted) {
      setState(() {
        _submitting = false;
        _errorText = err;
      });
    }
  }

  Future<void> _triggerMomentOfMadness(String reasonTag) async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _errorText = null;
    });
    await TimioService.instance.triggerMomentOfMadness(
      reasonTag: reasonTag,
      source: 'takeover_gate',
    );
    if (!mounted) return;
    setState(() => _submitting = false);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = ThemeController.instance.isDark;
    final start = _resolveStart();
    final end = start.add(Duration(minutes: _durationMinutes));
    final fmt = DateFormat('HH:mm');
    final meta = TimioBlock.categoryMeta(_category);
    final maxH = TimioService.instance.settings.clampedHorizonHours;

    final selectedBundle = _activeBundles
        .where((b) => b.course.code == _selectedCourseCode)
        .firstOrNull;
    final accentColor = selectedBundle != null
        ? Color(selectedBundle.course.colorValue)
        : meta.color;

    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? const [Color(0xFF070B14), Color(0xFF131126), Color(0xFF090F1D)]
                : const [Color(0xFFF8FAFC), Color(0xFFFEF3C7), Color(0xFFF1F5F9)],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              // Top Guard Status Header
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 12, 6),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.rose.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: AppColors.rose.withValues(alpha: 0.4),
                        ),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.lock_clock_rounded,
                            size: 14,
                            color: AppColors.rose,
                          ),
                          SizedBox(width: 6),
                          Text(
                            'TIMIO GUARD ACTIVE',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.9,
                              color: AppColors.rose,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Timio Settings',
                      icon: Icon(
                        Icons.tune_rounded,
                        color: AppColors.textSecondary,
                      ),
                      onPressed: () => showTimioSettingsSheet(context),
                    ),
                  ],
                ),
              ),

              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 28),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: Column(
                        children: [
                          // Netflix-Style 3-Slide Live Hero Marquee (2s smooth transitions)
                          TimioLockMarquee(
                            maxHorizonHours: maxH,
                            activeBundles: _activeBundles,
                            bookPicks: _bookPicks,
                            loadingContent: _loadingFocusData,
                            isBusy: _submitting,
                            autoPlay: widget.autoPlayMarquee,
                            slideInterval: widget.marqueeInterval,
                            onPickBook: _unlockForUlwaziBook,
                            onPickCourse: _unlockForActiveCourse,
                            onReshuffleBooks: _reshuffleBooks,
                          ),
                          const SizedBox(height: 16),

                          // Fast Takeover Claim Card
                          FrostedGlass(
                            useBlur: false,
                            padding: const EdgeInsets.all(18),
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(
                              color: accentColor.withValues(alpha: 0.35),
                              width: 1.2,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextField(
                                  controller: _titleController,
                                  textCapitalization:
                                      TextCapitalization.sentences,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textPrimary,
                                  ),
                                  decoration: InputDecoration(
                                    labelText: 'Your next time-anchored block',
                                    hintText: _selectedCourseCode ==
                                            _generalCourseKey
                                        ? 'e.g. Finish Algorithms lab report'
                                        : 'e.g. $_selectedCourseCode · ${meta.label} (optional)',
                                    prefixIcon: const Icon(
                                      Icons.hourglass_bottom_rounded,
                                      size: 19,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),

                                // ROW 1: Active Focus Room Courses + General (default)
                                SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    children: [
                                      _buildCourseChip(
                                        code: _generalCourseKey,
                                        label: 'General',
                                        color: AppColors.textSecondary,
                                        icon: Icons.public_rounded,
                                      ),
                                      for (final bundle in _activeBundles)
                                        _buildCourseChip(
                                          code: bundle.course.code,
                                          label: bundle.course.code,
                                          color: Color(bundle.course.colorValue),
                                          icon: Icons.school_rounded,
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 12),

                                // ROW 2: Upgraded Category Tags (Assignment, Test, Research added; Deep Focus removed)
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: TimioBlock.categories.map((cat) {
                                    final selected = _category == cat.id;
                                    return InkWell(
                                      key: Key('timio_gate_cat_${cat.id}'),
                                      onTap: () =>
                                          setState(() => _category = cat.id),
                                      borderRadius: BorderRadius.circular(10),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 6,
                                        ),
                                        decoration: BoxDecoration(
                                          color: selected
                                              ? cat.color
                                                  .withValues(alpha: 0.18)
                                              : AppColors.surfaceElevated,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                            color: selected
                                                ? cat.color
                                                : AppColors.border,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              cat.icon,
                                              size: 14,
                                              color: cat.color,
                                            ),
                                            const SizedBox(width: 5),
                                            Text(
                                              cat.label,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: selected
                                                    ? FontWeight.w700
                                                    : FontWeight.w500,
                                                color: selected
                                                    ? cat.color
                                                    : AppColors.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                                const SizedBox(height: 14),

                                // Start Time Selector
                                Text(
                                  'START TIME',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.9,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    ChoiceChip(
                                      label: const Text('Right Now'),
                                      selected: _startDelayMinutes == 0,
                                      onSelected: (_) => setState(
                                        () => _startDelayMinutes = 0,
                                      ),
                                    ),
                                    ChoiceChip(
                                      label: const Text('+15m'),
                                      selected: _startDelayMinutes == 15,
                                      onSelected: (_) => setState(
                                        () => _startDelayMinutes = 15,
                                      ),
                                    ),
                                    ChoiceChip(
                                      label: const Text('+30m'),
                                      selected: _startDelayMinutes == 30,
                                      onSelected: (_) => setState(
                                        () => _startDelayMinutes = 30,
                                      ),
                                    ),
                                    ChoiceChip(
                                      label: Text(
                                        _startDelayMinutes == -1 &&
                                                _customStart != null
                                            ? fmt.format(_customStart!)
                                            : 'Pick Time',
                                      ),
                                      selected: _startDelayMinutes == -1,
                                      onSelected: (_) => _pickCustomStart(),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),

                                // Duration Selector
                                Text(
                                  'DURATION',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.9,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [30, 45, 60, 90, 120].map((mins) {
                                    final label = mins >= 60
                                        ? (mins % 60 == 0
                                            ? '${mins ~/ 60}h'
                                            : '${mins ~/ 60}.5h')
                                        : '${mins}m';
                                    return ChoiceChip(
                                      label: Text(label),
                                      selected: _durationMinutes == mins,
                                      onSelected: (_) => setState(
                                        () => _durationMinutes = mins,
                                      ),
                                    );
                                  }).toList(),
                                ),
                                const SizedBox(height: 14),

                                // Live schedule summary pill
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceElevated,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: AppColors.border),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.schedule_rounded,
                                        size: 16,
                                        color: meta.color,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '${fmt.format(start)} – ${fmt.format(end)} • ${_durationMinutes >= 60 ? "${_durationMinutes ~/ 60}h ${_durationMinutes % 60}m" : "${_durationMinutes}m"}${_selectedCourseCode != _generalCourseKey ? " · $_selectedCourseCode" : ""}',
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.textPrimary,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        'Max ${maxH}h',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: AppColors.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),

                                if (_errorText != null) ...[
                                  const SizedBox(height: 10),
                                  Text(
                                    _errorText!,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.rose,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 16),

                                ElevatedButton.icon(
                                  onPressed:
                                      _submitting ? null : _lockInAndUnlock,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: meta.color,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 15,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.lock_open_rounded,
                                    size: 19,
                                  ),
                                  label: const Text(
                                    'Lock In & Unlock Zwanane',
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),

                          // Honest 5-minute Bypass Strip: Moment of Madness
                          Container(
                            key: const Key('moment_of_madness_strip'),
                            padding: const EdgeInsets.fromLTRB(16, 13, 16, 14),
                            decoration: BoxDecoration(
                              color: AppColors.rose
                                  .withValues(alpha: isDark ? 0.09 : 0.06),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: AppColors.rose.withValues(alpha: 0.30),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(6),
                                      decoration: BoxDecoration(
                                        color: AppColors.rose
                                            .withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(9),
                                      ),
                                      child: const Icon(
                                        Icons.local_fire_department_rounded,
                                        size: 16,
                                        color: AppColors.rose,
                                      ),
                                    ),
                                    const SizedBox(width: 9),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Moment of Madness · 5-Min Bypass',
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w800,
                                              color: AppColors.textPrimary,
                                            ),
                                          ),
                                          Text(
                                            'Need Zwanane real quick? Pick an honest tag instead of faking a block — logged for lost-time analytics.',
                                            style: TextStyle(
                                              fontSize: 11,
                                              height: 1.3,
                                              color: AppColors.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: TimioBlock
                                      .momentOfMadnessReasonTags
                                      .map((tag) {
                                    return ActionChip(
                                      key: Key('moment_of_madness_tag_$tag'),
                                      avatar: const Icon(
                                        Icons.bolt_rounded,
                                        size: 15,
                                        color: AppColors.rose,
                                      ),
                                      label: Text(
                                        '$tag (5m)',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.rose,
                                        ),
                                      ),
                                      backgroundColor: AppColors.rose
                                          .withValues(alpha: 0.12),
                                      side: BorderSide(
                                        color: AppColors.rose
                                            .withValues(alpha: 0.42),
                                      ),
                                      onPressed: _submitting
                                          ? null
                                          : () => _triggerMomentOfMadness(tag),
                                    );
                                  }).toList(),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCourseChip({
    required String code,
    required String label,
    required Color color,
    required IconData icon,
  }) {
    final selected = _selectedCourseCode == code;
    final chipColor =
        code == _generalCourseKey ? AppColors.primaryLight : color;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        key: Key('timio_gate_course_$code'),
        onTap: () {
          setState(() {
            _selectedCourseCode = code;
            _errorText = null;
          });
        },
        borderRadius: BorderRadius.circular(18),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? chipColor.withValues(alpha: 0.20)
                : AppColors.surfaceElevated,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? chipColor : AppColors.border,
              width: selected ? 1.3 : 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (code != _generalCourseKey)
                Container(
                  width: 7,
                  height: 7,
                  margin: const EdgeInsets.only(right: 6),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color,
                  ),
                )
              else ...[
                Icon(
                  icon,
                  size: 13,
                  color: selected ? chipColor : AppColors.textMuted,
                ),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected ? chipColor : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
