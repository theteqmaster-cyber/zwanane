import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/database/database_helper.dart';
import '../../core/models/course_model.dart';
import '../../core/models/document_model.dart';
import '../../core/models/focusy_quiz_model.dart';
import '../../core/models/lecture_log_model.dart';
import '../../core/models/note_model.dart';
import '../../core/models/task_model.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/p2p/device_identity.dart';
import '../../core/p2p/sync_engine.dart';
import '../../core/storage/vault_service.dart';
import '../../core/theme/theme.dart';
import '../focus_room/course_focus_workspace_screen.dart';
import '../focus_room/focus_room_models.dart';
import '../notak/course_management_screen.dart';

enum _CourseHubFilter { all, active, general, hasMaterials, empty }

enum _CourseHubSort { mostActive, mostDocs, recentlyUpdated, alpha }

class _CourseCardSummary {
  final CourseModel course;
  final int docCount;
  final int noteCount;
  final int taskCount;
  final int lectureCount;
  final DateTime? lastActivity;
  final FocusyQuizSet? latestQuiz;

  const _CourseCardSummary({
    required this.course,
    required this.docCount,
    required this.noteCount,
    required this.taskCount,
    required this.lectureCount,
    this.lastActivity,
    this.latestQuiz,
  });

  int get totalMaterials => docCount + noteCount + taskCount + lectureCount;
}

/// Consolidated All-Courses Hub (NUST Academics -> Courses tab).
/// - Clearly preserves Focus Room for active priority modules (`is_active == 1`).
/// - Surfaces ALL courses (Active + General / Archived / Projects) in one place.
/// - Tapping ANY course opens the Focus-Room-style consolidated course studio
///   (Notes + Ulwazi Docs + Okum Tasks + LTrack Lectures + Focusy AI).
class AllCoursesHubScreen extends StatefulWidget {
  const AllCoursesHubScreen({super.key});

  @override
  State<AllCoursesHubScreen> createState() => _AllCoursesHubScreenState();
}

