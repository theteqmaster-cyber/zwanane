import 'dart:convert';
import 'dart:math' as math;
import 'package:uuid/uuid.dart';

import '../database/database_helper.dart';
import '../models/course_vault_model.dart';
import '../models/focusy_quiz_model.dart';
import '../models/focusy_session.dart';
import '../storage/vault_service.dart';

class FocusyLocalSource {
  final String type; // 'note', 'vault', 'lecture', 'doc', 'open_pane', 'past_answer'
  final String entityId;
  final String title;
  final String courseCode;
  final String snippet;
  final double score;

  const FocusyLocalSource({
    required this.type,
    required this.entityId,
    required this.title,
    required this.courseCode,
    required this.snippet,
    required this.score,
  });

  /// Encoded wire tag stored cleanly inside FocusyMessage.sources without colliding with Web URLs.
  String toSourceTag() => 'local:$type:$entityId|$title';

  static FocusyLocalSource? tryParseTag(String raw) {
    if (!raw.startsWith('local:')) return null;
    final rest = raw.substring(6);
    final pipe = rest.indexOf('|');
    if (pipe <= 0) return null;
    final left = rest.substring(0, pipe);
    final title = rest.substring(pipe + 1);
    final colon = left.indexOf(':');
    if (colon <= 0) return null;
    return FocusyLocalSource(
      type: left.substring(0, colon),
      entityId: left.substring(colon + 1),
      title: title,
      courseCode: '',
      snippet: '',
      score: 1.0,
    );
  }
}

class FocusyRetrievalBundle {
  final String systemPrompt;
  final List<FocusyLocalSource> localSources;
  final int estimatedInputTokens;
  final String summaryLabel;
  final String? courseNameForWebScope;
  final bool hasStrongLocalCoverage;

  const FocusyRetrievalBundle({
    required this.systemPrompt,
    required this.localSources,
    required this.estimatedInputTokens,
    required this.summaryLabel,
    this.courseNameForWebScope,
    this.hasStrongLocalCoverage = false,
  });
}

/// Lean, pure-Dart surgical local retriever, offline Q&A fallback, and
/// 5-Question Max Assimilation Quiz generator for Focusy AI.
class FocusyLocalEngine {
  FocusyLocalEngine._();

  static const Set<String> _stopWords = {
    'the', 'and', 'for', 'with', 'that', 'this', 'what', 'when', 'where', 'which',
    'about', 'from', 'into', 'your', 'have', 'does', 'will', 'would', 'could',
    'should', 'there', 'their', 'they', 'them', 'then', 'than', 'also', 'just',
    'like', 'explain', 'give', 'tell', 'make', 'help', 'please', 'quiz', 'test',
    'questions', 'question', 'study', 'notes', 'note', 'some', 'more', 'very',
  };

  /// Detects if a user message is asking Focusy to generate an interactive quiz.
  static bool isQuizIntent(String prompt) {
    final p = prompt.trim().toLowerCase();
    if (p.isEmpty) return false;
    return RegExp(
      r'\b(quiz\s*me|give\s+me\s+a?\s*\d*\s*quiz|make\s+a?\s*quiz|test\s*me|practice\s+questions|5\s*question|mcq|drill\s*me|start\s+a?\s*quiz)\b',
    ).hasMatch(p);
  }

  static List<String> _tokenize(String text) {
    return text
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((w) => w.length >= 3 && !_stopWords.contains(w))
        .toList();
  }

  static double _scoreText(
    List<String> queryTerms,
    String title,
    String body, {
    bool courseMatched = false,
  }) {
    if (queryTerms.isEmpty) return courseMatched ? 1.0 : 0.0;
    final lowerTitle = title.toLowerCase();
    final lowerBody = body.toLowerCase();
    double score = courseMatched ? 2.5 : 0.0;
    int matchedTerms = 0;

    for (final term in queryTerms) {
      bool hit = false;
      if (lowerTitle.contains(term)) {
        score += 3.5;
        hit = true;
      }
      if (lowerBody.contains(term)) {
        // Count capped occurrences (BM25-like saturation)
        final count = RegExp(RegExp.escape(term)).allMatches(lowerBody).length;
        score += 1.4 + math.min(count, 4) * 0.45;
        hit = true;
      }
      if (hit) matchedTerms++;
    }
    if (matchedTerms == 0 && !courseMatched) return 0.0;
    // Bonus when multiple distinct query concepts appear together
    if (matchedTerms >= 2) score += matchedTerms * 1.2;
    return score;
  }

