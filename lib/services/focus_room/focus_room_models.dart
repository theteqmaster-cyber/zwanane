import '../../core/models/course_model.dart';
import '../../core/models/document_model.dart';
import '../../core/models/note_model.dart';
import '../../core/models/task_model.dart';
import '../../core/models/timio_model.dart';

/// Pure matching utilities connecting Courses to Notak notes, Ulwazi docs,
/// Okum `#coursecode` tasks, and Timio blocks without any database schema changes.
class FocusCourseMatcher {
  FocusCourseMatcher._();

  static final RegExp _hashtagRegex = RegExp(r'#([a-zA-Z0-9_\-]+)');
  static final RegExp _stripSeparatorRegex = RegExp(r'[\s_\-]+');

  /// Normalizes a course code or hashtag token for resilient comparison
  /// (e.g. `"SCS 2203"`, `"scs-2203"`, `"SCS_2203"` -> `"SCS2203"`).
  static String normalizeCode(String raw) {
    return raw.trim().replaceAll(_stripSeparatorRegex, '').toUpperCase();
  }

  /// Canonical lowercase hashtag body without the leading `#` (e.g. `"scs2203"`).
  static String canonicalHashtag(String courseCode) {
    return normalizeCode(courseCode).toLowerCase();
  }

  /// Display hashtag including `#` (e.g. `"#scs2203"`).
  static String displayHashtag(String courseCode) {
    final tag = canonicalHashtag(courseCode);
    return tag.isEmpty ? '' : '#$tag';
  }

  static bool codesMatch(String a, String b) {
    final na = normalizeCode(a);
    final nb = normalizeCode(b);
    return na.isNotEmpty && nb.isNotEmpty && na == nb;
  }

  static List<String> extractHashtags(String text) {
    return _hashtagRegex
        .allMatches(text)
        .map((m) => m.group(1)!.toLowerCase())
        .toSet()
        .toList();
  }

  static bool noteMatchesCourse(NoteModel note, CourseModel course) {
    return codesMatch(note.courseCode, course.code);
  }

  static bool documentMatchesCourse(DocumentModel doc, CourseModel course) {
    return codesMatch(doc.courseCode, course.code);
  }

  /// Matches an Okum task strictly via `#coursecode` hashtags in its title or description.
  static bool taskMatchesCourse(TaskModel task, CourseModel course) {
    final target = normalizeCode(course.code);
    if (target.isEmpty) return false;
    final tags = extractHashtags('${task.title} ${task.description}');
    for (final tag in tags) {
      if (normalizeCode(tag) == target) {
        return true;
      }
    }
    return false;
  }

  /// Appends `#<canonicalTag>` to [text] if no matching course hashtag is already present.
  static String appendCourseHashtag(String text, String courseCode) {
    final trimmed = text.trim();
    final target = normalizeCode(courseCode);
    if (target.isEmpty) return trimmed;

    final existing = extractHashtags(trimmed);
    for (final tag in existing) {
      if (normalizeCode(tag) == target) {
        return trimmed;
      }
    }
    final tag = '#${target.toLowerCase()}';
    return trimmed.isEmpty ? tag : '$trimmed $tag';
  }

  /// Removes redundant `#coursecode` hashtags matching [courseCode] for clean
  /// display inside that course's Focus Room panel (preserves underlying storage).
  static String stripCourseHashtagForDisplay(String text, String courseCode) {
    final target = normalizeCode(courseCode);
    if (target.isEmpty) return text.trim();

    final cleaned = text.replaceAllMapped(_hashtagRegex, (match) {
      final token = match.group(1) ?? '';
      if (normalizeCode(token) == target) {
        return '';
      }
      return match.group(0)!;
    }).replaceAll(RegExp(r'\s{2,}'), ' ').trim();

    return cleaned.isEmpty ? text.trim() : cleaned;
  }

  /// Subtle check to highlight whether a Timio block references [course].
  static bool timioBlockMentionsCourse(TimioBlock block, CourseModel course) {
    final target = normalizeCode(course.code);
    if (target.isEmpty) return false;
    final combinedNorm = normalizeCode('${block.title} ${block.notes}');
    return combinedNorm.contains(target);
  }
}

/// Aggregated honest-truth snapshot of one active course inside Focus Room.
class FocusCourseBundle {
  final CourseModel course;
  final List<NoteModel> notes;
  final List<DocumentModel> documents;
  final List<TaskModel> tasks;