class _AllCoursesHubScreenState extends State<AllCoursesHubScreen> {
  List<_CourseCardSummary> _summaries = [];
  bool _isLoading = true;
  String _searchQuery = '';
  _CourseHubFilter _filter = _CourseHubFilter.all;
  _CourseHubSort _sort = _CourseHubSort.mostActive;
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    SyncEngine.instance.remoteChangeVersion.addListener(_loadAll);
    _loadAll();
  }

  @override
  void dispose() {
    SyncEngine.instance.remoteChangeVersion.removeListener(_loadAll);
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    final results = await Future.wait([
      DatabaseHelper.instance.getAllCourses(),
      DatabaseHelper.instance.getAllDocuments(),
      DatabaseHelper.instance.getAllNotes(),
      DatabaseHelper.instance.getAllTasks(),
      DatabaseHelper.instance.getAllLectureLogs(),
      DatabaseHelper.instance.getAllFocusyQuizzes(),
    ]);

    final courses = results[0] as List<CourseModel>;
    final docs = results[1] as List<DocumentModel>;
    final notes = results[2] as List<NoteModel>;
    final tasks = results[3] as List<TaskModel>;
    final lectures = results[4] as List<LectureLog>;
    final quizzes = results[5] as List<FocusyQuizSet>;

    final list = <_CourseCardSummary>[];
    for (final c in courses) {
      final norm = VaultService.normalizeCode(c.code);
      final cDocs = docs.where((d) => FocusCourseMatcher.documentMatchesCourse(d, c)).toList();
      final cNotes = notes.where((n) => FocusCourseMatcher.noteMatchesCourse(n, c)).toList();
      final cTasks = tasks
          .where((t) => !t.isCompleted && FocusCourseMatcher.taskMatchesCourse(t, c))
          .toList();
      final cLecs = lectures
          .where((l) => VaultService.normalizeCode(l.courseCode) == norm)
          .toList();
      final cQuiz = quizzes
          .where((q) => VaultService.normalizeCode(q.courseCode) == norm)
          .firstOrNull;

      DateTime? latest;
      for (final d in cDocs) {
        if (latest == null || d.updatedAt.isAfter(latest)) latest = d.updatedAt;
      }
      for (final n in cNotes) {
        if (latest == null || n.updatedAt.isAfter(latest)) latest = n.updatedAt;
      }
      for (final l in cLecs) {
        if (latest == null || l.lectureDate.isAfter(latest)) latest = l.lectureDate;
      }

      list.add(_CourseCardSummary(
        course: c,
        docCount: cDocs.length,
        noteCount: cNotes.length,
        taskCount: cTasks.length,
        lectureCount: cLecs.length,
        lastActivity: latest,
        latestQuiz: cQuiz,
      ));
    }

    if (mounted) {
      setState(() {
        _summaries = list;
        _isLoading = false;
      });
    }
  }

  List<_CourseCardSummary> _applyFilterAndSort(List<_CourseCardSummary> source) {
    final q = _searchQuery.trim().toLowerCase();
    final filtered = source.where((s) {
      switch (_filter) {
        case _CourseHubFilter.active:
          if (!s.course.isActive) return false;
          break;
        case _CourseHubFilter.general:
          if (s.course.isActive) return false;
          break;
        case _CourseHubFilter.hasMaterials:
          if (s.totalMaterials == 0) return false;
          break;
        case _CourseHubFilter.empty:
          if (s.totalMaterials > 0) return false;
          break;
        case _CourseHubFilter.all:
          break;
      }
      if (q.isEmpty) return true;
      return s.course.code.toLowerCase().contains(q) ||
          s.course.name.toLowerCase().contains(q);
    }).toList();

    filtered.sort((a, b) {
      switch (_sort) {
        case _CourseHubSort.mostActive:
          final m = b.totalMaterials.compareTo(a.totalMaterials);
          return m != 0 ? m : a.course.code.compareTo(b.course.code);
        case _CourseHubSort.mostDocs:
          final d = b.docCount.compareTo(a.docCount);
          return d != 0 ? d : b.noteCount.compareTo(a.noteCount);
        case _CourseHubSort.recentlyUpdated:
          final at = a.lastActivity?.millisecondsSinceEpoch ?? 0;
          final bt = b.lastActivity?.millisecondsSinceEpoch ?? 0;
          return bt.compareTo(at);
        case _CourseHubSort.alpha:
          return a.course.code.compareTo(b.course.code);
      }
    });
    return filtered;
  }

  Future<void> _togglePinToFocusRoom(CourseModel course) async {
    final currentlyActiveCount = _summaries.where((s) => s.course.isActive).length;
    final nextActive = !course.isActive;
    if (nextActive && currentlyActiveCount >= 4 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tip: Focus Room works best with 3–4 active modules to stay distraction-free.'),
          duration: Duration(seconds: 3),
        ),
      );
    }
    final updated = course.copyWith(isActive: nextActive, updatedAt: DateTime.now());
    await DatabaseHelper.instance.updateCourse(updated, DeviceIdentity.instance.deviceId);
    SyncEngine.instance.notifyLocalMutation();
    SyncEngine.instance.triggerQuickSync();
    await _loadAll();
  }

  void _openCourseWorkspace(CourseModel course) {
    final allCourseList = _summaries.map((s) => s.course).toList();
    final activeList = allCourseList.where((c) => c.isActive).toList();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CourseFocusWorkspaceScreen(
          initialCourse: course,
          activeCourses: course.isActive ? activeList : allCourseList,
          mode: course.isActive
              ? CourseWorkspaceMode.focusRoom
              : CourseWorkspaceMode.generalCourse,
        ),
      ),
    ).then((_) => _loadAll());
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final activeCourses = _summaries.where((s) => s.course.isActive).toList()
      ..sort((a, b) => a.course.code.compareTo(b.course.code));
    final generalOnly = _summaries
        .where((s) => !s.course.isActive && s.course.code.toUpperCase() != 'GENERAL')
        .toList();
    final generalCatcher = _summaries
        .where((s) => s.course.code.toUpperCase() == 'GENERAL')
        .firstOrNull;

    final filteredGeneral = _applyFilterAndSort(
      _filter == _CourseHubFilter.all ? generalOnly : _summaries,
    );

    final isWide = MediaQuery.of(context).size.width >= 820;

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 48),
        children: [
          // Top Header & Manage Courses Button
          Row(
            children: [
              const Icon(Icons.school_rounded, size: 20, color: AppColors.mint),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'All Courses Hub (${_summaries.length})',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    Text(
                      'Tap any course to open its consolidated workspace (Notes, Docs, Tasks & Lectures)',
                      style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const CourseManagementScreen()),
                  ).then((_) => _loadAll());
                },
                icon: const Icon(Icons.tune_rounded, size: 15),
                label: const Text('Manage', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.mint,
                  side: BorderSide(color: AppColors.mint.withValues(alpha: 0.45)),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Section 1: Active in Focus Room (Priority Strip)
          if (_filter == _CourseHubFilter.all && _searchQuery.trim().isEmpty) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    AppColors.mint.withValues(alpha: 0.12),
                    AppColors.cyan.withValues(alpha: 0.06),
                  ],
                ),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.mint.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.spa_rounded, size: 16, color: AppColors.mint),
                      const SizedBox(width: 6),
                      Text(
                        'ACTIVE IN FOCUS ROOM (${activeCourses.length})',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.6,
                          color: AppColors.mint,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => AppNavigation.toNust(context, subTab: 3),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text(
                          'Enter Focus Room →',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: AppColors.mint),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (activeCourses.isEmpty)
                    Text(
                      'No active Focus Room modules yet — tap the pin icon on any course below to focus on it.',
                      style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    )
                  else
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: activeCourses
                          .map((s) => SizedBox(
                                width: isWide ? 260 : double.infinity,
                                child: _buildCourseCard(s, highlightFocusRoom: true),
                              ))
                          .toList(),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          // Search + Sort + Filter Controls
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  style: TextStyle(fontSize: 13, color: AppColors.textPrimary),
                  decoration: InputDecoration(
                    hintText: 'Search all courses by code or name...',
                    prefixIcon: Icon(Icons.search_rounded, size: 18, color: AppColors.textMuted),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: Icon(Icons.clear, size: 16, color: AppColors.textMuted),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              PopupMenuButton<_CourseHubSort>(
                tooltip: 'Sort Courses',
                color: AppColors.surface,
                onSelected: (s) => setState(() => _sort = s),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: _CourseHubSort.mostActive, child: Text('Sort: Most Materials')),
                  PopupMenuItem(value: _CourseHubSort.mostDocs, child: Text('Sort: Most Docs')),
                  PopupMenuItem(value: _CourseHubSort.recentlyUpdated, child: Text('Sort: Recently Updated')),
                  PopupMenuItem(value: _CourseHubSort.alpha, child: Text('Sort: A–Z')),
                ],
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.sort_rounded, size: 16, color: AppColors.textSecondary),
                      const SizedBox(width: 4),
                      Text('Sort', style: TextStyle(fontSize: 11.5, color: AppColors.textPrimary)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _filterChip(_CourseHubFilter.all, 'All (${_summaries.length})'),
                _filterChip(_CourseHubFilter.active, 'Focus Room (${activeCourses.length})'),
                _filterChip(_CourseHubFilter.general, 'General (${_summaries.length - activeCourses.length})'),
                _filterChip(
                  _CourseHubFilter.hasMaterials,
                  'Has Materials (${_summaries.where((s) => s.totalMaterials > 0).length})',
                ),
                _filterChip(
                  _CourseHubFilter.empty,
                  'Empty (${_summaries.where((s) => s.totalMaterials == 0).length})',
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Section 2 Header
          Text(
            _filter == _CourseHubFilter.all
                ? 'GENERAL & ARCHIVED COURSES (${filteredGeneral.length})'
                : 'MATCHING COURSES (${filteredGeneral.length})',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
              color: AppColors.textMuted,
            ),
          ),
          const SizedBox(height: 10),

          if (filteredGeneral.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: Text(
                  'No courses match the current filter.',
                  style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                ),
              ),
            )
          else
            LayoutBuilder(
              builder: (ctx, constraints) {
                final cols = constraints.maxWidth >= 1000
                    ? 3
                    : (constraints.maxWidth >= 620 ? 2 : 1);
                final cardW = (constraints.maxWidth - (cols - 1) * 10) / cols;
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: filteredGeneral
                      .map((s) => SizedBox(
                            width: cardW,
                            child: _buildCourseCard(s, highlightFocusRoom: s.course.isActive),
                          ))
                      .toList(),
                );
              },
            ),

          // GENERAL / Uncategorized Catcher Footer
          if (generalCatcher != null && _filter == _CourseHubFilter.all && _searchQuery.trim().isEmpty) ...[
            const SizedBox(height: 18),
            InkWell(
              onTap: () => _openCourseWorkspace(generalCatcher.course),
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: [
                    Icon(Icons.folder_open_rounded, size: 20, color: AppColors.textSecondary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'GENERAL · Uncategorized Workspace',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                          ),
                          Text(
                            '${generalCatcher.docCount} docs · ${generalCatcher.noteCount} notes · ${generalCatcher.taskCount} tasks (including archived Debts/Debtors notes)',
                            style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _filterChip(_CourseHubFilter f, String label) {
    final sel = _filter == f;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        onTap: () => setState(() => _filter = f),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: sel ? AppColors.mint.withValues(alpha: 0.16) : AppColors.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: sel ? AppColors.mint : AppColors.border),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
              color: sel ? AppColors.mint : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCourseCard(_CourseCardSummary s, {required bool highlightFocusRoom}) {
    final accent = Color(s.course.colorValue);
    return InkWell(
      onTap: () => _openCourseWorkspace(s.course),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: highlightFocusRoom ? accent.withValues(alpha: 0.5) : AppColors.border,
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
                  decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    s.course.code,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: accent),
                  ),
                ),
                if (s.course.isActive)
                  Container(
                    margin: const EdgeInsets.only(right: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.mint.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      'FOCUS',
                      style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: AppColors.mint),
                    ),
                  ),
                IconButton(
                  tooltip: s.course.isActive ? 'Move to General Courses' : 'Pin to Focus Room',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                  icon: Icon(
                    s.course.isActive ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                    size: 15,
                    color: s.course.isActive ? AppColors.mint : AppColors.textMuted,
                  ),
                  onPressed: () => _togglePinToFocusRoom(s.course),
                ),
              ],
            ),
            if (s.course.name.isNotEmpty && s.course.name != s.course.code) ...[
              const SizedBox(height: 2),
              Text(
                s.course.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 5,
              children: [
                _statBadge(Icons.menu_book_rounded, '${s.docCount} docs', AppColors.cyan),
                _statBadge(Icons.edit_note_rounded, '${s.noteCount} notes', AppColors.indigo),
                if (s.lectureCount > 0)
                  _statBadge(Icons.history_edu_rounded, '${s.lectureCount} lecs', AppColors.amber),
                if (s.taskCount > 0)
                  _statBadge(Icons.checklist_rounded, '${s.taskCount} tasks', AppColors.okumPurpleLight),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    s.lastActivity != null
                        ? 'Updated ${DateFormat('d MMM').format(s.lastActivity!)}'
                        : 'No materials yet',
                    style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                  ),
                ),
                if (s.latestQuiz != null && s.latestQuiz!.attemptCount > 0)
                  Text(
                    'Quiz ${s.latestQuiz!.lastScore}/${s.latestQuiz!.questions.length}',
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.amber),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _statBadge(IconData icon, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: color),
          const SizedBox(width: 3),
          Text(text, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color)),
        ],
      ),
    );
  }
}