  static String _extractBestExcerpt(
    String rawBody,
    List<String> queryTerms, {
    int maxChars = 750,
  }) {
    final clean = rawBody.trim();
    if (clean.length <= maxChars) return clean;
    if (queryTerms.isEmpty) return '${clean.substring(0, maxChars)}...';

    final paragraphs = clean
        .split(RegExp(r'\n{2,}'))
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (paragraphs.length <= 1) {
      final lower = clean.toLowerCase();
      int firstPos = -1;
      for (final t in queryTerms) {
        final idx = lower.indexOf(t);
        if (idx >= 0 && (firstPos == -1 || idx < firstPos)) firstPos = idx;
      }
      if (firstPos < 0) return '${clean.substring(0, maxChars)}...';
      final start = math.max(0, firstPos - 120);
      final end = math.min(clean.length, start + maxChars);
      return '${start > 0 ? "..." : ""}${clean.substring(start, end)}${end < clean.length ? "..." : ""}';
    }

    final scored = paragraphs.map((p) {
      final s = _scoreText(queryTerms, '', p);
      return (p: p, s: s);
    }).toList()
      ..sort((a, b) => b.s.compareTo(a.s));

    final buf = StringBuffer();
    for (final item in scored) {
      if (buf.length + item.p.length > maxChars && buf.isNotEmpty) break;
      if (buf.isNotEmpty) buf.writeln('\n');
      buf.write(item.p);
    }
    final res = buf.toString();
    return res.length > maxChars ? '${res.substring(0, maxChars)}...' : res;
  }

