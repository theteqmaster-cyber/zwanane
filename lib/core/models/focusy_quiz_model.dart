import 'dart:convert';

/// Question format inside Focusy's 5-Question Assimilation Quiz ladder.
enum FocusyQuizQuestionType {
  mcq, // Q1–Q4: Multiple-choice recall, exam trap, or applied scenario
  synthesis, // Q5: Short active recall / Feynman check
}

class FocusyQuizQuestion {
  final String id;
  final int index; // 0..4
  final FocusyQuizQuestionType type;
  final String tierLabel; // 'Recall', 'Applied Trap', 'Feynman Check'
  final String question;
  final List<String> options; // 4 options for MCQ, empty for synthesis
  final int correctIndex; // 0..3 for MCQ, -1 for synthesis
  final String modelAnswer; // Concise ideal answer (always present)
  final String explanation; // Why right / why wrong traps
  final List<String> keyPoints; // Local key-concept tokens for 0-token Q5 grading
  final String sourceLabel; // e.g., 'My Notes: Lecture 4' or 'Web + Syllabus'
  final String? sourceEntityId; // Optional Notak note ID for 1-tap jump

  const FocusyQuizQuestion({
    required this.id,
    required this.index,
    required this.type,
    required this.tierLabel,
    required this.question,
    required this.options,
    required this.correctIndex,
    required this.modelAnswer,
    required this.explanation,
    this.keyPoints = const [],
    this.sourceLabel = 'Study Vault',
    this.sourceEntityId,
  });

  bool get isMcq => type == FocusyQuizQuestionType.mcq && options.length >= 2;

  Map<String, dynamic> toJson() => {
        'id': id,
        'index': index,
        'type': type == FocusyQuizQuestionType.synthesis ? 'synthesis' : 'mcq',
        'tier_label': tierLabel,
        'question': question,
        'options': options,
        'correct_index': correctIndex,
        'model_answer': modelAnswer,
        'explanation': explanation,
        'key_points': keyPoints,
        'source_label': sourceLabel,
        if (sourceEntityId != null) 'source_entity_id': sourceEntityId,
      };

  factory FocusyQuizQuestion.fromJson(Map<String, dynamic> j, int fallbackIdx) {
    final rawType = (j['type'] as String? ?? 'mcq').toLowerCase().trim();
    final rawOpts = (j['options'] as List<dynamic>? ?? const [])
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final isSynth = rawType == 'synthesis' || rawType == 'short' || rawOpts.length < 2;
    int cIdx = (j['correct_index'] as num?)?.toInt() ?? 0;
    if (!isSynth) {
      cIdx = cIdx.clamp(0, rawOpts.length - 1);
    } else {
      cIdx = -1;
    }

    final rawModelAns = (j['model_answer'] as String? ?? '').trim();
    final resolvedModelAns = rawModelAns.isNotEmpty
        ? rawModelAns
        : (!isSynth && rawOpts.isNotEmpty ? rawOpts[cIdx] : '');

    final rawKeys = (j['key_points'] as List<dynamic>? ?? const [])
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();

    return FocusyQuizQuestion(
      id: (j['id'] as String?)?.trim().isNotEmpty == true
          ? (j['id'] as String).trim()
          : 'q_${fallbackIdx + 1}',
      index: (j['index'] as num?)?.toInt() ?? fallbackIdx,
      type: isSynth ? FocusyQuizQuestionType.synthesis : FocusyQuizQuestionType.mcq,
      tierLabel: (j['tier_label'] as String?)?.trim().isNotEmpty == true
          ? (j['tier_label'] as String).trim()
          : (isSynth
              ? 'Feynman Check'
              : (fallbackIdx < 2 ? 'Core Recall' : 'Exam Trap')),
      question: (j['question'] as String? ?? j['q'] as String? ?? '').trim(),
      options: isSynth ? const [] : rawOpts.take(4).toList(),
      correctIndex: cIdx,
      modelAnswer: resolvedModelAns,
      explanation: (j['explanation'] as String? ??
              j['why'] as String? ??
              resolvedModelAns)
          .trim(),
      keyPoints: rawKeys,
      sourceLabel: (j['source_label'] as String?)?.trim().isNotEmpty == true
          ? (j['source_label'] as String).trim()
          : 'Study Context',
      sourceEntityId: j['source_entity_id'] as String?,
    );
  }
}

/// Complete 1–5 question assimilation quiz set persisted locally & P2P-synced.
class FocusyQuizSet {
  static const int hardMaxQuestions = 5;

  final String id;
  final String courseCode;
  final String topic;

