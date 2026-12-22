import 'package:flutter/material.dart';

import '../../../core/models/focusy_quiz_model.dart';
import '../../../core/theme/theme.dart';

/// Inline, interactive 5-Question Max Assimilation Quiz Card inside Focusy AI.
/// Enforces commit-before-reveal, instant 0-token local grading, trap explanations,
/// Q5 Feynman synthesis check, Retry Missed loop, and Save Weak Points to Notak.
class FocusyQuizCard extends StatefulWidget {
  final FocusyQuizSet quiz;
  final void Function(FocusyQuizSet updatedQuiz, List<FocusyQuizQuestion> missed) onQuizCompleted;
  final void Function(List<FocusyQuizQuestion> missed) onExplainWeakSpots;
  final void Function(FocusyQuizSet quiz, List<FocusyQuizQuestion> missed) onSaveWeakPointsToNotak;
  final void Function(FocusyQuizQuestion q)? onChallengeQuestion;
  final void Function(String noteId)? onOpenNoteSource;

  const FocusyQuizCard({
    super.key,
    required this.quiz,
    required this.onQuizCompleted,
    required this.onExplainWeakSpots,
    required this.onSaveWeakPointsToNotak,
    this.onChallengeQuestion,
    this.onOpenNoteSource,
  });

  @override
  State<FocusyQuizCard> createState() => _FocusyQuizCardState();
}

class _FocusyQuizCardState extends State<FocusyQuizCard> {
  late List<FocusyQuizQuestion> _activeQuestions;
  int _idx = 0;
  int? _pickedOption;
  bool _gaveUp = false;
  bool _revealed = false;
  bool _currentCorrect = false;
  bool _finished = false;

  final TextEditingController _feynmanCtrl = TextEditingController();
  final Map<String, bool> _results = {};
  bool _isRetryPass = false;

  @override
  void initState() {
    super.initState();
    _activeQuestions = List<FocusyQuizQuestion>.from(widget.quiz.questions);
  }

  @override
  void dispose() {
    _feynmanCtrl.dispose();
    super.dispose();
  }

  FocusyQuizQuestion get _q => _activeQuestions[_idx];

  void _commitMcq(int optIndex) {
    if (_revealed) return;
    final ok = optIndex == _q.correctIndex;
    setState(() {
      _pickedOption = optIndex;
      _gaveUp = false;
      _revealed = true;
      _currentCorrect = ok;
      _results[_q.id] = ok;
    });
  }

  void _commitFeynman() {
    if (_revealed) return;
    final text = _feynmanCtrl.text.trim();
    if (text.isEmpty) return;
    final eval = FocusyQuizSet.gradeSynthesisLocally(_q, text);
    setState(() {
      _gaveUp = false;
      _revealed = true;
      _currentCorrect = eval.passed;
      _results[_q.id] = eval.passed;
    });
  }

  void _commitDontKnow() {
    if (_revealed) return;
    setState(() {
      _pickedOption = null;
      _gaveUp = true;
      _revealed = true;
      _currentCorrect = false;
      _results[_q.id] = false;
    });
  }

  void _nextQuestion() {
    if (_idx < _activeQuestions.length - 1) {
      setState(() {
        _idx++;
        _pickedOption = null;
        _gaveUp = false;
        _revealed = false;
        _currentCorrect = false;
        _feynmanCtrl.clear();
      });
    } else {
      final score = _results.values.where((v) => v).length;
      final missedQs = widget.quiz.questions
          .where((q) => _results[q.id] == false)
          .toList();
      final updated = widget.quiz.copyWith(
        lastScore: score,
        bestScore: score > widget.quiz.bestScore ? score : widget.quiz.bestScore,
        attemptCount: widget.quiz.attemptCount + 1,
        missedQuestionIds: missedQs.map((q) => q.id).toList(),
        updatedAt: DateTime.now(),
      );
      setState(() => _finished = true);
      widget.onQuizCompleted(updated, missedQs);
    }
  }

