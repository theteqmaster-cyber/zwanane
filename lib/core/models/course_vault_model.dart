import 'dart:convert';

class QuizItem {
  final String q;
  final String a;

  const QuizItem({
    required this.q,
    required this.a,
  });

  factory QuizItem.fromJson(Map<String, dynamic> json) {
    return QuizItem(
      q: json['q'] as String? ?? '',
      a: json['a'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'q': q,
        'a': a,
      };
}

class CourseTopic {
  final String topicId;
  final String title;
  final String cleanedNotes;
  final List<String> formulas;
  final List<String> commonTraps;
  final List<QuizItem> quizBank;
  final String masteryStatus; // 'needs_review' | 'in_progress' | 'mastered'

  const CourseTopic({
    required this.topicId,
    required this.title,
    this.cleanedNotes = '',
    this.formulas = const [],
    this.commonTraps = const [],
    this.quizBank = const [],
    this.masteryStatus = 'needs_review',
  });

  CourseTopic copyWith({
    String? title,
    String? cleanedNotes,
    List<String>? formulas,
    List<String>? commonTraps,
    List<QuizItem>? quizBank,
    String? masteryStatus,
  }) {
    return CourseTopic(
      topicId: topicId,
      title: title ?? this.title,
      cleanedNotes: cleanedNotes ?? this.cleanedNotes,
      formulas: formulas ?? this.formulas,
      commonTraps: commonTraps ?? this.commonTraps,
      quizBank: quizBank ?? this.quizBank,
      masteryStatus: masteryStatus ?? this.masteryStatus,
    );
  }

  factory CourseTopic.fromJson(Map<String, dynamic> json) {
    return CourseTopic(
      topicId: json['topic_id'] as String? ?? '',
      title: json['title'] as String? ?? 'Untitled Topic',
      cleanedNotes: json['cleaned_notes'] as String? ?? '',
      formulas: (json['formulas'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      commonTraps: (json['common_traps'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      quizBank: (json['quiz_bank'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .map(QuizItem.fromJson)
              .toList() ??
          const [],
      masteryStatus: json['mastery_status'] as String? ?? 'needs_review',
    );
  }

  Map<String, dynamic> toJson() => {
        'topic_id': topicId,
        'title': title,
        'cleaned_notes': cleanedNotes,
        'formulas': formulas,
        'common_traps': commonTraps,
        'quiz_bank': quizBank.map((q) => q.toJson()).toList(),
        'mastery_status': masteryStatus,
      };
}

class CourseVault {
  final String courseCode;
  final String courseTitle;
  final DateTime lastCompiled;
  final List<CourseTopic> topics;

  const CourseVault({
    required this.courseCode,
    required this.courseTitle,
    required this.lastCompiled,
    this.topics = const [],
  });

  int get masteredCount =>
      topics.where((t) => t.masteryStatus == 'mastered').length;

  /// Canonical file stem (safe alphanumeric + underscore)
  String get safeFileStem =>
      courseCode.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_').toUpperCase();

  CourseVault copyWith({
    String? courseTitle,
    DateTime? lastCompiled,
    List<CourseTopic>? topics,
  }) {
    return CourseVault(
      courseCode: courseCode,
      courseTitle: courseTitle ?? this.courseTitle,
      lastCompiled: lastCompiled ?? this.lastCompiled,
      topics: topics ?? this.topics,
    );
  }

  factory CourseVault.fromJson(Map<String, dynamic> json) {
    final parsedDate = DateTime.tryParse(json['last_compiled'] as String? ?? '') ??
        DateTime.now().toUtc();
    return CourseVault(
      courseCode: (json['course_code'] as String? ?? 'GENERAL').trim(),
      courseTitle: (json['course_title'] as String? ?? 'Course Knowledge Vault').trim(),
      lastCompiled: parsedDate.toUtc(),
      topics: (json['topics'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .map(CourseTopic.fromJson)
              .toList() ??
          const [],
    );
  }

  Map<String, dynamic> toJson() => {
        'course_code': courseCode,
        'course_title': courseTitle,
        'last_compiled': lastCompiled.toUtc().toIso8601String(),
        'topics': topics.map((t) => t.toJson()).toList(),
      };

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());
}