  /// `'my_notes'`, `'open_pane'`, `'web_syllabus'`, or `'offline_vault'`
  final String sourceOrigin;
  final List<FocusyQuizQuestion> questions;
  final int bestScore;
  final int lastScore;
  final int attemptCount;
  final List<String> missedQuestionIds;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  const FocusyQuizSet({
    required this.id,
    required this.courseCode,
    required this.topic,
    required this.sourceOrigin,
    required this.questions,
    this.bestScore = 0,
    this.lastScore = 0,
    this.attemptCount = 0,
    this.missedQuestionIds = const [],
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  String get originBadgeLabel {
    switch (sourceOrigin) {
      case 'open_pane':
        return 'From Open Pane';
      case 'my_notes':
        return 'From Your Notes';
      case 'offline_vault':
        return 'Offline Vault';
      default:
        return 'Web + Syllabus';
    }
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'course_code': courseCode,
        'topic': topic,
        'source_origin': sourceOrigin,
        'questions_json': jsonEncode(questions.map((q) => q.toJson()).toList()),
        'best_score': bestScore,
        'last_score': lastScore,
        'attempt_count': attemptCount,
        'missed_ids_json': jsonEncode(missedQuestionIds),
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
        'is_deleted': isDeleted ? 1 : 0,
      };

  factory FocusyQuizSet.fromMap(Map<String, dynamic> map) {
    List<FocusyQuizQuestion> parsedQs = [];
    try {
      final raw = jsonDecode(map['questions_json'] as String? ?? '[]');
      if (raw is List) {
        int i = 0;
        for (final item in raw.whereType<Map<String, dynamic>>()) {
          final q = FocusyQuizQuestion.fromJson(item, i);
          if (q.question.isNotEmpty) {
            parsedQs.add(q);
            i++;
          }
          if (parsedQs.length >= hardMaxQuestions) break;
        }
      }
    } catch (_) {}

    List<String> missed = [];
    try {
      final rawM = jsonDecode(map['missed_ids_json'] as String? ?? '[]');
      if (rawM is List) {
        missed = rawM.map((e) => e.toString()).toList();
      }
    } catch (_) {}

    return FocusyQuizSet(
      id: map['id'] as String,
      courseCode: (map['course_code'] as String?) ?? 'GENERAL',
      topic: (map['topic'] as String?) ?? 'Study Quiz',
      sourceOrigin: (map['source_origin'] as String?) ?? 'my_notes',
      questions: parsedQs,
      bestScore: (map['best_score'] as num?)?.toInt() ?? 0,
      lastScore: (map['last_score'] as num?)?.toInt() ?? 0,
      attemptCount: (map['attempt_count'] as num?)?.toInt() ?? 0,
      missedQuestionIds: missed,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (map['created_at'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        (map['updated_at'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
      ),
      isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
    );
  }

  FocusyQuizSet copyWith({
    int? bestScore,
    int? lastScore,
    int? attemptCount,
    List<String>? missedQuestionIds,
    DateTime? updatedAt,
    bool? isDeleted,
  }) {
    return FocusyQuizSet(
      id: id,
      courseCode: courseCode,
      topic: topic,
      sourceOrigin: sourceOrigin,
      questions: questions,
      bestScore: bestScore ?? this.bestScore,
      lastScore: lastScore ?? this.lastScore,
      attemptCount: attemptCount ?? this.attemptCount,
      missedQuestionIds: missedQuestionIds ?? this.missedQuestionIds,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }

  /// Evaluates a short typed Feynman answer locally (0 tokens, instant) using key-point matching.
  static ({bool passed, int hits, int totalKeys}) gradeSynthesisLocally(
    FocusyQuizQuestion q,
    String userText,
  ) {
    final cleaned = userText.trim().toLowerCase();
    if (cleaned.length < 6) {
      return (passed: false, hits: 0, totalKeys: q.keyPoints.length);
    }
    final keys = q.keyPoints.isNotEmpty
        ? q.keyPoints
        : q.modelAnswer
            .toLowerCase()
            .split(RegExp(r'[^a-z0-9]+'))
            .where((w) => w.length >= 5)
            .toSet()
            .take(4)
            .toList();
    if (keys.isEmpty) {
      return (passed: cleaned.length >= 18, hits: 1, totalKeys: 1);
    }
    int hits = 0;
    for (final k in keys) {
      final needle = k.toLowerCase().trim();
      if (needle.isEmpty) continue;
      if (cleaned.contains(needle)) {
        hits++;
      } else {
        // Also match if individual core words of a multi-word key point appear
        final parts = needle
            .split(RegExp(r'[^a-z0-9]+'))
            .where((w) => w.length >= 4)
            .toList();
        if (parts.isNotEmpty && parts.every((w) => cleaned.contains(w))) {
          hits++;
        }
      }
    }
    final threshold = keys.length <= 2 ? 1 : (keys.length * 0.45).ceil();
    return (passed: hits >= threshold, hits: hits, totalKeys: keys.length);
  }
}