  /// Builds a surgical, token-lean prompt context (< 650 tokens of local context; 0 tokens on greetings).
  static Future<FocusyRetrievalBundle> buildSurgicalContext({
    required String userPrompt,
    String? selectedCourseCode,
    bool socraticMode = false,
    bool forceWebFusion = false,
    String? rollingSummary,
    String? siblingArtifactTitle,
    String? siblingArtifactContent,
    String? siblingArtifactType,
  }) async {
    // 0-token fast path for casual greetings
    if (FocusySession.isLowSignalGreeting(userPrompt) &&
        (siblingArtifactContent == null || siblingArtifactContent.trim().isEmpty)) {
      const tinySys =
          'You are Focusy AI inside Zwanane — calm, sharp, friendly, and concise. '
          'Greet briefly and ask what topic, note, or 5-question quiz the user wants to tackle.';
      return FocusyRetrievalBundle(
        systemPrompt: tinySys,
        localSources: const [],
        estimatedInputTokens: (tinySys.length / 4).ceil(),
        summaryLabel: 'Quick Chat (0 local tok)',
        hasStrongLocalCoverage: true,
      );
    }

    final queryTerms = _tokenize(userPrompt);
    final courses = await DatabaseHelper.instance.getAllCourses();
    final notes = await DatabaseHelper.instance.getAllNotes();
    final lectures = await DatabaseHelper.instance.getAllLectureLogs();
    final docs = await DatabaseHelper.instance.getAllDocuments();
    final vaults = await VaultService.instance.loadAllVaults();

    String? resolvedCourseCode = selectedCourseCode?.trim();
    String? resolvedCourseName;

    // Auto-detect course code from prompt if not explicitly selected
    if ((resolvedCourseCode == null || resolvedCourseCode.isEmpty) &&
        userPrompt.trim().isNotEmpty) {
      final normPrompt = VaultService.normalizeCode(userPrompt);
      for (final c in courses) {
        final nc = VaultService.normalizeCode(c.code);
        if (nc.length >= 4 && normPrompt.contains(nc)) {
          resolvedCourseCode = c.code;
          resolvedCourseName = c.name;
          break;
        }
        if (c.name.length >= 6 &&
            userPrompt.toLowerCase().contains(c.name.toLowerCase())) {
          resolvedCourseCode = c.code;
          resolvedCourseName = c.name;
          break;
        }
      }
    } else if (resolvedCourseCode != null && resolvedCourseCode.isNotEmpty) {
      final normTarget = VaultService.normalizeCode(resolvedCourseCode);
      final match = courses
          .where((c) => VaultService.normalizeCode(c.code) == normTarget)
          .firstOrNull;
      resolvedCourseName = match?.name;
    }

    final normCourse = resolvedCourseCode != null && resolvedCourseCode.isNotEmpty
        ? VaultService.normalizeCode(resolvedCourseCode)
        : '';

    final candidates = <FocusyLocalSource>[];

    // 1. Focus Room open sibling pane (highest priority when enabled!)
    if (siblingArtifactTitle != null && siblingArtifactTitle.trim().isNotEmpty) {
      final excerpt = _extractBestExcerpt(
        siblingArtifactContent ?? '',
        queryTerms,
        maxChars: 1100,
      );
      candidates.add(
        FocusyLocalSource(
          type: 'open_pane',
          entityId: siblingArtifactType ?? 'pane',
          title: siblingArtifactTitle.trim(),
          courseCode: resolvedCourseCode ?? '',
          snippet: excerpt.isNotEmpty
              ? excerpt
              : 'Currently open ${siblingArtifactType ?? "material"}: $siblingArtifactTitle',
          score: 99.0,
        ),
      );
    }

    // 2. Live Notak note bodies (ALL notes, surgical excerpt!)
    for (final n in notes) {
      final body = n.content.trim();
      if (body.isEmpty && n.title.trim().isEmpty) continue;
      final cMatch = normCourse.isNotEmpty &&
          VaultService.normalizeCode(n.courseCode) == normCourse;
      final sc = _scoreText(queryTerms, '${n.title} ${n.topic}', body, courseMatched: cMatch);
      if (sc >= 1.8) {
        candidates.add(
          FocusyLocalSource(
            type: 'note',
            entityId: n.id,
            title: n.title,
            courseCode: n.courseCode,
            snippet: _extractBestExcerpt(body, queryTerms, maxChars: 700),
            score: sc,
          ),
        );
      }
    }

    // 3. Compiled CourseVault JSON topics
    for (final v in vaults) {
      final cMatch = normCourse.isNotEmpty &&
          VaultService.normalizeCode(v.courseCode) == normCourse;
      for (final t in v.topics) {
        final full = '${t.cleanedNotes} ${t.formulas.join(' ')} ${t.commonTraps.join(' ')}';
        final sc = _scoreText(queryTerms, t.title, full, courseMatched: cMatch);
        if (sc >= 2.2) {
          candidates.add(
            FocusyLocalSource(
              type: 'vault',
              entityId: '${v.courseCode}:${t.topicId}',
              title: '${v.courseCode} · ${t.title}',
              courseCode: v.courseCode,
              snippet: _extractBestExcerpt(full, queryTerms, maxChars: 650),
              score: sc + 0.5,
            ),
          );
        }
      }
    }

    // 4. LTrack lecture logs
    for (final l in lectures) {
      final cMatch = normCourse.isNotEmpty &&
          VaultService.normalizeCode(l.courseCode) == normCourse;
      final sc = _scoreText(queryTerms, l.topic, l.description, courseMatched: cMatch);
      if (sc >= 2.0) {
        candidates.add(
          FocusyLocalSource(
            type: 'lecture',
            entityId: l.id,
            title: 'Lecture: ${l.topic}',
            courseCode: l.courseCode,
            snippet: _extractBestExcerpt(l.description, queryTerms, maxChars: 500),
            score: sc,
          ),
        );
      }
    }

    // 5. Ulwazi doc titles/metadata (lightweight catalog pointers)
    for (final d in docs) {
      final cMatch = normCourse.isNotEmpty &&
          VaultService.normalizeCode(d.courseCode) == normCourse;
      final sc = _scoreText(queryTerms, d.title, '${d.category} ${d.topic}', courseMatched: cMatch);
      if (sc >= 3.0) {
        candidates.add(
          FocusyLocalSource(
            type: 'doc',
            entityId: d.id,
            title: d.title,
            courseCode: d.courseCode,
            snippet: 'Ulwazi ${d.category} document in ${d.courseCode}: "${d.title}"',
            score: sc * 0.7,
          ),
        );
      }
    }

    candidates.sort((a, b) => b.score.compareTo(a.score));

    // Strictly cap injected local snippets to ~2,400 chars (~600 tokens)
    const int maxLocalChars = 2400;
    int usedChars = 0;
    final picked = <FocusyLocalSource>[];
    for (final c in candidates) {
      if (picked.length >= 4) break;
      final len = c.title.length + c.snippet.length + 40;
      if (picked.isNotEmpty && usedChars + len > maxLocalChars) continue;
      picked.add(c);
      usedChars += len;
    }

    final topRealScore = picked
        .where((p) => p.type != 'doc')
        .fold<double>(0.0, (m, e) => math.max(m, e.score));
    final hasStrongLocal = topRealScore >= 5.5;

    final buf = StringBuffer();
    buf.writeln(
      'You are Focusy AI inside Zwanane — a crisp, Gemini/Claude-quality study & thinking partner.',
    );
    if (socraticMode) {
      buf.writeln(
        'MODE: Socratic Tutor. Guide the user step by step with ONE focused check/mini-problem at a time; wait for their step before moving on.',
      );
    } else {
      buf.writeln(
        'STYLE: Clear, well-structured Markdown (headings, bullets, clean tables or code blocks where helpful). '
        'Be concise for simple questions, and thorough/step-by-step for derivations, algorithms, or exam problems. '
        'Avoid raw LaTeX noise — write clean readable formulas (e.g., O(n log n), Σ, √, ≤, →).',
      );
    }

    if (resolvedCourseCode != null && resolvedCourseCode.isNotEmpty) {
      buf.writeln(
        'ACTIVE MODULE: $resolvedCourseCode'
        '${resolvedCourseName != null && resolvedCourseName.isNotEmpty ? " ($resolvedCourseName)" : ""}',
      );
    }

    if (rollingSummary != null && rollingSummary.trim().isNotEmpty) {
      buf.writeln('\n[EARLIER SESSION RECAP]\n${rollingSummary.trim()}');
    }

    if (picked.isNotEmpty) {
      buf.writeln('\n[LOCAL ZWANANE NOTES & CONTEXT]');
      for (final s in picked) {
        buf.writeln('• [${s.type.toUpperCase()}] ${s.title}${s.courseCode.isNotEmpty ? " (${s.courseCode})" : ""}:');
        buf.writeln('  ${s.snippet}');
      }
    }

    if (forceWebFusion) {
      buf.writeln(
        '\nFUSION RULE: When web snippets are attached below, synthesize cleanly into:\n'
        '1) **Core Concept** (clear explanation drawing on web + CS/academic fundamentals)\n'
        '2) **Connected to Your Zwanane Notes** (tie explicitly back to the local notes/module above, or note clearly if no local note covers it yet).',
      );
    }

    final sysPrompt = buf.toString();
    final label = picked.isEmpty
        ? (resolvedCourseCode != null && resolvedCourseCode.isNotEmpty
            ? '$resolvedCourseCode (General)'
            : 'Lean Chat')
        : '${picked.length} local hit${picked.length == 1 ? "" : "s"}'
          '${resolvedCourseCode != null && resolvedCourseCode.isNotEmpty ? " · $resolvedCourseCode" : ""}';

    return FocusyRetrievalBundle(
      systemPrompt: sysPrompt,
      localSources: picked,
      estimatedInputTokens: (sysPrompt.length / 4).ceil(),
      summaryLabel: label,
      courseNameForWebScope: resolvedCourseName ?? resolvedCourseCode,
      hasStrongLocalCoverage: hasStrongLocal,
    );
  }

