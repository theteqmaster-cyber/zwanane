import 'dart:convert';
import 'package:flutter/material.dart';

import '../../../core/ai/groq_service.dart';
import '../../../core/models/course_vault_model.dart';
import '../../../core/p2p/device_identity.dart';
import '../../../core/storage/vault_service.dart';
import '../../../core/theme/theme.dart';

/// Offline clean-notes viewer for a compiled `CourseVault` JSON file.
class CourseCleanNotesSheet extends StatefulWidget {
  final CourseVault vault;
  final VoidCallback onVaultUpdated;

  const CourseCleanNotesSheet({
    super.key,
    required this.vault,
    required this.onVaultUpdated,
  });

  @override
  State<CourseCleanNotesSheet> createState() => _CourseCleanNotesSheetState();
}

class _CourseCleanNotesSheetState extends State<CourseCleanNotesSheet> {
  late CourseVault _vault;

  @override
  void initState() {
    super.initState();
    _vault = widget.vault;
  }

  Future<void> _cycleMastery(CourseTopic topic) async {
    const order = ['needs_review', 'in_progress', 'mastered'];
    final next = order[(order.indexOf(topic.masteryStatus) + 1) % order.length];
    final updated = await VaultService.instance.updateTopicMastery(
      courseCode: _vault.courseCode,
      topicId: topic.topicId,
      masteryStatus: next,
      deviceId: DeviceIdentity.instance.deviceId,
    );
    if (updated != null && mounted) {
      setState(() => _vault = updated);
      widget.onVaultUpdated();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.80,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        children: [
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 6),
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.border,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            child: Row(
              children: [
                const Icon(Icons.menu_book_rounded, color: AppColors.cyan, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_vault.courseCode} • ${_vault.courseTitle}',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        '${_vault.masteredCount}/${_vault.topics.length} topics mastered • Tap status badge to update',
                        style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close, color: AppColors.textMuted),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: AppColors.border),
          Expanded(
            child: _vault.topics.isEmpty
                ? Center(
                    child: Text(
                      'No compiled topics in this vault yet.',
                      style: TextStyle(color: AppColors.textMuted),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: _vault.topics.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, idx) => _buildTopicCard(_vault.topics[idx]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopicCard(CourseTopic topic) {
    final Color statusColor = topic.masteryStatus == 'mastered'
        ? AppColors.mint
        : topic.masteryStatus == 'in_progress'
            ? AppColors.amber
            : AppColors.rose;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  topic.title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              InkWell(
                onTap: () => _cycleMastery(topic),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: statusColor.withValues(alpha: 0.45)),
                  ),
                  child: Text(
                    topic.masteryStatus.replaceAll('_', ' ').toUpperCase(),
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: statusColor,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (topic.cleanedNotes.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              topic.cleanedNotes,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: AppColors.textSecondary,
              ),
            ),
          ],
          if (topic.formulas.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: topic.formulas.map((f) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.okumPurple.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppColors.okumPurpleLight.withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    f,
                    style: const TextStyle(
                      fontSize: 11,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w600,
                      color: AppColors.okumPurpleLight,
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
          if (topic.commonTraps.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.amber.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.amber.withValues(alpha: 0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'EXAM TRAPS',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.bold,
                      color: AppColors.amber,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final trap in topic.commonTraps)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        '• $trap',
                        style: TextStyle(fontSize: 11.5, color: AppColors.textPrimary),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _QuizQuestionState {
  final String topicId;
  final String topicTitle;
  final String question;
  final String answer;
  bool revealed = false;

  _QuizQuestionState({
    required this.topicId,
    required this.topicTitle,
    required this.question,
    required this.answer,
  });
}

/// Interactive 3-question Quick Quiz drill powered by `quiz_bank` + Groq JSON generation.
class CourseQuickQuizDialog extends StatefulWidget {
  final CourseVault vault;
  final VoidCallback onVaultUpdated;

  const CourseQuickQuizDialog({
    super.key,
    required this.vault,
    required this.onVaultUpdated,
  });

  @override
  State<CourseQuickQuizDialog> createState() => _CourseQuickQuizDialogState();
}

class _CourseQuickQuizDialogState extends State<CourseQuickQuizDialog> {
  final List<_QuizQuestionState> _questions = [];
  int _idx = 0;
  bool _isGenerating = false;
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    _seedFromVaultQuizBank();
  }

  void _seedFromVaultQuizBank() {
    _questions.clear();
    // Prioritize needs_review topics first
    final sorted = List<CourseTopic>.from(widget.vault.topics)
      ..sort((a, b) {
        if (a.masteryStatus == b.masteryStatus) return 0;
        if (a.masteryStatus == 'needs_review') return -1;
        if (b.masteryStatus == 'needs_review') return 1;
        return 0;
      });

    for (final t in sorted) {
      for (final q in t.quizBank) {
        if (q.q.isEmpty) continue;
        _questions.add(_QuizQuestionState(
          topicId: t.topicId,
          topicTitle: t.title,
          question: q.q,
          answer: q.a,
        ));
        if (_questions.length >= 3) break;
      }
      if (_questions.length >= 3) break;
    }

    if (_questions.isEmpty && widget.vault.topics.isNotEmpty) {
      _generateFreshQuestionsWithGroq();
    }
  }

  Future<void> _generateFreshQuestionsWithGroq() async {
    if (_isGenerating) return;
    setState(() {
      _isGenerating = true;
      _statusMsg = null;
    });

    final compactTopics = widget.vault.topics.take(5).map((t) => {
          'topic_id': t.topicId,
          'title': t.title,
          'notes': t.cleanedNotes,
          'formulas': t.formulas,
          'traps': t.commonTraps,
        }).toList();

    final reply = await GroqService.instance.runOneShotPrompt(
      systemPrompt:
          'You are Focusy Quiz Engine. Generate 3 crisp, exam-style short-answer questions strictly from the provided JSON topics. Return strict JSON: {"questions": [{"topic_id": "...", "topic_title": "...", "q": "...", "a": "..."}]}.',
      userPrompt: jsonEncode({
        'course_code': widget.vault.courseCode,
        'topics': compactTopics,
      }),
      jsonMode: true,
      maxTokens: 700,
    );

    if (!mounted) return;
    if (reply != null && reply.isNotEmpty) {
      try {
        final decoded = jsonDecode(reply) as Map<String, dynamic>;
        final rawList = decoded['questions'] as List<dynamic>? ?? const [];
        final parsed = <_QuizQuestionState>[];
        for (final item in rawList.whereType<Map<String, dynamic>>()) {
          final q = item['q'] as String? ?? '';
          final a = item['a'] as String? ?? '';
          if (q.isEmpty) continue;
          parsed.add(_QuizQuestionState(
            topicId: item['topic_id'] as String? ??
                (widget.vault.topics.isNotEmpty ? widget.vault.topics.first.topicId : ''),
            topicTitle: item['topic_title'] as String? ?? widget.vault.courseCode,
            question: q,
            answer: a,
          ));
        }
        if (parsed.isNotEmpty) {
          setState(() {
            _questions
              ..clear()
              ..addAll(parsed.take(3));
            _idx = 0;
            _isGenerating = false;
          });
          return;
        }
      } catch (_) {}
    }

    setState(() {
      _isGenerating = false;
      _statusMsg = 'Could not generate new questions offline — showing existing vault items.';
    });
  }

  Future<void> _markAndAdvance(String masteryStatus) async {
    final current = _questions[_idx];
    if (current.topicId.isNotEmpty) {
      await VaultService.instance.updateTopicMastery(
        courseCode: widget.vault.courseCode,
        topicId: current.topicId,
        masteryStatus: masteryStatus,
        deviceId: DeviceIdentity.instance.deviceId,
      );
      widget.onVaultUpdated();
    }

    if (!mounted) return;
    if (_idx < _questions.length - 1) {
      setState(() => _idx++);
    } else {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Updated ${widget.vault.courseCode} mastery & synced across peers.'),
          backgroundColor: AppColors.mint,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: AppColors.border),
      ),
      title: Row(
        children: [
          const Icon(Icons.bolt_rounded, color: AppColors.amber, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Quick Quiz • ${widget.vault.courseCode}',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
          IconButton(
            tooltip: 'Generate 3 fresh questions with Groq',
            icon: const Icon(Icons.auto_awesome, size: 18, color: AppColors.okumPurpleLight),
            onPressed: _isGenerating ? null : _generateFreshQuestionsWithGroq,
          ),
        ],
      ),
      content: SizedBox(
        width: 460,
        child: _isGenerating
            ? Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: AppColors.okumPurple),
                    SizedBox(height: 12),
                    Text(
                      'Generating 3 targeted exam questions...',
                      style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              )
            : _questions.isEmpty
                ? Text(
                    'No quiz items compiled in this vault yet. Ask Antigravity to compile topics, or tap the sparkle icon online.',
                    style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_statusMsg != null) ...[
                        Text(
                          _statusMsg!,
                          style: const TextStyle(fontSize: 11, color: AppColors.amber),
                        ),
                        const SizedBox(height: 8),
                      ],
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.cyan.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              _questions[_idx].topicTitle,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: AppColors.cyan,
                              ),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            'Question ${_idx + 1} of ${_questions.length}',
                            style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _questions[_idx].question,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          height: 1.4,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (_questions[_idx].revealed)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.mint.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.mint.withValues(alpha: 0.35)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'SOLUTION',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.mint,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _questions[_idx].answer,
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.4,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () => setState(() => _questions[_idx].revealed = true),
                            icon: const Icon(Icons.visibility_outlined, size: 15),
                            label: const Text('Reveal Answer'),
                          ),
                        ),
                    ],
                  ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Close', style: TextStyle(color: AppColors.textMuted)),
        ),
        if (!_isGenerating && _questions.isNotEmpty && _questions[_idx].revealed) ...[
          OutlinedButton(
            onPressed: () => _markAndAdvance('needs_review'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.amber,
              side: BorderSide(color: AppColors.amber.withValues(alpha: 0.5)),
            ),
            child: const Text('Needs Review'),
          ),
          ElevatedButton(
            onPressed: () => _markAndAdvance('mastered'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.mint,
              foregroundColor: Colors.white,
            ),
            child: const Text('Got It ✓'),
          ),
        ],
      ],
    );
  }
}