  const FocusCourseBundle({
    required this.course,
    required this.notes,
    required this.documents,
    required this.tasks,
  });

  List<TaskModel> get openTasks => tasks.where((t) => !t.isCompleted).toList();
  List<TaskModel> get completedTasks => tasks.where((t) => t.isCompleted).toList();

  int get openTaskCount => openTasks.length;
  int get completedTaskCount => completedTasks.length;

  NoteModel? get latestNote => notes.isNotEmpty ? notes.first : null;
  DocumentModel? get latestDocument => documents.isNotEmpty ? documents.first : null;
  TaskModel? get nextOpenTask => openTasks.isNotEmpty ? openTasks.first : null;

  DateTime? get lastActivityAt {
    DateTime? latest;
    for (final n in notes) {
      if (latest == null || n.updatedAt.isAfter(latest)) latest = n.updatedAt;
    }
    for (final d in documents) {
      if (latest == null || d.updatedAt.isAfter(latest)) latest = d.updatedAt;
    }
    for (final t in tasks) {
      if (latest == null || t.updatedAt.isAfter(latest)) latest = t.updatedAt;
    }
    return latest;
  }
}

enum FocusPaneKind { note, document, focusy }

enum FocusPaneSlot { left, right }

/// Represents an item currently open inside `LeftV` or `RightV`.
class FocusPaneItem {
  final FocusPaneKind kind;
  final NoteModel? note;
  final DocumentModel? document;
  final String? courseCode;

  const FocusPaneItem._({
    required this.kind,
    this.note,
    this.document,
    this.courseCode,
  });

  factory FocusPaneItem.note(NoteModel note) => FocusPaneItem._(
        kind: FocusPaneKind.note,
        note: note,
      );

  factory FocusPaneItem.document(DocumentModel doc) => FocusPaneItem._(
        kind: FocusPaneKind.document,
        document: doc,
      );

  factory FocusPaneItem.focusy(String courseCode) => FocusPaneItem._(
        kind: FocusPaneKind.focusy,
        courseCode: courseCode,
      );

  String get id {
    switch (kind) {
      case FocusPaneKind.note:
        return note!.id;
      case FocusPaneKind.document:
        return document!.id;
      case FocusPaneKind.focusy:
        return 'focusy_${FocusCourseMatcher.normalizeCode(courseCode ?? '')}';
    }
  }

  String get title {
    switch (kind) {
      case FocusPaneKind.note:
        final t = note!.title.trim();
        return t.isEmpty ? 'Untitled Note' : t;
      case FocusPaneKind.document:
        return document!.title.trim().isNotEmpty ? document!.title : document!.fileName;
      case FocusPaneKind.focusy:
        return 'Focusy AI';
    }
  }

  bool matches(FocusPaneKind targetKind, String targetId) =>
      kind == targetKind && id == targetId;
}

/// Persisted user layout preferences for the desktop Focus Room studio.
class FocusWorkspacePrefs {
  final bool splitMode;
  final double splitRatio;
  final bool leftNotesExpanded;
  final bool rightDocsExpanded;
  final bool bottomTasksExpanded;
  final double bottomTasksHeight;

  const FocusWorkspacePrefs({
    this.splitMode = true,
    this.splitRatio = 0.5,
    this.leftNotesExpanded = true,
    this.rightDocsExpanded = true,
    this.bottomTasksExpanded = false,
    this.bottomTasksHeight = 220.0,
  });

  FocusWorkspacePrefs copyWith({
    bool? splitMode,
    double? splitRatio,
    bool? leftNotesExpanded,
    bool? rightDocsExpanded,
    bool? bottomTasksExpanded,
    double? bottomTasksHeight,
  }) {
    return FocusWorkspacePrefs(
      splitMode: splitMode ?? this.splitMode,
      splitRatio: (splitRatio ?? this.splitRatio).clamp(0.22, 0.78),
      leftNotesExpanded: leftNotesExpanded ?? this.leftNotesExpanded,
      rightDocsExpanded: rightDocsExpanded ?? this.rightDocsExpanded,
      bottomTasksExpanded: bottomTasksExpanded ?? this.bottomTasksExpanded,
      bottomTasksHeight: (bottomTasksHeight ?? this.bottomTasksHeight).clamp(140.0, 380.0),
    );
  }
}