  /// Zero-internet, zero-token Offline Local Brain: searches Notak notes, CourseVaults,
  /// Ulwazi docs, LTrack lectures, AND cached past Focusy assistant answers!
  static Future<({String markdown, List<FocusyLocalSource> sources})> answerOffline({
    required String prompt,
    String? selectedCourseCode,
  }) async {
    final bundle = await buildSurgicalContext(
      userPrompt: prompt,
      selectedCourseCode: selectedCourseCode,
    );

    final queryTerms = _tokenize(prompt);
    final pastMsgs = await DatabaseHelper.instance.getFocusyMessages(limit: 120);
    final pastHits = <({String content, double score, DateTime ts})>[];
    for (final m in pastMsgs) {
      if (!m.isAssistant || m.content.trim().length < 40) continue;
      if (m.content.startsWith('Unable to complete')) continue;
      final sc = _scoreText(queryTerms, '', m.content);
      if (sc >= 3.2) {
        pastHits.add((content: m.content, score: sc, ts: m.timestamp));
      }
    }
    pastHits.sort((a, b) => b.score.compareTo(a.score));

    final buf = StringBuffer();
    buf.writeln('### Offline Local Brain *(0 tokens · No Internet Required)*\n');

    if (bundle.localSources.isEmpty && pastHits.isEmpty) {
      buf.writeln(
        'I searched all your Notak notes, Ulwazi library titles, lecture logs, course vaults, and past Focusy replies for **"$prompt"**, but found no direct match locally yet.\n',
      );
      buf.writeln('**What you can do right now offline:**');
      buf.writeln('- Try broader keywords from your course code or note title.');
      buf.writeln('- Tap **Quiz (5Q)** to drill cached offline questions.');
      buf.writeln('- Switch to **Auto** or **Web+Local** once back on Wi-Fi to fetch & cache this topic forever.');
      return (markdown: buf.toString(), sources: const <FocusyLocalSource>[]);
    }

    if (bundle.localSources.isNotEmpty) {
      buf.writeln('**Top Matches From Your Local Zwanane Workspace:**\n');
      for (final s in bundle.localSources.take(3)) {
        buf.writeln('#### ${s.title}${s.courseCode.isNotEmpty ? " (`${s.courseCode}`)" : ""}');
        buf.writeln('${s.snippet}\n');
      }
    }

    if (pastHits.isNotEmpty) {
      buf.writeln('---\n**Saved From a Previous Focusy Explanation:**\n');
      final best = pastHits.first.content.trim();
      buf.writeln(best.length > 900 ? '${best.substring(0, 900)}...' : best);
    }

    return (markdown: buf.toString(), sources: bundle.localSources);
  }

