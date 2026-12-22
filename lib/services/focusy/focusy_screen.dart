import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../core/ai/focusy_local_engine.dart';
import '../../core/ai/groq_service.dart';
import '../../core/database/database_helper.dart';
import '../../core/markdown/zwanane_markdown_view.dart';
import '../../core/models/course_vault_model.dart';
import '../../core/models/focusy_message.dart';
import '../../core/models/focusy_quiz_model.dart';
import '../../core/models/focusy_session.dart';
import '../../core/models/note_model.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/p2p/device_identity.dart';
import '../../core/p2p/sync_engine.dart';
import '../../core/storage/vault_service.dart';
import '../../core/theme/theme.dart';
import '../fr/widgets/p2p_sync_pill.dart';
import '../notak/note_editor_screen.dart';
import '../timio/analytics/timio_analytics_service.dart';
import 'widgets/course_vault_sheets.dart';
import 'widgets/focusy_quiz_card.dart';

enum _FocusyRunMode { auto, webLocal, offline }

class FocusyScreen extends StatefulWidget {
  final String? initialCourseCode;
  final bool startQuickQuiz;
  final bool embeddedInPane;
  final String? slotLabel;
  final Color? courseAccent;
  final VoidCallback? onClosePane;

  /// Optional live Focus Room sibling pane awareness (reads what is open next to Focusy).
  final String? siblingArtifactTitle;
  final String? siblingArtifactContent;
  final String? siblingArtifactType; // 'note' or 'document'

  const FocusyScreen({
    super.key,
    this.initialCourseCode,
    this.startQuickQuiz = false,
    this.embeddedInPane = false,
    this.slotLabel,
    this.courseAccent,
    this.onClosePane,
    this.siblingArtifactTitle,
    this.siblingArtifactContent,
    this.siblingArtifactType,
  });

  @override
  State<FocusyScreen> createState() => _FocusyScreenState();
}

class _FocusyScreenState extends State<FocusyScreen> {
  final TextEditingController _promptController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _focusNode = FocusNode();

  List<FocusyMessage> _messages = [];
  String _currentSessionId = const Uuid().v4();
  List<FocusySession> _sessions = [];
  bool _isLoadingHistory = true;
  bool _isGenerating = false;
  bool _isGeneratingQuiz = false;

  _FocusyRunMode _runMode = _FocusyRunMode.auto;
  bool _socraticMode = false;
  bool _attachSiblingPane = true;

  // Live SSE streaming draft
  String _streamingDraft = '';

  // Inline 5-Question Assimilation Quizzes attached to chat messages
  final Map<String, FocusyQuizSet> _inlineQuizzes = {};

  // Retry / Offline Queue state (never poisons SQLite history)
  String? _lastFailedPrompt;
  String? _lastErrorText;
  final List<String> _offlineQueue = [];

  List<CourseVault> _vaults = [];
  String? _selectedCourseCode;
  String _contextStatusLabel = 'Lean Auto';
  int _lastContextTokens = 0;

  String _currentModel = 'openai/gpt-oss-120b';
  List<String> _availableModels = [];

  final List<String> _promptSuggestions = const [
    'Quiz me with 5 questions on my active course',
    'Explain a concept from my notes & connect web examples',
    'Summarize key formulas & exam traps',
    'Walk me through a hard topic step by step',
  ];

  @override
  void initState() {
    super.initState();
    _selectedCourseCode = widget.initialCourseCode;
    VaultService.instance.vaultsVersion.addListener(_onVaultsUpdated);
    _loadInitialState();
  }

