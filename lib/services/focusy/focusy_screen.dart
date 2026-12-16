import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../core/ai/groq_service.dart';
import '../../core/database/database_helper.dart';
import '../../core/markdown/zwanane_markdown_view.dart';
import '../../core/models/course_vault_model.dart';
import '../../core/models/focusy_message.dart';
import '../../core/models/focusy_session.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/p2p/device_identity.dart';
import '../../core/storage/vault_service.dart';
import '../../core/theme/theme.dart';
import '../fr/widgets/p2p_sync_pill.dart';
import '../timio/analytics/timio_analytics_service.dart';
import 'widgets/course_vault_sheets.dart';

class FocusyScreen extends StatefulWidget {
  final String? initialCourseCode;
  final bool startQuickQuiz;
  final bool embeddedInPane;
  final String? slotLabel;
  final Color? courseAccent;
  final VoidCallback? onClosePane;

  const FocusyScreen({
    super.key,
    this.initialCourseCode,
    this.startQuickQuiz = false,
    this.embeddedInPane = false,
    this.slotLabel,
    this.courseAccent,
    this.onClosePane,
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
  bool _enableWebSearch = false;
  bool _socraticMode = false;

  List<CourseVault> _vaults = [];
  String? _selectedCourseCode;
  String _contextStatusLabel = 'Zwanane Index';
  int _lastContextTokens = 0;

  String _currentModel = 'openai/gpt-oss-120b';
  List<String> _availableModels = [];

  final List<String> _promptSuggestions = const [
    'Summarize key formulas in my active course',
    'Walk me through a tough topic step by step',
    'What exams or academic tasks are pending?',
    'Explain ACID properties in database transactions',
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
            match != null ? '${match.courseCode} Vault' : 'Zwanane Index';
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

  void _onVaultsUpdated() {
    _reloadVaults();
  }

  Future<void> _reloadVaults() async {
    final loaded = await VaultService.instance.loadAllVaults();
    if (!mounted) return;
    setState(() {
      _vaults = loaded;
      if (_selectedCourseCode != null) {
        final match = _activeVault;
        if (match != null) {
          _contextStatusLabel = '${match.courseCode} Vault';
        }
      }
    });
  }

  CourseVault? get _activeVault {
    if (_selectedCourseCode == null) return null;
    final norm = VaultService.normalizeCode(_selectedCourseCode!);
    for (final v in _vaults) {
      if (VaultService.normalizeCode(v.courseCode) == norm) return v;
    }
    return null;
  }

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
        if (_activeVault != null) {
          _contextStatusLabel = '${_activeVault!.courseCode} Vault';
        }
      });
      _scrollToBottom();

      if (widget.startQuickQuiz && _activeVault != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _openQuickQuiz());
      }
    }
  }

  void _openCleanNotes() {
    final vault = _activeVault;
    if (vault == null) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => CourseCleanNotesSheet(
        vault: vault,
        onVaultUpdated: _reloadVaults,
      ),
    );
  }

  void _openQuickQuiz() {
    final vault = _activeVault;
    if (vault == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No compiled JSON vault found for this course yet in ~/Zwanane/zwanane_vault/'),
          duration: Duration(seconds: 3),
        ),
      );
      return;
    }
    showDialog(
      context: context,
      builder: (_) => CourseQuickQuizDialog(
        vault: vault,
        onVaultUpdated: _reloadVaults,
      ),
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _handleSendMessage([String? customText]) async {
    final text = (customText ?? _promptController.text).trim();
    if (text.isEmpty || _isGenerating) return;

    _promptController.clear();

    final userMsg = FocusyMessage(
      id: const Uuid().v4(),
      sessionId: _currentSessionId,
      role: 'user',
      content: text,
      timestamp: DateTime.now(),
    );

    setState(() {
      _messages.add(userMsg);
      _isGenerating = true;
    });
    _scrollToBottom();

    await DatabaseHelper.instance.createFocusyMessage(userMsg);
    TimioAnalyticsService.instance.logAppActivity(
      tool: 'focusy',
      action: widget.embeddedInPane ? 'focus_pane_prompt' : 'prompt',
      courseCode: _selectedCourseCode,
      targetId: _currentSessionId,
      targetTitle: text.length > 60 ? '${text.substring(0, 60)}...' : text,
      bypassDebounce: true,
    );

    try {
      // Build structured, token-budgeted context from Zwanane files & selected CourseVault
      final groundedCtx = await VaultService.instance.buildGroundedPromptContext(
        userPrompt: text,
        selectedCourseCode: _selectedCourseCode,
        socraticMode: _socraticMode,
      );

      final response = await GroqService.instance.sendMessage(
        prompt: text,
        history: _messages,
        enableWebSearch: _enableWebSearch,
        systemPromptOverride: groundedCtx.systemPrompt,
      );

      final assistantMsg = FocusyMessage(
        id: const Uuid().v4(),
        sessionId: _currentSessionId,
        role: 'assistant',
        content: response.content,
        model: response.modelUsed,
        sources: [
          groundedCtx.summaryLabel,
          ...response.sourcesUsed,
        ],
        timestamp: DateTime.now(),
      );

      if (mounted) {
        setState(() {
          _messages.add(assistantMsg);
          _currentModel = response.modelUsed;
          _contextStatusLabel = groundedCtx.summaryLabel;
          _lastContextTokens = groundedCtx.estimatedTokens;
          _isGenerating = false;
        });
        _scrollToBottom();

        if (response.autoSwitchedFrom != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: AppColors.surfaceElevated,
              content: Text(
                'Notice: Model ${response.autoSwitchedFrom} was decommissioned by Groq. Automatically switched to ${response.modelUsed}.',
                style: const TextStyle(fontSize: 12, color: AppColors.amber),
              ),
            ),
          );
        }
      }

      await DatabaseHelper.instance.createFocusyMessage(assistantMsg);
      final updatedSessions = await DatabaseHelper.instance.getAllFocusySessions();
      if (mounted) {
        setState(() => _sessions = updatedSessions);
      }
    } catch (e) {
      if (mounted) {
        final errorMsg = FocusyMessage(
          id: const Uuid().v4(),
          sessionId: _currentSessionId,
          role: 'assistant',
          content: 'Unable to complete request right now: $e\n\nPlease verify network connection or model configuration.',
          model: _currentModel,
          timestamp: DateTime.now(),
        );
        setState(() {
          _messages.add(errorMsg);
          _isGenerating = false;
        });
        _scrollToBottom();
      }
    }
  }

  void _startNewChat() {
    setState(() {
      _currentSessionId = const Uuid().v4();
      _messages = [];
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
      });
      _scrollToBottom();
    }
  }

  Future<void> _deleteSession(String sessionId) async {
    await DatabaseHelper.instance.deleteFocusySession(sessionId);
    final updatedSessions = await DatabaseHelper.instance.getAllFocusySessions();
    if (mounted) {
      setState(() {
        _sessions = updatedSessions;
        if (_currentSessionId == sessionId) {
          if (updatedSessions.isNotEmpty) {
            _currentSessionId = updatedSessions.first.id;
          } else {
            _currentSessionId = const Uuid().v4();
            _messages = [];
          }
        }
      });
      if (updatedSessions.isNotEmpty && _currentSessionId == updatedSessions.first.id) {
        _switchSession(_currentSessionId);
      }
    }
  }

  String _formatSessionTime(DateTime dt) {
    final now = DateTime.now();
    final difference = now.difference(dt);
    if (difference.inMinutes < 1) return 'Just now';
    if (difference.inHours < 1) return '${difference.inMinutes}m ago';
    if (difference.inDays == 0) return DateFormat('h:mm a').format(dt);
    if (difference.inDays == 1) return 'Yesterday';
    if (difference.inDays < 7) return DateFormat('EEE, h:mm a').format(dt);
    return DateFormat('dd MMM').format(dt);
  }

  void _showChatHistoryModal(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            return Container(
              height: MediaQuery.of(context).size.height * 0.72,
              constraints: const BoxConstraints(maxWidth: 580),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                border: Border(
                  top: BorderSide(color: AppColors.border),
                  left: BorderSide(color: AppColors.border),
                  right: BorderSide(color: AppColors.border),
                ),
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
                          'Previous Chats (${_sessions.length})',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            _startNewChat();
                          },
                          icon: const Icon(Icons.add_rounded, size: 16, color: AppColors.okumPurple),
                          label: const Text('New Chat', style: TextStyle(fontSize: 12, color: AppColors.okumPurple, fontWeight: FontWeight.w600)),
                          style: TextButton.styleFrom(
                            backgroundColor: AppColors.okumPurple.withValues(alpha: 0.1),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          icon: Icon(Icons.close_rounded, size: 18, color: AppColors.textMuted),
                          tooltip: 'Close',
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: AppColors.border),
                  Expanded(
                    child: _sessions.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.chat_bubble_outline_rounded, size: 40, color: AppColors.textMuted.withValues(alpha: 0.5)),
                                const SizedBox(height: 12),
                                Text(
                                  'No previous chats recorded yet',
                                  style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                                ),
                                const SizedBox(height: 8),
                                ElevatedButton.icon(
                                  onPressed: () {
                                    Navigator.pop(ctx);
                                    _startNewChat();
                                  },
                                  icon: const Icon(Icons.add_rounded, size: 16),
                                  label: const Text('Start First Chat', style: TextStyle(fontSize: 12)),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.okumPurple,
                                    foregroundColor: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                            itemCount: _sessions.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 8),
                            itemBuilder: (context, idx) {
                              final session = _sessions[idx];
                              final isCurrent = session.id == _currentSessionId;

                              return InkWell(
                                onTap: () {
                                  Navigator.pop(ctx);
                                  _switchSession(session.id);
                                },
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: isCurrent
                                        ? AppColors.okumPurple.withValues(alpha: 0.1)
                                        : AppColors.surfaceElevated,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: isCurrent
                                          ? AppColors.okumPurple.withValues(alpha: 0.6)
                                          : AppColors.border,
                                      width: isCurrent ? 1.5 : 1,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          color: (isCurrent ? AppColors.okumPurple : AppColors.secondary)
                                              .withValues(alpha: 0.15),
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(
                                          isCurrent ? Icons.chat_rounded : Icons.chat_bubble_outline_rounded,
                                          size: 16,
                                          color: isCurrent ? AppColors.okumPurple : AppColors.textMuted,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    session.title,
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w600,
                                                      color: isCurrent ? AppColors.okumPurple : AppColors.textPrimary,
                                                    ),
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                if (isCurrent) ...[
                                                  const SizedBox(width: 6),
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                    decoration: BoxDecoration(
                                                      color: AppColors.okumPurple.withValues(alpha: 0.2),
                                                      borderRadius: BorderRadius.circular(6),
                                                    ),
                                                    child: const Text(
                                                      'Active',
                                                      style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: AppColors.okumPurple),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                            const SizedBox(height: 4),
                                            if (session.lastSnippet != null && session.lastSnippet!.isNotEmpty)
                                              Text(
                                                session.lastSnippet!,
                                                style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            const SizedBox(height: 4),
                                            Row(
                                              children: [
                                                Icon(Icons.access_time_rounded, size: 11, color: AppColors.textMuted.withValues(alpha: 0.7)),
                                                const SizedBox(width: 3),
                                                Text(
                                                  _formatSessionTime(session.updatedAt),
                                                  style: TextStyle(fontSize: 10.5, color: AppColors.textMuted),
                                                ),
                                                const SizedBox(width: 8),
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                                  decoration: BoxDecoration(
                                                    color: AppColors.border.withValues(alpha: 0.5),
                                                    borderRadius: BorderRadius.circular(4),
                                                  ),
                                                  child: Text(
                                                    '${session.messageCount} msgs',
                                                    style: TextStyle(fontSize: 9.5, color: AppColors.textSecondary),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        icon: Icon(Icons.delete_outline_rounded, size: 17, color: AppColors.textMuted),
                                        tooltip: 'Delete Chat',
                                        onPressed: () {
                                          showDialog(
                                            context: context,
                                            builder: (deleteCtx) => AlertDialog(
                                              backgroundColor: AppColors.surface,
                                              title: const Row(
                                                children: [
                                                  Icon(Icons.delete_outline_rounded, color: AppColors.rose, size: 18),
                                                  SizedBox(width: 8),
                                                  Text('Delete Conversation', style: TextStyle(fontSize: 15)),
                                                ],
                                              ),
                                              content: Text(
                                                'Delete "${session.title}"? This cannot be undone.',
                                                style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                                              ),
                                              actions: [
                                                TextButton(
                                                  onPressed: () => Navigator.pop(deleteCtx),
                                                  child: const Text('Cancel'),
                                                ),
                                                ElevatedButton(
                                                  onPressed: () async {
                                                    Navigator.pop(deleteCtx);
                                                    await _deleteSession(session.id);
                                                    setModalState(() {});
                                                  },
                                                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.rose, foregroundColor: Colors.white),
                                                  child: const Text('Delete'),
                                                ),
                                              ],
                                            ),
                                          );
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
            );
          },
        );
      },
    );
  }

  void _clearHistory() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Row(
          children: [
            Icon(Icons.delete_outline_rounded, color: AppColors.rose, size: 20),
            SizedBox(width: 8),
            Text('Clear Current Chat', style: TextStyle(fontSize: 16)),
          ],
        ),
        content: Text(
          'Are you sure you want to clear this conversation? The messages in this chat will be removed.',
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await DatabaseHelper.instance.deleteFocusySession(_currentSessionId);
              final updated = await DatabaseHelper.instance.getAllFocusySessions();
              if (mounted) {
                setState(() {
                  _sessions = updated;
                  _startNewChat();
                });
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.rose, foregroundColor: Colors.white),
            child: const Text('Clear Chat'),
          ),
        ],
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
              Icon(Icons.psychology_rounded, color: AppColors.okumPurple, size: 22),
              SizedBox(width: 10),
              Text('Select Groq AI Model', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ],
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Groq dynamically evolves its model fleet. Choose from live discovered models or specify any custom model ID.',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 14),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 180),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _availableModels.length,
                    itemBuilder: (c, idx) {
                      final m = _availableModels[idx];
                      final isSelected = m == _currentModel;
                      return ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        leading: Icon(
                          isSelected ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
                          color: isSelected ? AppColors.okumPurple : AppColors.textMuted,
                          size: 18,
                        ),
                        title: Text(
                          m,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                            color: isSelected ? AppColors.okumPurple : AppColors.textPrimary,
                          ),
                        ),
                        onTap: () async {
                          await GroqService.instance.setModel(m);
                          if (mounted) {
                            setState(() => _currentModel = m);
                          }
                          if (ctx.mounted) {
                            Navigator.pop(ctx);
                          }
                        },
                      );
                    },
                  ),
                ),
                const Divider(height: 20),
                const Text('Or Enter Custom Model Name:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: customModelController,
                        style: const TextStyle(fontSize: 12),
                        decoration: InputDecoration(
                          hintText: 'e.g. llama-3.1-8b-instant',
                          hintStyle: TextStyle(fontSize: 12, color: AppColors.textMuted),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: () async {
                        final val = customModelController.text.trim();
                        if (val.isNotEmpty) {
                          await GroqService.instance.setModel(val);
                          if (mounted) {
                            setState(() => _currentModel = val);
                          }
                          if (ctx.mounted) {
                            Navigator.pop(ctx);
                          }
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.okumPurple,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      ),
                      child: const Text('Apply', style: TextStyle(fontSize: 12)),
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
                setDialogState(() {
                  _availableModels = live;
                });
              },
              child: const Text('Refresh from Groq'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }

  void _showSettingsDialog() {
    final keyController = TextEditingController();

    GroqService.instance.apiKey.then((k) {
      keyController.text = k;
    });

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Row(
          children: [
            Icon(Icons.tune_rounded, color: AppColors.mint, size: 20),
            SizedBox(width: 8),
            Text('Focusy AI Settings', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Configure your Groq API key. Zwanane uses high-speed cloud inference with zero local slowdown.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: keyController,
              obscureText: true,
              style: const TextStyle(fontSize: 12),
              decoration: InputDecoration(
                labelText: 'Groq API Key',
                labelStyle: const TextStyle(fontSize: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final newKey = keyController.text.trim();
              if (newKey.isNotEmpty) {
                await GroqService.instance.setApiKey(newKey);
                if (ctx.mounted) {
                  Navigator.pop(ctx);
                }
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Groq API Key updated successfully')),
                  );
                }
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.mint, foregroundColor: Colors.black87),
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
        // Top Navigation Strip (compact pane header when embedded in Focus Room)
        widget.embeddedInPane
            ? _buildEmbeddedPaneHeader(context)
            : _buildTopHeader(context),
        Divider(height: 1, color: AppColors.border),

        // Compiled Course Vault Context & Quick Drill Bar
        _buildCourseVaultContextBar(),
        Divider(height: 1, color: AppColors.borderSubtle),

        // Chat Canvas
        Expanded(
          child: _isLoadingHistory
              ? const Center(child: CircularProgressIndicator())
              : _messages.isEmpty
                  ? _buildWelcomeHero()
                  : _buildMessagesList(),
        ),

        // Generating indicator
        if (_isGenerating) _buildGeneratingBar(),

        // Bottom Input Bar
        _buildBottomInputBar(),
      ],
    );

    if (widget.embeddedInPane) {
      return Container(
        color: AppColors.background,
        child: body,
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      body: body,
    );
  }

  Widget _buildEmbeddedPaneHeader(BuildContext context) {
    final accent = widget.courseAccent ?? AppColors.rose;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.92),
      ),
      child: Row(
        children: [
          if (widget.slotLabel != null && widget.slotLabel!.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                widget.slotLabel!,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  color: accent,
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
          const Icon(Icons.psychology_rounded, size: 15, color: AppColors.rose),
          const SizedBox(width: 5),
          Text(
            'Focusy AI',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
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
                    border: Border.all(
                      color: AppColors.okumPurple.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          _currentModel.split('/').last,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: AppColors.okumPurple,
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      const Icon(
                        Icons.arrow_drop_down_rounded,
                        size: 13,
                        color: AppColors.okumPurple,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'New Chat',
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              minimumSize: const Size(28, 28),
              padding: EdgeInsets.zero,
            ),
            icon: const Icon(Icons.add_comment_outlined, size: 16, color: AppColors.okumPurple),
            onPressed: _startNewChat,
          ),
          IconButton(
            tooltip: 'Previous Chats',
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              minimumSize: const Size(28, 28),
              padding: EdgeInsets.zero,
            ),
            icon: Badge(
              isLabelVisible: _sessions.isNotEmpty,
              label: Text(
                '${_sessions.length}',
                style: const TextStyle(fontSize: 9, color: Colors.white),
              ),
              backgroundColor: AppColors.okumPurple,
              child: Icon(Icons.forum_outlined, size: 16, color: AppColors.textPrimary),
            ),
            onPressed: () => _showChatHistoryModal(context),
          ),
          IconButton(
            tooltip: 'API Settings',
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              minimumSize: const Size(28, 28),
              padding: EdgeInsets.zero,
            ),
            icon: Icon(Icons.tune_rounded, size: 15, color: AppColors.textSecondary),
            onPressed: _showSettingsDialog,
          ),
          if (widget.onClosePane != null)
            IconButton(
              tooltip: 'Close Focusy AI Pane',
              style: IconButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                minimumSize: const Size(28, 28),
                padding: EdgeInsets.zero,
              ),
              icon: Icon(Icons.close_rounded, size: 16, color: AppColors.textMuted),
              onPressed: widget.onClosePane,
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
            tooltip: 'Home Dashboard',
            onPressed: () => AppNavigation.toHome(context),
          ),
          if (Navigator.canPop(context)) ...[
            IconButton(
              icon: Icon(Icons.arrow_back_rounded, size: 20, color: AppColors.textPrimary),
              tooltip: 'Back',
              onPressed: () => Navigator.pop(context),
            ),
            const SizedBox(width: 2),
          ],
          Text(
            'Focusy AI',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(width: 10),

          // Model Selector Pill Button
          InkWell(
            onTap: _showModelSelectorDialog,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.okumPurple.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.okumPurple.withValues(alpha: 0.4)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.psychology_rounded, size: 14, color: AppColors.okumPurple),
                  const SizedBox(width: 5),
                  Text(
                    _currentModel.split('/').last,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.okumPurple,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(Icons.arrow_drop_down_rounded, size: 16, color: AppColors.okumPurple),
                ],
              ),
            ),
          ),

          const Spacer(),

          // New Chat button
          IconButton(
            icon: const Icon(Icons.add_comment_outlined, size: 19, color: AppColors.okumPurple),
            tooltip: 'New Chat',
            onPressed: _startNewChat,
          ),

          // Previous Chats / History button
          IconButton(
            icon: Badge(
              isLabelVisible: _sessions.isNotEmpty,
              label: Text('${_sessions.length}', style: const TextStyle(fontSize: 10, color: Colors.white)),
              backgroundColor: AppColors.okumPurple,
              child: Icon(Icons.forum_outlined, size: 19, color: AppColors.textPrimary),
            ),
            tooltip: 'Previous Chats',
            onPressed: () => _showChatHistoryModal(context),
          ),

          // Clear conversation button
          if (_messages.isNotEmpty)
            IconButton(
              icon: Icon(Icons.delete_sweep_rounded, size: 20, color: AppColors.textMuted),
              tooltip: 'Clear Conversation',
              onPressed: _clearHistory,
            ),

          // Settings button
          IconButton(
            icon: Icon(Icons.tune_rounded, size: 19, color: AppColors.textPrimary),
            tooltip: 'API Settings',
            onPressed: _showSettingsDialog,
          ),
          const SizedBox(width: 6),

          const P2PSyncPill(),
        ],
      ),
    );
  }

  Widget _buildCourseVaultContextBar() {
    final activeVault = _activeVault;

    return Container(
      width: double.infinity,
      color: AppColors.surfaceElevated.withValues(alpha: 0.45),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _buildVaultFilterChip(
              label: 'Workspace Index',
              isSelected: _selectedCourseCode == null,
              color: AppColors.cyan,
              icon: Icons.workspaces_outline,
              onTap: () => setState(() {
                _selectedCourseCode = null;
                _contextStatusLabel = 'Zwanane Index';
              }),
            ),
            for (final v in _vaults) ...[
              const SizedBox(width: 8),
              _buildVaultFilterChip(
                label: '${v.courseCode} (${v.masteredCount}/${v.topics.length})',
                isSelected: _selectedCourseCode != null &&
                    VaultService.normalizeCode(_selectedCourseCode!) ==
                        VaultService.normalizeCode(v.courseCode),
                color: AppColors.okumPurpleLight,
                icon: Icons.folder_special_rounded,
                onTap: () => setState(() {
                  _selectedCourseCode = v.courseCode;
                  _contextStatusLabel = '${v.courseCode} Vault';
                }),
              ),
            ],
            if (_vaults.isEmpty) ...[
              const SizedBox(width: 10),
              Text(
                'Drop compiled *.json files into zwanane_vault/ for course grounding',
                style: TextStyle(fontSize: 11, color: AppColors.textMuted),
              ),
            ],
            if (activeVault != null) ...[
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: _openCleanNotes,
                icon: const Icon(Icons.menu_book_rounded, size: 13),
                label: const Text('Clean Notes', style: TextStyle(fontSize: 11)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.cyan,
                  side: BorderSide(color: AppColors.cyan.withValues(alpha: 0.4)),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
              const SizedBox(width: 6),
              ElevatedButton.icon(
                onPressed: _openQuickQuiz,
                icon: const Icon(Icons.bolt_rounded, size: 13),
                label: const Text('Quick Quiz', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.amber,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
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

  Widget _buildVaultFilterChip({
    required String label,
    required bool isSelected,
    required Color color,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected
              ? color.withValues(alpha: 0.20)
              : AppColors.surface.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? color : AppColors.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: isSelected ? color : AppColors.textMuted),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? AppColors.textPrimary : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWelcomeHero() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppColors.okumPurple, AppColors.cyan],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.okumPurple.withValues(alpha: 0.3),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: const Icon(Icons.psychology_rounded, size: 36, color: Colors.white),
              ),
              const SizedBox(height: 18),
              Text(
                'Focusy AI Assistant',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Fast, condensed, and grounded summaries in 150–200 words. Ask questions, understand course concepts, and get instant answers without fluff.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary, height: 1.4),
              ),
              const SizedBox(height: 28),

              // Quick Prompt Suggestion Chips
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: _promptSuggestions.map((suggestion) {
                  return Material(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      onTap: () => _handleSendMessage(suggestion),
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.bolt_rounded,
                              size: 14,
                              color: AppColors.okumPurple,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                suggestion,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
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
    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      itemCount: _messages.length,
      itemBuilder: (context, index) {
        final msg = _messages[index];
        return _buildMessageItem(msg);
      },
    );
  }

  Widget _buildMessageItem(FocusyMessage msg) {
    if (msg.isUser) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Flexible(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 580),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: AppColors.okumPurple,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(18),
                    topRight: Radius.circular(4),
                    bottomLeft: Radius.circular(18),
                    bottomRight: Radius.circular(18),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.okumPurple.withValues(alpha: 0.2),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Text(
                  msg.content,
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: Colors.white,
                    height: 1.35,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    // Assistant Message Bubble
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.okumPurple, AppColors.cyan],
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.psychology_rounded, size: 18, color: Colors.white),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 680),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(4),
                  topRight: Radius.circular(18),
                  bottomLeft: Radius.circular(18),
                  bottomRight: Radius.circular(18),
                ),
                border: Border.all(color: AppColors.border),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Web Grounding Badge
                  if (msg.sources.isNotEmpty) ...[
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppColors.mint.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.mint.withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.travel_explore_rounded, size: 12, color: AppColors.mint),
                          const SizedBox(width: 5),
                          Text(
                            'Grounded with ${msg.sources.length} web sources',
                            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppColors.mint),
                          ),
                        ],
                      ),
                    ),
                  ],

                  // Markdown Content (shared scrollable table + copyable code engine)
                  ZwananeMarkdownView(
                    data: msg.content,
                    variant: ZwananeMarkdownVariant.chatCompact,
                    accentColor: AppColors.okumPurpleLight,
                    selectable: true,
                  ),

                  const SizedBox(height: 12),
                  Divider(height: 1, color: AppColors.borderSubtle),
                  const SizedBox(height: 6),

                  // Footer: Model Name, Time, 1-tap Copy
                  Row(
                    children: [
                      Text(
                        msg.model ?? _currentModel,
                        style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '• ${DateFormat('HH:mm').format(msg.timestamp)}',
                        style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: Icon(Icons.copy_rounded, size: 14, color: AppColors.textMuted),
                        tooltip: 'Copy Response',
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: msg.content));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Copied response to clipboard'), duration: Duration(seconds: 1)),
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

  Widget _buildGeneratingBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      color: AppColors.surface,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.okumPurple),
          ),
          SizedBox(width: 10),
          Text(
            'Focusy is researching and summarizing...',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary, fontStyle: FontStyle.italic),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomInputBar() {
    return Container(
      padding: EdgeInsets.only(
        left: 14,
        right: 14,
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
          // Context Mode Toggles + Grounded Footprint
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                InkWell(
                  onTap: () => setState(() => _socraticMode = !_socraticMode),
                  borderRadius: BorderRadius.circular(10),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: _socraticMode
                          ? AppColors.okumPurple.withValues(alpha: 0.2)
                          : AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: _socraticMode ? AppColors.okumPurpleLight : AppColors.borderSubtle,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.school_outlined,
                          size: 13,
                          color: _socraticMode ? AppColors.okumPurpleLight : AppColors.textMuted,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _socraticMode ? 'Socratic: On' : 'Socratic: Off',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: _socraticMode ? AppColors.okumPurpleLight : AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: () => setState(() => _enableWebSearch = !_enableWebSearch),
                  borderRadius: BorderRadius.circular(10),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: _enableWebSearch ? AppColors.mint.withValues(alpha: 0.15) : AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: _enableWebSearch ? AppColors.mint : AppColors.borderSubtle,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.travel_explore_rounded,
                          size: 13,
                          color: _enableWebSearch ? AppColors.mint : AppColors.textMuted,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _enableWebSearch ? 'Web: Active' : 'Web: Off',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: _enableWebSearch ? AppColors.mint : AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _lastContextTokens > 0
                        ? 'Grounded: $_contextStatusLabel (~$_lastContextTokens tok)'
                        : 'Grounded: $_contextStatusLabel',
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                  ),
                ),
              ],
            ),
          ),

          // Text Field + Send
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Container(
                  constraints: const BoxConstraints(maxHeight: 120),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.borderSubtle),
                  ),
                  child: TextField(
                    controller: _promptController,
                    focusNode: _focusNode,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (val) => _handleSendMessage(),
                    style: TextStyle(fontSize: 13.5, color: AppColors.textPrimary),
                    decoration: InputDecoration(
                      hintText: _activeVault != null
                          ? 'Ask about ${_activeVault!.courseCode} notes, formulas, or traps...'
                          : 'Ask Focusy (grounded in your Zwanane workspace)...',
                      hintStyle: TextStyle(fontSize: 13, color: AppColors.textMuted),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                icon: _isGenerating
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.arrow_upward_rounded, size: 20),
                tooltip: 'Send Prompt',
                style: IconButton.styleFrom(
                  backgroundColor: AppColors.okumPurple,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.all(12),
                ),
                onPressed: _isGenerating ? null : () => _handleSendMessage(),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