  /// Builds the strict 1-shot JSON prompt for Focusy's 5-Question Max Assimilation Quiz.
  static String buildQuizSystemPrompt() {
    return '''You are Focusy Assimilation Quiz Engine.
Generate AT MOST 5 high-assimilation exam questions (strictly 5 questions: Q1-Q2 Core Recall MCQ, Q3-Q4 Exam Trap/Applied MCQ, Q5 Short Active Synthesis "Feynman Check").
CRITICAL ANTI-TRAP RULES:
1. For every MCQ (Q1-Q4), provide 4 plausible, equal-length options. NEVER make the right answer obviously longer or distractors silly.
2. Derive the exact correct answer FIRST before setting "correct_index" (0..3) so "correct_index" ALWAYS matches "explanation" 100%.
3. Include concise "explanation" stating why the right answer works AND why wrong choices are classic exam traps.
4. For Q5 ("type": "synthesis"), set "options": [], "correct_index": -1, give a crisp 1-2 sentence "model_answer", and 3-4 short lowercase "key_points" for instant local grading.
5. Output ONLY valid JSON matching:
{
  "topic": "Short Quiz Title",
  "questions": [
    {
      "id": "q1",
      "type": "mcq",
      "tier_label": "Core Recall",
      "question": "...",
      "options": ["...", "...", "...", "..."],
      "correct_index": 0,
      "model_answer": "...",
      "explanation": "...",
      "key_points": [],
      "source_label": "My Notes / Syllabus"
    },
    {
      "id": "q5",
      "type": "synthesis",
      "tier_label": "Feynman Check",
      "question": "In 1-2 sentences, explain ...",
      "options": [],
      "correct_index": -1,
      "model_answer": "...",
      "explanation": "...",
      "key_points": ["term1", "term2", "term3"],
      "source_label": "My Notes / Syllabus"
    }
  ]
}''';
  }

