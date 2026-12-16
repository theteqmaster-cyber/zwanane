import 'package:shared_preferences/shared_preferences.dart';

import '../../core/database/database_helper.dart';
import '../../core/models/course_model.dart';
import '../../core/models/document_model.dart';
import '../../core/models/note_model.dart';
import '../../core/models/task_model.dart';
import 'focus_room_models.dart';

/// Data loader & layout preference persistence for Zwanane Focus Room.
/// Reads directly from Zwanane's existing SQLite tables (Courses, Notes, Documents, Tasks).
class FocusRoomService {
  FocusRoomService._();

  static const String _prefSplitMode = 'focus_room_split_mode_v1';
  static const String _prefSplitRatio = 'focus_room_split_ratio_v1';
  static const String _prefLeftNotes = 'focus_room_left_notes_v1';
  static const String _prefRightDocs = 'focus_room_right_docs_v1';
  static const String _prefBottomTasks = 'focus_room_bottom_tasks_v1';
  static const String _prefBottomHeight = 'focus_room_bottom_height_v1';

  static int _priorityWeight(String priority) {
    switch (priority.toLowerCase()) {
      case 'high':
        return 0;
      case 'medium':
        return 1;
      case 'low':
        return 2;
      default:
        return 3;
    }
  }

  static List<TaskModel> _sortTasks(List<TaskModel> list) {
    list.sort((a, b) {
      if (a.isCompleted != b.isCompleted) {
        return a.isCompleted ? 1 : -1;
      }
      final pw = _priorityWeight(a.priority).compareTo(_priorityWeight(b.priority));
      if (pw != 0) return pw;
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return list;
  }

  /// Loads all active courses and bundles each with its scoped Notak notes,
  /// Ulwazi documents, and `#coursecode`-tagged Okum tasks.
  static Future<({List<FocusCourseBundle> bundles, int totalCourses, int totalLibraryDocs})>
      loadLobbySnapshot() async {
    final results = await Future.wait([
      DatabaseHelper.instance.getAllCourses(),
      DatabaseHelper.instance.getAllNotes(),
      DatabaseHelper.instance.getAllDocuments(),
      DatabaseHelper.instance.getAllTasks(),
    ]);

    final allCourses = results[0] as List<CourseModel>;
    final allNotes = results[1] as List<NoteModel>;
    final allDocs = results[2] as List<DocumentModel>;
    final allTasks = results[3] as List<TaskModel>;

    final activeCourses = allCourses.where((c) => c.isActive).toList()
      ..sort((a, b) => a.code.compareTo(b.code));

    final bundles = <FocusCourseBundle>[];
    for (final course in activeCourses) {
      final courseNotes = allNotes
          .where((n) => FocusCourseMatcher.noteMatchesCourse(n, course))
          .toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

      final courseDocs = allDocs
          .where((d) => FocusCourseMatcher.documentMatchesCourse(d, course))
          .toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

      final courseTasks = _sortTasks(
        allTasks
            .where((t) => FocusCourseMatcher.taskMatchesCourse(t, course))
            .toList(),
      );

      bundles.add(
        FocusCourseBundle(
          course: course,
          notes: courseNotes,
          documents: courseDocs,
          tasks: courseTasks,
        ),
      );
    }

    return (
      bundles: bundles,
      totalCourses: allCourses.length,
      totalLibraryDocs: allDocs.length,
    );
  }

  /// Loads fresh scoped data for a single [course] inside its studio workspace.
  static Future<FocusCourseBundle> loadBundleForCourse(CourseModel course) async {
    final results = await Future.wait([
      DatabaseHelper.instance.getAllNotes(),
      DatabaseHelper.instance.getAllDocuments(),
      DatabaseHelper.instance.getAllTasks(),
    ]);

    final allNotes = results[0] as List<NoteModel>;
    final allDocs = results[1] as List<DocumentModel>;
    final allTasks = results[2] as List<TaskModel>;

    final courseNotes = allNotes
        .where((n) => FocusCourseMatcher.noteMatchesCourse(n, course))
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    final courseDocs = allDocs
        .where((d) => FocusCourseMatcher.documentMatchesCourse(d, course))
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    final courseTasks = _sortTasks(
      allTasks
          .where((t) => FocusCourseMatcher.taskMatchesCourse(t, course))
          .toList(),
    );

    return FocusCourseBundle(
      course: course,
      notes: courseNotes,
      documents: courseDocs,
      tasks: courseTasks,
    );
  }

  static Future<FocusWorkspacePrefs> loadPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return FocusWorkspacePrefs(
        splitMode: prefs.getBool(_prefSplitMode) ?? true,
        splitRatio: (prefs.getDouble(_prefSplitRatio) ?? 0.5).clamp(0.22, 0.78),
        leftNotesExpanded: prefs.getBool(_prefLeftNotes) ?? true,
        rightDocsExpanded: prefs.getBool(_prefRightDocs) ?? true,
        bottomTasksExpanded: prefs.getBool(_prefBottomTasks) ?? false,
        bottomTasksHeight:
            (prefs.getDouble(_prefBottomHeight) ?? 220.0).clamp(140.0, 380.0),
      );
    } catch (_) {
      return const FocusWorkspacePrefs();
    }
  }

  static Future<void> savePrefs(FocusWorkspacePrefs p) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefSplitMode, p.splitMode);
      await prefs.setDouble(_prefSplitRatio, p.splitRatio);
      await prefs.setBool(_prefLeftNotes, p.leftNotesExpanded);
      await prefs.setBool(_prefRightDocs, p.rightDocsExpanded);
      await prefs.setBool(_prefBottomTasks, p.bottomTasksExpanded);
      await prefs.setDouble(_prefBottomHeight, p.bottomTasksHeight);
    } catch (_) {}
  }
}