  @override
  void didUpdateWidget(covariant FocusyScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialCourseCode != widget.initialCourseCode &&
        widget.initialCourseCode != null) {
      setState(() {
        _selectedCourseCode = widget.initialCourseCode;
        final match = _activeVault;
        _contextStatusLabel =
            match != null ? '${match.courseCode} Context' : 'Lean Auto';
      });
    }
  }

  @override
  void dispose() {
    VaultService.instance.vaultsVersion.removeListener(_onVaultsUpdated);
    _promptController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onVaultsUpdated() => _reloadVaults();

  Future<void> _reloadVaults() async {
    final loaded = await VaultService.instance.loadAllVaults();
    if (!mounted) return;
    setState(() => _vaults = loaded);
  }

  CourseVault? get _activeVault {
    if (_selectedCourseCode == null) return null;
    final norm = VaultService.normalizeCode(_selectedCourseCode!);
    for (final v in _vaults) {
      if (VaultService.normalizeCode(v.courseCode) == norm) return v;
    }
    return null;
  }

  FocusySession? get _currentSessionObj =>
      _sessions.where((s) => s.id == _currentSessionId).firstOrNull;

  Future<void> _loadInitialState() async {
    await VaultService.instance.scanDiskToJournal(DeviceIdentity.instance.deviceId);
    final vaults = await VaultService.instance.loadAllVaults();
    final sessions = await DatabaseHelper.instance.getAllFocusySessions();
    final model = await GroqService.instance.currentModel;
    final liveModels = await GroqService.instance.fetchAvailableModels();

    String activeSessionId = const Uuid().v4();
    List<FocusyMessage> msgs = [];

    if (sessions.isNotEmpty) {
      activeSessionId = sessions.first.id;
      msgs = await DatabaseHelper.instance.getFocusyMessagesBySession(activeSessionId);
    } else {
      final legacy = await DatabaseHelper.instance.getFocusyMessages();
      if (legacy.isNotEmpty) {
        activeSessionId = legacy.first.sessionId;
        msgs = legacy;
      }
    }

    if (mounted) {
      setState(() {
        _vaults = vaults;
        _sessions = sessions;
        _currentSessionId = activeSessionId;
        _messages = msgs;
        _currentModel = model;
        _availableModels = liveModels;
        _isLoadingHistory = false;
        if (_selectedCourseCode != null && _selectedCourseCode!.isNotEmpty) {
          _contextStatusLabel = '${_selectedCourseCode!} Notes';
        }
      });
      _scrollToBottom();

      if (widget.startQuickQuiz) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _launchAssimilationQuiz());
      }
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  // ── CORE MESSAGE DISPATCHER (3-MODE ROUTER + LIVE SSE + QUIZ INTENT) ──
  Future<void> _handleSendMessage([String? customPrompt, bool forceOffline = false]) async {
    final text = (customPrompt ?? _promptController.text).trim();
    if (text.isEmpty || _isGenerating || _isGeneratingQuiz) return;

    _promptController.clear();
    setState(() {
      _lastFailedPrompt = null;
      _lastErrorText = null;
    });

    // Natural quiz intent trigger ("quiz me on...", "5 question quiz...")
    if (!forceOffline && FocusyLocalEngine.isQuizIntent(text)) {
      await _launchAssimilationQuiz(topicOverride: text);
      return;
    }

    final userMsg = FocusyMessage(
      id: const Uuid().v4(),
      sessionId: _currentSessionId,
      role: 'user',
      content: text,
      timestamp: DateTime.now(),
    );

    // Snapshot CLEAN history BEFORE appending userMsg (fixes duplicate prompt bug!)
    final priorHistory = List<FocusyMessage>.from(_messages);

    setState(() {
      _messages.add(userMsg);
      _isGenerating = true;
      _streamingDraft = '';
    });
    _scrollToBottom();

    TimioAnalyticsService.instance.logAppActivity(
      tool: 'focusy',
      action: widget.embeddedInPane ? 'focus_pane_prompt' : 'prompt',
      courseCode: _selectedCourseCode,
      targetId: _currentSessionId,
      targetTitle: text.length > 60 ? '${text.substring(0, 60)}...' : text,
      bypassDebounce: true,
    );

    // Mode 1: True Zero-Token Offline Local Brain
    if (forceOffline || _runMode == _FocusyRunMode.offline) {
      final offline = await FocusyLocalEngine.answerOffline(
        prompt: text,
        selectedCourseCode: _selectedCourseCode,
      );
      await DatabaseHelper.instance.createFocusyMessage(
        userMsg,
        courseCode: _selectedCourseCode,
      );
      final assistantMsg = FocusyMessage(
        id: const Uuid().v4(),
        sessionId: _currentSessionId,
        role: 'assistant',
        content: offline.markdown,
        model: 'Offline Local Brain',
        sources: offline.sources.map((s) => s.toSourceTag()).toList(),
        tokens: 0,
        timestamp: DateTime.now(),
      );
      await DatabaseHelper.instance.createFocusyMessage(
        assistantMsg,
        courseCode: _selectedCourseCode,
      );
      final updatedSessions = await DatabaseHelper.instance.getAllFocusySessions();
      if (mounted) {
        setState(() {
          _messages.add(assistantMsg);
          _sessions = updatedSessions;
          _contextStatusLabel = 'Offline · 0 tok';
          _lastContextTokens = 0;
          _isGenerating = false;
        });
        _scrollToBottom();
      }
      return;
    }

    // Mode 2 & 3: Surgical BM25 Local Context + Smart Course-Scoped Web+Local Fusion
    try {
      final useSibling = _attachSiblingPane &&
          widget.siblingArtifactTitle != null &&
          widget.siblingArtifactTitle!.trim().isNotEmpty;

      final retrieval = await FocusyLocalEngine.buildSurgicalContext(
        userPrompt: text,
        selectedCourseCode: _selectedCourseCode,
        socraticMode: _socraticMode,
        forceWebFusion: _runMode == _FocusyRunMode.webLocal,
        rollingSummary: _currentSessionObj?.rollingSummary,
        siblingArtifactTitle: useSibling ? widget.siblingArtifactTitle : null,
        siblingArtifactContent: useSibling ? widget.siblingArtifactContent : null,
        siblingArtifactType: useSibling ? widget.siblingArtifactType : null,
      );

      // In Auto mode: search web ONLY when local coverage is thin and query isn't a casual greeting
      final shouldSearchWeb = _runMode == _FocusyRunMode.webLocal ||
          (_runMode == _FocusyRunMode.auto &&
              !FocusySession.isLowSignalGreeting(text) &&
              !retrieval.hasStrongLocalCoverage &&
              text.split(RegExp(r'\s+')).length >= 3);

      // Adaptive output token budget
      final isDeepPrompt = RegExp(
        r'\b(derive|proof|step|code|algorithm|explain|compare|assignment|exam|calculate|solve|deeper)\b',
        caseSensitive: false,
      ).hasMatch(text);
      final maxOutTokens = FocusySession.isLowSignalGreeting(text)
          ? 220
          : (isDeepPrompt ? 1700 : 1200);

      final response = await GroqService.instance.sendMessage(
        prompt: text,
        history: priorHistory,
        enableWebSearch: shouldSearchWeb,
        courseScope: retrieval.courseNameForWebScope,
        systemPromptOverride: retrieval.systemPrompt,
        maxTokens: maxOutTokens,
        onDelta: (accumulated) {
          if (mounted) {
            setState(() => _streamingDraft = accumulated);
            _scrollToBottom();
          }
        },
      );

      // Persist BOTH user & assistant ONLY once reply succeeds (eliminates orphaned dangling rows!)
      await DatabaseHelper.instance.createFocusyMessage(
        userMsg,
        courseCode: _selectedCourseCode,
      );

      final combinedSources = <String>[
        ...retrieval.localSources.map((s) => s.toSourceTag()),
        ...response.sourcesUsed,
      ];

      final assistantMsg = FocusyMessage(
        id: const Uuid().v4(),
        sessionId: _currentSessionId,
        role: 'assistant',
        content: response.content,
        model: response.modelUsed,
        sources: combinedSources,
        tokens: response.totalTokens,
        timestamp: DateTime.now(),
      );

      await DatabaseHelper.instance.createFocusyMessage(
        assistantMsg,
        courseCode: _selectedCourseCode,
      );

      // Update lightweight local rolling recap every 6+ messages (0 extra tokens!)
      if (_messages.length >= 6 && _messages.length % 4 == 0) {
        final recentQuestions = _messages
            .where((m) => m.isUser && !FocusySession.isLowSignalGreeting(m.content))
            .map((m) => m.content.trim())
            .toList();
        final recap = recentQuestions
            .take(5)
            .map((q) => '- ${q.length > 70 ? "${q.substring(0, 70)}..." : q}')
            .join('\n');
        await DatabaseHelper.instance.updateFocusySessionMeta(
          _currentSessionId,
          rollingSummary: 'Topics explored in this thread:\n$recap',
        );
      }

      final updatedSessions = await DatabaseHelper.instance.getAllFocusySessions();

      if (mounted) {
        setState(() {
          _messages.add(assistantMsg);
          _sessions = updatedSessions;
          _currentModel = response.modelUsed;
          _contextStatusLabel = response.sourcesUsed.isNotEmpty
              ? 'Web+Local · ${retrieval.summaryLabel}'
              : retrieval.summaryLabel;
          _lastContextTokens =
              response.totalTokens > 0 ? response.totalTokens : retrieval.estimatedInputTokens;
          _streamingDraft = '';
          _isGenerating = false;
        });
        _scrollToBottom();
      }
    } catch (e) {
      if (mounted) {
        // Remove the failed unsaved userMsg from UI so history stays spotless; show Retry / Offline card!
        setState(() {
          _messages.removeWhere((m) => m.id == userMsg.id);
          _streamingDraft = '';
          _isGenerating = false;
          _lastFailedPrompt = text;
          _lastErrorText = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  // ── 5-QUESTION MAX ASSIMILATION QUIZ ENGINE ──
  Future<void> _launchAssimilationQuiz({String? topicOverride}) async {
    if (_isGeneratingQuiz || _isGenerating) return;
    setState(() {
      _isGeneratingQuiz = true;
      _lastFailedPrompt = null;
      _lastErrorText = null;
    });

    final topicPrompt = (topicOverride ?? '').trim();
    final courseCode = _selectedCourseCode ?? 'GENERAL';
    final useSibling = _attachSiblingPane &&
        widget.siblingArtifactTitle != null &&
        widget.siblingArtifactTitle!.trim().isNotEmpty;

    FocusyQuizSet? quiz;

    if (_runMode != _FocusyRunMode.offline) {
      try {
        final retrieval = await FocusyLocalEngine.buildSurgicalContext(
          userPrompt: topicPrompt.isNotEmpty
              ? topicPrompt
              : 'key exam concepts formulas traps $courseCode',
          selectedCourseCode: _selectedCourseCode,
          siblingArtifactTitle: useSibling ? widget.siblingArtifactTitle : null,
          siblingArtifactContent: useSibling ? widget.siblingArtifactContent : null,
          siblingArtifactType: useSibling ? widget.siblingArtifactType : null,
        );

        final recentChatSnippet = _messages
            .where((m) => m.isAssistant && m.content.length > 40)
            .take(2)
            .map((m) => m.content.length > 450 ? m.content.substring(0, 450) : m.content)
            .join('\n---\n');

        final origin = useSibling
            ? 'open_pane'
            : (retrieval.localSources.isNotEmpty ? 'my_notes' : 'web_syllabus');
        final firstNoteId = retrieval.localSources
            .where((s) => s.type == 'note')
            .map((s) => s.entityId)
            .firstOrNull;

        final userSpec = StringBuffer()
          ..writeln('Course: $courseCode')
          ..writeln('Requested focus: ${topicPrompt.isNotEmpty ? topicPrompt : "Core exam concepts & traps"}')
          ..writeln('Source Origin: $origin');
        if (retrieval.localSources.isNotEmpty) {
          userSpec.writeln('\nLOCAL STUDY MATERIAL:');
          for (final s in retrieval.localSources.take(3)) {
            userSpec.writeln('- ${s.title}: ${s.snippet}');
          }
        }
        if (recentChatSnippet.isNotEmpty) {
          userSpec.writeln('\nRECENT DISCUSSION:\n$recentChatSnippet');
        }

        final rawJson = await GroqService.instance.runOneShotPrompt(
          systemPrompt: FocusyLocalEngine.buildQuizSystemPrompt(),
          userPrompt: userSpec.toString(),
          jsonMode: true,
          maxTokens: 1200,
        );

        if (rawJson != null && rawJson.isNotEmpty) {
          quiz = FocusyLocalEngine.parseAndValidateQuizJson(
            rawJson: rawJson,
            courseCode: courseCode,
            fallbackTopic: useSibling
                ? widget.siblingArtifactTitle!
                : (topicPrompt.isNotEmpty ? topicPrompt : '$courseCode 5Q Drill'),
            sourceOrigin: origin,
            sourceEntityId: firstNoteId,
          );
        }
      } catch (e) {
        debugPrint('Focusy online quiz fallback triggered: $e');
      }
    }

    // Zero-token offline / cached fallback if offline or Groq JSON failed
    quiz ??= await FocusyLocalEngine.buildOfflineQuizFallback(
      courseCode: _selectedCourseCode,
      topicHint: topicPrompt.isNotEmpty ? topicPrompt : null,
    );

    if (!mounted) return;
    if (quiz == null) {
      setState(() => _isGeneratingQuiz = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No notes or cached quiz found offline yet — go online once or add a course note.'),
        ),
      );
      return;
    }

    // Persist generated quiz into SQLite + P2P sync for offline reuse forever!
    await DatabaseHelper.instance.upsertFocusyQuiz(quiz, DeviceIdentity.instance.deviceId);
    SyncEngine.instance.triggerQuickSync();

    // Insert a compact 1-line quiz anchor message so chat history stays clean (Trap #3 safeguard!)
    final quizMsgId = const Uuid().v4();
    final anchorMsg = FocusyMessage(
      id: quizMsgId,
      sessionId: _currentSessionId,
      role: 'assistant',
      content: '[Interactive 5Q Assimilation Quiz: ${quiz.topic} (${quiz.questions.length} questions · ${quiz.originBadgeLabel})]',
      model: 'Focusy 5Q Engine',
      timestamp: DateTime.now(),
    );

    setState(() {
      _inlineQuizzes[quizMsgId] = quiz!;
      _messages.add(anchorMsg);
      _isGeneratingQuiz = false;
    });
    _scrollToBottom();
  }

  Future<void> _saveMarkdownToNotak({
    required String title,
    required String content,
    String? topic,
  }) async {
    final now = DateTime.now();
    final cc = (_selectedCourseCode != null && _selectedCourseCode!.trim().isNotEmpty)
        ? _selectedCourseCode!.trim()
        : 'GENERAL';
    final note = NoteModel(
      id: const Uuid().v4(),
      title: title,
      content: content,
      courseCode: cc,
      topic: topic ?? 'Focusy Study Note',
      tags: const ['focusy', 'study'],
      createdAt: now,
      updatedAt: now,
    );
    await DatabaseHelper.instance.upsertNote(note, DeviceIdentity.instance.deviceId);
    SyncEngine.instance.notifyLocalMutation();
    SyncEngine.instance.triggerQuickSync();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('✓ Saved "$title" to Notak ($cc)'),
          backgroundColor: AppColors.emerald,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _openLocalSource(FocusyLocalSource src) async {
    if (src.type == 'note') {
      final note = await DatabaseHelper.instance.getNoteById(src.entityId);
      if (note != null && mounted) {
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => NoteEditorScreen(note: note)),
        );
      }
    } else if (src.type == 'vault') {
      _openCleanNotes();
    } else if (src.type == 'doc') {
      AppNavigation.toNust(context, subTab: 2);
    }
  }

  void _startNewChat() {
    setState(() {
      _currentSessionId = const Uuid().v4();
      _messages = [];
      _inlineQuizzes.clear();
      _lastFailedPrompt = null;
      _lastErrorText = null;
    });
    _promptController.clear();
    _focusNode.requestFocus();
  }

  Future<void> _switchSession(String sessionId) async {
    if (_currentSessionId == sessionId && _messages.isNotEmpty) return;
    final msgs = await DatabaseHelper.instance.getFocusyMessagesBySession(sessionId);
    if (mounted) {
      setState(() {
        _currentSessionId = sessionId;
        _messages = msgs;
        _inlineQuizzes.clear();
        _lastFailedPrompt = null;
        _lastErrorText = null;
      });
      _scrollToBottom();
    }
  }

  Future<void> _deleteSession(String sessionId) async {
    await DatabaseHelper.instance.deleteFocusySession(sessionId);
    final updated = await DatabaseHelper.instance.getAllFocusySessions();
    if (!mounted) return;
    setState(() {
      _sessions = updated;
      if (_currentSessionId == sessionId) {
        if (updated.isNotEmpty) {
          _currentSessionId = updated.first.id;
          DatabaseHelper.instance
              .getFocusyMessagesBySession(_currentSessionId)
              .then((m) {
            if (mounted) setState(() => _messages = m);
          });
        } else {
          _startNewChat();
        }
      }
    });
  }

  Future<void> _togglePinSession(FocusySession session) async {
    await DatabaseHelper.instance.updateFocusySessionMeta(
      session.id,
      isPinned: !session.isPinned,
    );
    final updated = await DatabaseHelper.instance.getAllFocusySessions();
    if (mounted) setState(() => _sessions = updated);
  }

  void _openCleanNotes() {
    final v = _activeVault;
    if (v == null) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => CourseCleanNotesSheet(
        vault: v,
        onVaultUpdated: _reloadVaults,
      ),
    );
  }

  String _formatSessionTime(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return DateFormat('MMM d').format(dt);
  }

  void _showChatHistoryModal(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) => Container(
          height: MediaQuery.of(context).size.height * 0.72,
          constraints: const BoxConstraints(maxWidth: 580),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            children: [
              Container(
                margin: const EdgeInsets.only(top: 8, bottom: 4),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  children: [
                    const Icon(Icons.forum_outlined, size: 20, color: AppColors.okumPurple),
                    const SizedBox(width: 8),
                    Text(
                      'Study Threads (${_sessions.length})',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _startNewChat();
                      },
                      icon: const Icon(Icons.add_rounded, size: 16, color: AppColors.okumPurple),
                      label: const Text('New Chat', style: TextStyle(fontSize: 12, color: AppColors.okumPurple)),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: AppColors.border),
              Expanded(
                child: _sessions.isEmpty
                    ? Center(child: Text('No study threads yet.', style: TextStyle(color: AppColors.textMuted)))
                    : ListView.separated(
                        padding: const EdgeInsets.all(14),
                        itemCount: _sessions.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final session = _sessions[idx];
                          final isCurrent = session.id == _currentSessionId;
                          return InkWell(
                            onTap: () {
                              Navigator.pop(ctx);
                              _switchSession(session.id);
                            },
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: const EdgeInsets.all(11),
                              decoration: BoxDecoration(
                                color: isCurrent
                                    ? AppColors.okumPurple.withValues(alpha: 0.12)
                                    : AppColors.surfaceElevated,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isCurrent ? AppColors.okumPurple : AppColors.border,
                                ),
                              ),
                              child: Row(
                                children: [
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: Icon(
                                      session.isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                                      size: 16,
                                      color: session.isPinned ? AppColors.amber : AppColors.textMuted,
                                    ),
                                    onPressed: () async {
                                      await _togglePinSession(session);
                                      setModalState(() {});
                                    },
                                  ),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            if (session.courseCode.isNotEmpty) ...[
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                                decoration: BoxDecoration(
                                                  color: AppColors.cyan.withValues(alpha: 0.14),
                                                  borderRadius: BorderRadius.circular(5),
                                                ),
                                                child: Text(
                                                  session.courseCode,
                                                  style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: AppColors.cyan),
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                            ],
                                            Expanded(
                                              child: Text(
                                                session.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
                                                  color: isCurrent ? AppColors.okumPurpleLight : AppColors.textPrimary,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          '${_formatSessionTime(session.updatedAt)} · ${session.messageCount} msgs',
                                          style: TextStyle(fontSize: 10.5, color: AppColors.textMuted),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    icon: Icon(Icons.delete_outline_rounded, size: 17, color: AppColors.textMuted),
                                    onPressed: () async {
                                      await _deleteSession(session.id);
                                      setModalState(() {});
                                    },
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showModelSelectorDialog() {
    final customModelController = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Row(
            children: [
              Icon(Icons.psychology_rounded, color: AppColors.okumPurple, size: 20),
              SizedBox(width: 8),
              Text('Select Groq Model', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ],
          ),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Automatic failover protects you on 429/503/timeout. Pick your preferred lead model:',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 180),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _availableModels.length,
                    itemBuilder: (_, idx) {
                      final m = _availableModels[idx];
                      final sel = m == _currentModel;
                      return ListTile(
                        dense: true,
                        leading: Icon(
                          sel ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
                          size: 18,
                          color: sel ? AppColors.okumPurple : AppColors.textMuted,
                        ),
                        title: Text(m, style: TextStyle(fontSize: 12.5, fontWeight: sel ? FontWeight.bold : FontWeight.normal)),
                        onTap: () async {
                          await GroqService.instance.setModel(m);
                          if (mounted) setState(() => _currentModel = m);
                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                      );
                    },
                  ),
                ),
                const Divider(),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: customModelController,
                        style: const TextStyle(fontSize: 12),
                        decoration: const InputDecoration(hintText: 'Custom model ID', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: () async {
                        final v = customModelController.text.trim();
                        if (v.isNotEmpty) {
                          await GroqService.instance.setModel(v);
                          if (mounted) setState(() => _currentModel = v);
                          if (ctx.mounted) Navigator.pop(ctx);
                        }
                      },
                      child: const Text('Apply'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                final live = await GroqService.instance.fetchAvailableModels();
                setDialogState(() => _availableModels = live);
              },
              child: const Text('Refresh Models'),
            ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          ],
        ),
      ),
    );
  }

  void _showSettingsDialog() {
    final keyController = TextEditingController();
    GroqService.instance.apiKey.then((k) => keyController.text = k);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Focusy AI API Key', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        content: TextField(
          controller: keyController,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'Groq API Key'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final k = keyController.text.trim();
              if (k.isNotEmpty) {
                await GroqService.instance.setApiKey(k);
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Groq API Key saved ✓')),
                  );
                }
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final body = Column(
      children: [
        widget.embeddedInPane ? _buildEmbeddedPaneHeader(context) : _buildTopHeader(context),
        Divider(height: 1, color: AppColors.border),
        _buildCourseContextBar(),
        Divider(height: 1, color: AppColors.borderSubtle),
        Expanded(
          child: _isLoadingHistory
              ? const Center(child: CircularProgressIndicator())
              : (_messages.isEmpty && _streamingDraft.isEmpty && _lastFailedPrompt == null)
                  ? _buildWelcomeHero()
                  : _buildMessagesList(),
        ),
        if (_isGeneratingQuiz)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: AppColors.surface,
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.amber)),
                SizedBox(width: 10),
                Text('Building your 5-question assimilation drill...', style: TextStyle(fontSize: 12, color: AppColors.amber)),
              ],
            ),
          ),
        _buildBottomInputBar(),
      ],
    );

    if (widget.embeddedInPane) {
      return Container(color: AppColors.background, child: body);
    }
    return Scaffold(backgroundColor: AppColors.background, body: body);
  }

  Widget _buildEmbeddedPaneHeader(BuildContext context) {
    final accent = widget.courseAccent ?? AppColors.rose;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      color: AppColors.surface.withValues(alpha: 0.92),
      child: Row(
        children: [
          if (widget.slotLabel != null && widget.slotLabel!.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(widget.slotLabel!, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: accent)),
            ),
            const SizedBox(width: 6),
          ],
          const Icon(Icons.psychology_rounded, size: 15, color: AppColors.rose),
          const SizedBox(width: 5),
          Text('Focusy AI', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          const SizedBox(width: 6),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                onTap: _showModelSelectorDialog,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.okumPurple.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _currentModel.split('/').last,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.okumPurpleLight),
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'New Chat',
            icon: const Icon(Icons.add_comment_outlined, size: 16, color: AppColors.okumPurple),
            onPressed: _startNewChat,
            visualDensity: VisualDensity.compact,
          ),
          IconButton(
            tooltip: 'Study Threads',
            icon: Icon(Icons.forum_outlined, size: 16, color: AppColors.textPrimary),
            onPressed: () => _showChatHistoryModal(context),
            visualDensity: VisualDensity.compact,
          ),
          IconButton(
            tooltip: 'API Key',
            icon: Icon(Icons.tune_rounded, size: 15, color: AppColors.textSecondary),
            onPressed: _showSettingsDialog,
            visualDensity: VisualDensity.compact,
          ),
          if (widget.onClosePane != null)
            IconButton(
              tooltip: 'Close Focusy AI Pane',
              icon: Icon(Icons.close_rounded, size: 16, color: AppColors.textMuted),
              onPressed: widget.onClosePane,
              visualDensity: VisualDensity.compact,
            ),
        ],
      ),
    );
  }

  Widget _buildTopHeader(BuildContext context) {
    return Container(
      color: AppColors.surface,
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 6,
        left: 12,
        right: 12,
        bottom: 8,
      ),
      child: Row(
        children: [
          IconButton(
            icon: Icon(Icons.home_rounded, size: 20, color: AppColors.textPrimary),
            onPressed: () => AppNavigation.toHome(context),
          ),
          if (Navigator.canPop(context))
            IconButton(
              icon: Icon(Icons.arrow_back_rounded, size: 20, color: AppColors.textPrimary),
              onPressed: () => Navigator.pop(context),
            ),
          Text('Focusy AI', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
          const SizedBox(width: 8),
          InkWell(
            onTap: _showModelSelectorDialog,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.okumPurple.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.okumPurple.withValues(alpha: 0.35)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_currentModel.split('/').last, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.okumPurpleLight)),
                  const Icon(Icons.arrow_drop_down_rounded, size: 16, color: AppColors.okumPurpleLight),
                ],
              ),
            ),
          ),
          const Spacer(),
          IconButton(icon: const Icon(Icons.add_comment_outlined, size: 19, color: AppColors.okumPurple), onPressed: _startNewChat),
          IconButton(
            icon: Badge(
              isLabelVisible: _sessions.isNotEmpty,
              label: Text('${_sessions.length}', style: const TextStyle(fontSize: 9, color: Colors.white)),
              backgroundColor: AppColors.okumPurple,
              child: Icon(Icons.forum_outlined, size: 19, color: AppColors.textPrimary),
            ),
            onPressed: () => _showChatHistoryModal(context),
          ),
          IconButton(icon: Icon(Icons.tune_rounded, size: 19, color: AppColors.textPrimary), onPressed: _showSettingsDialog),
          const P2PSyncPill(),
        ],
      ),
    );
  }

  Widget _buildCourseContextBar() {
    final activeVault = _activeVault;
    final hasSibling = widget.siblingArtifactTitle != null && widget.siblingArtifactTitle!.trim().isNotEmpty;

    return Container(
      width: double.infinity,
      color: AppColors.surfaceElevated.withValues(alpha: 0.45),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            // Focus Room Sidekick Chip (Reads open sibling pane!)
            if (hasSibling) ...[
              InkWell(
                onTap: () => setState(() => _attachSiblingPane = !_attachSiblingPane),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: _attachSiblingPane
                        ? AppColors.mint.withValues(alpha: 0.18)
                        : AppColors.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _attachSiblingPane ? AppColors.mint : AppColors.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.attach_file_rounded, size: 13, color: _attachSiblingPane ? AppColors.mint : AppColors.textMuted),
                      const SizedBox(width: 4),
                      Text(
                        'Reading: ${widget.siblingArtifactTitle!.length > 22 ? "${widget.siblingArtifactTitle!.substring(0, 22)}…" : widget.siblingArtifactTitle!}',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: _attachSiblingPane ? AppColors.mint : AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],

            // 1-Tap 5-Question Assimilation Quiz Launcher
            ElevatedButton.icon(
              onPressed: (_isGeneratingQuiz || _isGenerating) ? null : () => _launchAssimilationQuiz(),
              icon: const Icon(Icons.bolt_rounded, size: 13),
              label: const Text('Quiz (5Q)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.amber,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            const SizedBox(width: 8),

            // All Notes / Vault scope chips
            _scopeChip('All Notes', _selectedCourseCode == null, AppColors.cyan, () {
              setState(() => _selectedCourseCode = null);
            }),
            for (final v in _vaults) ...[
              const SizedBox(width: 6),
              _scopeChip(
                v.courseCode,
                _selectedCourseCode != null &&
                    VaultService.normalizeCode(_selectedCourseCode!) == VaultService.normalizeCode(v.courseCode),
                AppColors.okumPurpleLight,
                () => setState(() => _selectedCourseCode = v.courseCode),
              ),
            ],
            if (activeVault != null) ...[
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _openCleanNotes,
                icon: const Icon(Icons.menu_book_rounded, size: 13),
                label: const Text('Clean Notes', style: TextStyle(fontSize: 10.5)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.cyan,
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _scopeChip(String label, bool sel, Color color, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: sel ? color.withValues(alpha: 0.18) : AppColors.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: sel ? color : AppColors.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
            color: sel ? AppColors.textPrimary : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildWelcomeHero() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(
            children: [
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [AppColors.okumPurple, AppColors.cyan]),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Icon(Icons.psychology_rounded, size: 32, color: Colors.white),
              ),
              const SizedBox(height: 14),
              Text(
                'Focusy AI · Lean Study Partner',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
              ),
              const SizedBox(height: 6),
              Text(
                'Reads your Notak notes at ultra-low token cost, fuses Web + Local concepts cleanly, works offline, and builds 5-question assimilation quizzes.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary, height: 1.4),
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: _promptSuggestions.map((s) {
                  return InkWell(
                    onTap: () => _handleSendMessage(s),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Text(s, style: TextStyle(fontSize: 12, color: AppColors.textPrimary)),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMessagesList() {
    final extraStreaming = _isGenerating ? 1 : 0;
    final extraFailure = _lastFailedPrompt != null ? 1 : 0;
    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      itemCount: _messages.length + extraStreaming + extraFailure,
      itemBuilder: (_, idx) {
        if (idx < _messages.length) {
          final msg = _messages[idx];
          final inlineQuiz = _inlineQuizzes[msg.id];
          if (inlineQuiz != null) {
            return FocusyQuizCard(
              quiz: inlineQuiz,
              onQuizCompleted: (updatedQuiz, missed) async {
                setState(() => _inlineQuizzes[msg.id] = updatedQuiz);
                await DatabaseHelper.instance.upsertFocusyQuiz(
                  updatedQuiz,
                  DeviceIdentity.instance.deviceId,
                );
                SyncEngine.instance.triggerQuickSync();
                // Store compact 1-line summary into DB (keeps future history lean!)
                final missedTitles = missed.map((q) => q.tierLabel).take(3).join(', ');
                await DatabaseHelper.instance.createFocusyMessage(
                  FocusyMessage(
                    id: msg.id,
                    sessionId: _currentSessionId,
                    role: 'assistant',
                    content:
                        '[Completed 5Q Quiz "${updatedQuiz.topic}": ${updatedQuiz.lastScore}/${updatedQuiz.questions.length}'
                        '${missed.isNotEmpty ? " · gaps: $missedTitles" : " · 100% mastered"}]',
                    model: 'Focusy 5Q Engine',
                    timestamp: DateTime.now(),
                  ),
                  courseCode: _selectedCourseCode,
                );
              },
              onExplainWeakSpots: (missed) {
                final summary = missed.map((q) => '- ${q.question} (Ideal: ${q.modelAnswer})').join('\n');
                _handleSendMessage('Explain these exact weak spots I missed in my quiz clearly:\n$summary');
              },
              onSaveWeakPointsToNotak: (quiz, missed) {
                final buf = StringBuffer()
                  ..writeln('# ${quiz.topic} — Review Checklist')
                  ..writeln()
                  ..writeln('Score: **${quiz.lastScore}/${quiz.questions.length}**')
                  ..writeln();
                final items = missed.isNotEmpty ? missed : quiz.questions;
                for (final q in items) {
                  buf.writeln('### ${q.question}');
                  buf.writeln('- **Answer:** ${q.modelAnswer}');
                  buf.writeln('- **Why / Exam Trap:** ${q.explanation}');
                  buf.writeln();
                }
                _saveMarkdownToNotak(
                  title: '${quiz.courseCode} Quiz Review: ${quiz.topic}',
                  content: buf.toString(),
                  topic: 'Exam Review',
                );
              },
              onChallengeQuestion: (q) {
                _handleSendMessage(
                  'Double-check this quiz question carefully and verify whether the answer key is 100% accurate:\n'
                  'Question: ${q.question}\nKey: ${q.modelAnswer}',
                );
              },
              onOpenNoteSource: (noteId) async {
                final n = await DatabaseHelper.instance.getNoteById(noteId);
                if (n != null && mounted) {
                  Navigator.push(context, MaterialPageRoute(builder: (_) => NoteEditorScreen(note: n)));
                }
              },
            );
          }
          return _buildMessageBubble(msg);
        }

        if (_isGenerating && idx == _messages.length) {
          return _buildStreamingBubble();
        }
        return _buildFailedRetryCard();
      },
    );
  }

  Widget _buildStreamingBubble() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [AppColors.okumPurple, AppColors.cyan]),
              borderRadius: BorderRadius.circular(9),
            ),
            child: const Icon(Icons.psychology_rounded, size: 17, color: Colors.white),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 680),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.okumPurple.withValues(alpha: 0.4)),
              ),
              child: _streamingDraft.isEmpty
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.okumPurple)),
                        const SizedBox(width: 10),
                        Text('Thinking cleanly...', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                      ],
                    )
                  : ZwananeMarkdownView(
                      data: '$_streamingDraft▍',
                      variant: ZwananeMarkdownVariant.chatCompact,
                      accentColor: AppColors.okumPurpleLight,
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFailedRetryCard() {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppColors.rose.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.rose.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.wifi_off_rounded, size: 17, color: AppColors.rose),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Could not reach Groq right now (history kept clean)',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                ),
              ),
            ],
          ),
          if (_lastErrorText != null) ...[
            const SizedBox(height: 4),
            Text(_lastErrorText!, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ElevatedButton.icon(
                onPressed: () {
                  final p = _lastFailedPrompt;
                  if (p != null) _handleSendMessage(p);
                },
                icon: const Icon(Icons.refresh_rounded, size: 14),
                label: const Text('Retry Online', style: TextStyle(fontSize: 11.5)),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  final p = _lastFailedPrompt;
                  if (p != null) _handleSendMessage(p, true);
                },
                icon: const Icon(Icons.offline_bolt_rounded, size: 14, color: AppColors.cyan),
                label: const Text('Search Local Offline (0 tok)', style: TextStyle(fontSize: 11.5, color: AppColors.cyan)),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  final p = _lastFailedPrompt;
                  if (p != null && !_offlineQueue.contains(p)) {
                    setState(() {
                      _offlineQueue.add(p);
                      _lastFailedPrompt = null;
                      _lastErrorText = null;
                    });
                  }
                },
                icon: const Icon(Icons.schedule_send_rounded, size: 14, color: AppColors.amber),
                label: const Text('Queue for Later', style: TextStyle(fontSize: 11.5, color: AppColors.amber)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMessageBubble(FocusyMessage msg) {
    if (msg.isUser) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Flexible(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 560),
                padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
                decoration: BoxDecoration(
                  color: AppColors.okumPurple,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(16),
                    topRight: Radius.circular(4),
                    bottomLeft: Radius.circular(16),
                    bottomRight: Radius.circular(16),
                  ),
                ),
                child: Text(
                  msg.content,
                  style: const TextStyle(fontSize: 13.5, color: Colors.white, height: 1.35),
                ),
              ),
            ),
          ],
        ),
      );
    }

    // Separate honest Local sources vs real Web sources!
    final localSources = <FocusyLocalSource>[];
    final webSources = <({String label, String url})>[];
    for (final raw in msg.sources) {
      final loc = FocusyLocalSource.tryParseTag(raw);
      if (loc != null) {
        localSources.add(loc);
      } else if (raw.startsWith('web:')) {
        final rest = raw.substring(4);
        final pipe = rest.indexOf('|');
        if (pipe > 0) {
          webSources.add((label: rest.substring(0, pipe), url: rest.substring(pipe + 1)));
        }
      } else if (raw.startsWith('http://') || raw.startsWith('https://')) {
        webSources.add((label: 'Web Source', url: raw));
      }
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [AppColors.okumPurple, AppColors.cyan]),
              borderRadius: BorderRadius.circular(9),
            ),
            child: const Icon(Icons.psychology_rounded, size: 17, color: Colors.white),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 680),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(4),
                  topRight: Radius.circular(16),
                  bottomLeft: Radius.circular(16),
                  bottomRight: Radius.circular(16),
                ),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Honest Split Citation Chips (Local vs Web)
                  if (localSources.isNotEmpty || webSources.isNotEmpty) ...[
                    Wrap(
                      spacing: 6,
                      runSpacing: 5,
                      children: [
                        ...localSources.take(3).map((s) => InkWell(
                              onTap: () => _openLocalSource(s),
                              borderRadius: BorderRadius.circular(7),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(
                                  color: AppColors.cyan.withValues(alpha: 0.13),
                                  borderRadius: BorderRadius.circular(7),
                                  border: Border.all(color: AppColors.cyan.withValues(alpha: 0.35)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.description_outlined, size: 11, color: AppColors.cyan),
                                    const SizedBox(width: 4),
                                    Text(
                                      s.title.length > 26 ? '${s.title.substring(0, 26)}…' : s.title,
                                      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.cyan),
                                    ),
                                  ],
                                ),
                              ),
                            )),
                        ...webSources.take(2).map((w) => Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: AppColors.mint.withValues(alpha: 0.13),
                                borderRadius: BorderRadius.circular(7),
                                border: Border.all(color: AppColors.mint.withValues(alpha: 0.35)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.travel_explore_rounded, size: 11, color: AppColors.mint),
                                  const SizedBox(width: 4),
                                  Text(
                                    'Web: ${w.label}',
                                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.mint),
                                  ),
                                ],
                              ),
                            )),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],

                  ZwananeMarkdownView(
                    data: msg.content,
                    variant: ZwananeMarkdownVariant.chatCompact,
                    accentColor: AppColors.okumPurpleLight,
                    selectable: true,
                  ),

                  const SizedBox(height: 10),
                  // Compact Post-Reply Study Chips
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _microActionChip(Icons.note_add_outlined, 'Save to Notak', AppColors.mint, () {
                        final heading = msg.content
                            .split('\n')
                            .first
                            .replaceAll(RegExp(r'[#*`]+'), '')
                            .trim();
                        _saveMarkdownToNotak(
                          title: heading.isNotEmpty
                              ? (heading.length > 48 ? heading.substring(0, 48) : heading)
                              : 'Focusy Note',
                          content: msg.content,
                        );
                      }),
                      _microActionChip(Icons.bolt_rounded, 'Quiz Me (5Q)', AppColors.amber, () {
                        _launchAssimilationQuiz(topicOverride: 'Quiz me on what you just explained');
                      }),
                      _microActionChip(Icons.compress_rounded, 'Simpler', AppColors.cyan, () {
                        _handleSendMessage('Explain that simpler with a quick concrete analogy.');
                      }),
                      _microActionChip(Icons.expand_rounded, 'Go Deeper', AppColors.okumPurpleLight, () {
                        _handleSendMessage('Go deeper with a worked exam-style example.');
                      }),
                    ],
                  ),

                  const SizedBox(height: 8),
                  Divider(height: 1, color: AppColors.borderSubtle),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text(
                        '${(msg.model ?? _currentModel).split('/').last} · ${DateFormat('HH:mm').format(msg.timestamp)}'
                        '${msg.tokens > 0 ? " · ~${msg.tokens} tok" : ""}',
                        style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: Icon(Icons.copy_rounded, size: 14, color: AppColors.textMuted),
                        tooltip: 'Copy',
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: msg.content));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Copied to clipboard'), duration: Duration(seconds: 1)),
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _microActionChip(IconData icon, String label, Color color, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
            Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: color)),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomInputBar() {
    return Container(
      padding: EdgeInsets.only(
        left: 12,
        right: 12,
        top: 8,
        bottom: MediaQuery.of(context).padding.bottom + 8,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_offlineQueue.isNotEmpty) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: AppColors.amber.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.amber.withValues(alpha: 0.35)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.schedule_send_rounded, size: 14, color: AppColors.amber),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${_offlineQueue.length} queued prompt(s) ready when online',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.amber),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      final next = _offlineQueue.removeAt(0);
                      setState(() {});
                      _handleSendMessage(next);
                    },
                    child: const Text('Send Now', style: TextStyle(fontSize: 11, color: AppColors.amber)),
                  ),
                ],
              ),
            ),
          ],

          // Smart 3-Mode Selector + Socratic Toggle + Lean Token Telemetry
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _modePill(_FocusyRunMode.auto, 'Auto', Icons.auto_awesome_rounded, AppColors.okumPurpleLight),
                  const SizedBox(width: 5),
                  _modePill(_FocusyRunMode.webLocal, 'Web+Local', Icons.travel_explore_rounded, AppColors.mint),
                  const SizedBox(width: 5),
                  _modePill(_FocusyRunMode.offline, 'Offline', Icons.offline_bolt_rounded, AppColors.cyan),
                  const SizedBox(width: 5),
                  InkWell(
                    onTap: () => setState(() => _socraticMode = !_socraticMode),
                    borderRadius: BorderRadius.circular(9),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                      decoration: BoxDecoration(
                        color: _socraticMode ? AppColors.amber.withValues(alpha: 0.18) : AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: _socraticMode ? AppColors.amber : AppColors.borderSubtle),
                      ),
                      child: Text(
                        'Tutor',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: _socraticMode ? AppColors.amber : AppColors.textMuted,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    _lastContextTokens > 0
                        ? '$_contextStatusLabel · ~$_lastContextTokens tok'
                        : _contextStatusLabel,
                    style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
          ),

          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Container(
                  constraints: const BoxConstraints(maxHeight: 115),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.borderSubtle),
                  ),
                  child: TextField(
                    controller: _promptController,
                    focusNode: _focusNode,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _handleSendMessage(),
                    style: TextStyle(fontSize: 13.5, color: AppColors.textPrimary),
                    decoration: InputDecoration(
                      hintText: _runMode == _FocusyRunMode.offline
                          ? 'Search local notes, vaults & past answers (0 internet)...'
                          : 'Ask Focusy or type "quiz me on..."',
                      hintStyle: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                      border: InputBorder.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                icon: _isGenerating
                    ? const SizedBox(
                        width: 17,
                        height: 17,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.arrow_upward_rounded, size: 19),
                style: IconButton.styleFrom(
                  backgroundColor: AppColors.okumPurple,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.all(11),
                ),
                onPressed: _isGenerating ? null : () => _handleSendMessage(),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _modePill(_FocusyRunMode mode, String label, IconData icon, Color color) {
    final sel = _runMode == mode;
    return InkWell(
      onTap: () => setState(() => _runMode = mode),
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: sel ? color.withValues(alpha: 0.18) : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: sel ? color : AppColors.borderSubtle),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: sel ? color : AppColors.textMuted),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: sel ? FontWeight.w800 : FontWeight.w600,
                color: sel ? color : AppColors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