  /// Resiliently parses and validates a 1..5 question JSON quiz from Groq (guarding against Trap #2).
  static FocusyQuizSet? parseAndValidateQuizJson({
    required String rawJson,
    required String courseCode,
    required String fallbackTopic,
    required String sourceOrigin,
    String? sourceEntityId,
  }) {
    try {
      String cleaned = rawJson.trim();
      // Strip markdown code fences if model wrapped JSON
      if (cleaned.startsWith('```')) {
        cleaned = cleaned
            .replaceFirst(RegExp(r'^```[a-zA-Z]*\n?'), '')
            .replaceFirst(RegExp(r'\n?```$'), '')
            .trim();
      }
      final startBrace = cleaned.indexOf('{');
      final endBrace = cleaned.lastIndexOf('}');
      if (startBrace >= 0 && endBrace > startBrace) {
        cleaned = cleaned.substring(startBrace, endBrace + 1);
      }

      final decoded = jsonDecode(cleaned);
      if (decoded is! Map<String, dynamic>) return null;
      final rawList = decoded['questions'] as List<dynamic>? ?? const [];
      final validated = <FocusyQuizQuestion>[];

      int idx = 0;
      for (final item in rawList.whereType<Map<String, dynamic>>()) {
        final q = FocusyQuizQuestion.fromJson(item, idx);
        if (q.question.length < 8) continue;
        if (q.type == FocusyQuizQuestionType.mcq && q.options.length < 2) continue;
        validated.add(
          FocusyQuizQuestion(
            id: q.id,
            index: idx,
            type: q.type,
            tierLabel: q.tierLabel,
            question: q.question,
            options: q.options,
            correctIndex: q.correctIndex,
            modelAnswer: q.modelAnswer,
            explanation: q.explanation,
            keyPoints: q.keyPoints,
            sourceLabel: q.sourceLabel,
            sourceEntityId: q.sourceEntityId ?? sourceEntityId,
          ),
        );
        idx++;
        if (validated.length >= FocusyQuizSet.hardMaxQuestions) break;
      }

      if (validated.isEmpty) return null;

      final now = DateTime.now();
      return FocusyQuizSet(
        id: const Uuid().v4(),
        courseCode: courseCode.trim().isNotEmpty ? courseCode.trim() : 'GENERAL',
        topic: (decoded['topic'] as String?)?.trim().isNotEmpty == true
            ? (decoded['topic'] as String).trim()
            : fallbackTopic,
        sourceOrigin: sourceOrigin,
        questions: validated,
        createdAt: now,
        updatedAt: now,
      );
    } catch (_) {
      return null;
    }
  }