  void _retryMissed(List<FocusyQuizQuestion> missed) {
    if (missed.isEmpty) return;
    setState(() {
      _activeQuestions = List<FocusyQuizQuestion>.from(missed);
      _isRetryPass = true;
      _idx = 0;
      _pickedOption = null;
      _gaveUp = false;
      _revealed = false;
      _currentCorrect = false;
      _finished = false;
      _feynmanCtrl.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_activeQuestions.isEmpty) return const SizedBox.shrink();

    final missedNow = widget.quiz.questions
        .where((q) => _results[q.id] == false)
        .toList();
    final correctTotal = widget.quiz.questions
        .where((q) => _results[q.id] == true)
        .length;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.amber.withValues(alpha: 0.45)),
        boxShadow: [
          BoxShadow(
            color: AppColors.amber.withValues(alpha: 0.06),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              const Icon(Icons.bolt_rounded, size: 18, color: AppColors.amber),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${widget.quiz.topic}${_isRetryPass ? " · Retry Missed" : ""}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    Text(
                      '${widget.quiz.courseCode} · ${widget.quiz.originBadgeLabel} · 5Q Max Assimilation',
                      style: TextStyle(fontSize: 10.5, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.amber.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _finished
                      ? '$correctTotal/${widget.quiz.questions.length}'
                      : 'Q${_idx + 1}/${_activeQuestions.length}',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: AppColors.amber,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Progress segments
          Row(
            children: List.generate(_activeQuestions.length, (i) {
              final q = _activeQuestions[i];
              final res = _results[q.id];
              final col = res == true
                  ? AppColors.emerald
                  : (res == false
                      ? AppColors.rose
                      : (i == _idx && !_finished
                          ? AppColors.amber
                          : AppColors.border));
              return Expanded(
                child: Container(
                  height: 4,
                  margin: EdgeInsets.only(right: i < _activeQuestions.length - 1 ? 4 : 0),
                  decoration: BoxDecoration(
                    color: col,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 12),

          if (_finished)
            _buildScorecard(correctTotal, missedNow)
          else
            _buildActiveQuestion(),
        ],
      ),
    );
  }

  Widget _buildActiveQuestion() {
    final q = _q;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: (q.isMcq ? AppColors.cyan : AppColors.okumPurpleLight)
                    .withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                q.tierLabel.toUpperCase(),
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  color: q.isMcq ? AppColors.cyan : AppColors.okumPurpleLight,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: InkWell(
                onTap: q.sourceEntityId != null && widget.onOpenNoteSource != null
                    ? () => widget.onOpenNoteSource!(q.sourceEntityId!)
                    : null,
                child: Text(
                  q.sourceLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: q.sourceEntityId != null ? AppColors.cyan : AppColors.textMuted,
                    decoration: q.sourceEntityId != null ? TextDecoration.underline : null,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          q.question,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            height: 1.4,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 12),

        if (q.isMcq) ...[
          ...List.generate(q.options.length, (i) {
            final letter = String.fromCharCode(65 + i);
            final isRight = i == q.correctIndex;
            final isPicked = _pickedOption == i;

            Color borderCol = AppColors.border;
            Color bgCol = AppColors.surfaceElevated.withValues(alpha: 0.65);
            if (_revealed) {
              if (isRight) {
                borderCol = AppColors.emerald;
                bgCol = AppColors.emerald.withValues(alpha: 0.15);
              } else if (isPicked && !isRight) {
                borderCol = AppColors.rose;
                bgCol = AppColors.rose.withValues(alpha: 0.15);
              }
            }

            return Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: InkWell(
                onTap: _revealed ? null : () => _commitMcq(i),
                borderRadius: BorderRadius.circular(11),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
                  decoration: BoxDecoration(
                    color: bgCol,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: borderCol, width: _revealed && (isRight || isPicked) ? 1.5 : 1),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 22,
                        height: 22,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: borderCol.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          letter,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: _revealed && isRight
                                ? AppColors.emerald
                                : (_revealed && isPicked ? AppColors.rose : AppColors.textPrimary),
                          ),
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          q.options[i],
                          style: TextStyle(fontSize: 12.5, height: 1.35, color: AppColors.textPrimary),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ] else ...[
          // Q5 Feynman Active Synthesis Input
          TextField(
            controller: _feynmanCtrl,
            enabled: !_revealed,
            minLines: 2,
            maxLines: 3,
            style: TextStyle(fontSize: 13, color: AppColors.textPrimary),
            decoration: InputDecoration(
              hintText: 'Write 1–2 crisp sentences in your own words before unlocking...',
              hintStyle: TextStyle(fontSize: 12, color: AppColors.textMuted),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 8),
          if (!_revealed)
            Row(
              children: [
                ElevatedButton.icon(
                  onPressed: _commitFeynman,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.okumPurple,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.check_rounded, size: 15),
                  label: const Text('Check My Answer', style: TextStyle(fontSize: 12)),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: _commitDontKnow,
                  child: Text('I don\'t know — teach me', style: TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
                ),
              ],
            ),
        ],

        if (q.isMcq && !_revealed)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _commitDontKnow,
              child: Text('I don\'t know — teach me', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
            ),
          ),

        // Instant Micro-Feedback Diagnostic
        if (_revealed) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: (_currentCorrect ? AppColors.emerald : AppColors.amber).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: (_currentCorrect ? AppColors.emerald : AppColors.amber).withValues(alpha: 0.4),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      _currentCorrect ? Icons.check_circle_rounded : Icons.lightbulb_outline_rounded,
                      size: 15,
                      color: _currentCorrect ? AppColors.emerald : AppColors.amber,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _currentCorrect
                          ? 'Spot on! Assimilation locked in.'
                          : (_gaveUp ? 'Teach-me breakdown:' : 'Exam trap caught — review why:'),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: _currentCorrect ? AppColors.emerald : AppColors.amber,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                if (!q.isMcq && q.modelAnswer.isNotEmpty) ...[
                  Text(
                    'Ideal Answer: ${q.modelAnswer}',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                  ),
                  const SizedBox(height: 4),
                ],
                Text(
                  q.explanation,
                  style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (widget.onChallengeQuestion != null)
                TextButton.icon(
                  onPressed: () => widget.onChallengeQuestion!(q),
                  icon: Icon(Icons.flag_outlined, size: 14, color: AppColors.textMuted),
                  label: Text('Verify Answer', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                ),
              const Spacer(),
              ElevatedButton.icon(
                onPressed: _nextQuestion,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.amber,
                  foregroundColor: Colors.black,
                ),
                icon: Icon(
                  _idx < _activeQuestions.length - 1 ? Icons.arrow_forward_rounded : Icons.emoji_events_rounded,
                  size: 16,
                ),
                label: Text(
                  _idx < _activeQuestions.length - 1 ? 'Next Question' : 'Finish Quiz',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildScorecard(int correct, List<FocusyQuizQuestion> missed) {
    final total = widget.quiz.questions.length;
    final pct = total > 0 ? (correct / total * 100).round() : 0;
    final accent = pct >= 80 ? AppColors.emerald : (pct >= 60 ? AppColors.amber : AppColors.rose);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: accent.withValues(alpha: 0.4)),
          ),
          child: Row(
            children: [
              Icon(Icons.emoji_events_rounded, size: 28, color: accent),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Assimilation Score: $correct / $total ($pct%)',
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900, color: accent),
                    ),
                    Text(
                      missed.isEmpty
                          ? 'Clean sweep! Every concept locked in.'
                          : '${missed.length} gap${missed.length == 1 ? "" : "s"} exposed — close them right now while fresh.',
                      style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (missed.isNotEmpty)
              ElevatedButton.icon(
                onPressed: () => _retryMissed(missed),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.amber,
                  foregroundColor: Colors.black,
                ),
                icon: const Icon(Icons.replay_rounded, size: 15),
                label: Text('Retry Missed (${missed.length}Q)', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
              ),
            if (missed.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () => widget.onExplainWeakSpots(missed),
                style: OutlinedButton.styleFrom(foregroundColor: AppColors.cyan),
                icon: const Icon(Icons.psychology_rounded, size: 15),
                label: const Text('Explain My Weak Spots', style: TextStyle(fontSize: 11.5)),
              ),
            OutlinedButton.icon(
              onPressed: () => widget.onSaveWeakPointsToNotak(widget.quiz, missed),
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.mint),
              icon: const Icon(Icons.note_add_outlined, size: 15),
              label: Text(
                missed.isEmpty ? 'Save Summary to Notak' : 'Save Weak Points to Notak',
                style: const TextStyle(fontSize: 11.5),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