  /// Zero-token Offline 5Q Quiz Fallback: checks cached `focusy_quizzes` (prioritizing missed items),
  /// then `zwanane_vault/*.json` `quiz_bank`, then synthesizes clean concept recall checks from Notak notes.
  static Future<FocusyQuizSet?> buildOfflineQuizFallback({
    String? courseCode,
    String? topicHint,
  }) async {
    // 1. Existing cached quiz set for this course (with missed questions prioritized)
    final cached = await DatabaseHelper.instance.getAllFocusyQuizzes(courseCode: courseCode);
    if (cached.isNotEmpty) {
      final withMisses = cached.where((q) => q.missedQuestionIds.isNotEmpty).firstOrNull;
      return withMisses ?? cached.first;
    }

    // 2. Compiled CourseVault quiz_bank
    final vaults = await VaultService.instance.loadAllVaults();
    CourseVault? vault;
    if (courseCode != null && courseCode.trim().isNotEmpty) {
      final norm = VaultService.normalizeCode(courseCode);
      vault = vaults.where((v) => VaultService.normalizeCode(v.courseCode) == norm).firstOrNull;
    }
    vault ??= vaults.firstOrNull;

    final questions = <FocusyQuizQuestion>[];
    if (vault != null) {
      int idx = 0;
      for (final t in vault.topics) {
        for (final qb in t.quizBank) {
          if (qb.q.trim().isEmpty) continue;
          questions.add(
            FocusyQuizQuestion(
              id: 'v_${t.topicId}_$idx',
              index: idx,
              type: FocusyQuizQuestionType.synthesis,
              tierLabel: idx < 2 ? 'Vault Recall' : 'Feynman Check',
              question: qb.q.trim(),
              options: const [],
              correctIndex: -1,
              modelAnswer: qb.a.trim(),
              explanation: qb.a.trim(),
              keyPoints: _tokenize(qb.a).take(4).toList(),
              sourceLabel: '${vault.courseCode} · ${t.title}',
            ),
          );
          idx++;
          if (questions.length >= FocusyQuizSet.hardMaxQuestions) break;
        }
        if (questions.length >= FocusyQuizSet.hardMaxQuestions) break;
      }
    }

    // 3. Fallback to Notak notes headings/bullets if vault had < 3 questions
    if (questions.length < 3) {
      final notes = await DatabaseHelper.instance.getAllNotes();
      final norm = courseCode != null && courseCode.isNotEmpty
          ? VaultService.normalizeCode(courseCode)
          : '';
      final matching = norm.isNotEmpty
          ? notes.where((n) => VaultService.normalizeCode(n.courseCode) == norm).toList()
          : notes;

      for (final n in matching.take(5)) {
        final lines = n.content
            .split('\n')
            .map((l) => l.trim())
            .where((l) => l.length >= 25 && !l.startsWith('http'))
            .toList();
        if (lines.isEmpty) continue;
        final ans = lines.take(2).join(' ');
        questions.add(
          FocusyQuizQuestion(
            id: 'note_${n.id.substring(0, math.min(8, n.id.length))}_${questions.length}',
            index: questions.length,
            type: FocusyQuizQuestionType.synthesis,
            tierLabel: 'Note Recall',
            question: 'From your note "${n.title}", summarize the core concept or key rule in your own words.',
            options: const [],
            correctIndex: -1,
            modelAnswer: ans.length > 260 ? '${ans.substring(0, 260)}...' : ans,
            explanation: ans.length > 260 ? '${ans.substring(0, 260)}...' : ans,
            keyPoints: _tokenize(ans).take(4).toList(),
            sourceLabel: 'My Notes: ${n.title}',
            sourceEntityId: n.id,
          ),
        );
        if (questions.length >= FocusyQuizSet.hardMaxQuestions) break;
      }
    }

    if (questions.isEmpty) return null;
    final now = DateTime.now();
    return FocusyQuizSet(
      id: const Uuid().v4(),
      courseCode: courseCode?.trim().isNotEmpty == true
          ? courseCode!.trim()
          : (vault?.courseCode ?? 'GENERAL'),
      topic: topicHint?.trim().isNotEmpty == true
          ? topicHint!.trim()
          : '${courseCode ?? vault?.courseCode ?? "Study"} Offline Drill',
      sourceOrigin: 'offline_vault',
      questions: questions,
      createdAt: now,
      updatedAt: now,
    );
  }
}
