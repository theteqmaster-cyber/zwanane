import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/database_helper.dart';
import '../../core/models/linker_models.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/navigation/document_launcher.dart';
import '../../core/theme/theme.dart';
import '../fr/widgets/p2p_sync_pill.dart';
import '../notak/note_editor_screen.dart';
import '../okum/okum_detail_screen.dart';
import '../okum/okum_screen.dart';
import '../receipts/mreceipt_screen.dart';
import 'linker_bot_service.dart';

/// Spacious, 0ms-latency offline menu & linker chatbot workspace.
/// Always opens into a fresh New Chat while preserving browseable Chat History.
class LinkerBotScreen extends StatefulWidget {
  final LinkerBotService? service;

  const LinkerBotScreen({super.key, this.service});

  @override
  State<LinkerBotScreen> createState() => _LinkerBotScreenState();
}

class _LinkerBotScreenState extends State<LinkerBotScreen> {
  static const Uuid _uuid = Uuid();

  late final LinkerBotService _bot;
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _inputFocusNode = FocusNode();

  late String _sessionId;
  final List<LinkerMessage> _messages = [];
  bool _isBusy = false;
  bool _isHistoryMode = false;

  @override
  void initState() {
    super.initState();
    _bot = widget.service ?? LinkerBotService();
    _startNewChat(focusInput: false);
  }

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  void _startNewChat({bool focusInput = true}) {
    _bot.resetFlow();
    final newId = _uuid.v4();
    setState(() {
      _sessionId = newId;
      _isHistoryMode = false;
      _messages
        ..clear()
        ..add(_bot.createInitialGreeting(newId));
    });
    if (focusInput) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _inputFocusNode.requestFocus();
      });
    }
  }

  Future<void> _send(String commandOrText, {String? displayLabel}) async {
    final trimmed = commandOrText.trim();
    if (trimmed.isEmpty || _isBusy) return;

    if (displayLabel == null) {
      _inputController.clear();
    }

    setState(() => _isBusy = true);
    try {
      final result = await _bot.processInput(
        sessionId: _sessionId,
        commandOrText: trimmed,
        displayLabel: displayLabel,
      );
      if (!mounted) return;
      setState(() {
        _messages.add(result.userMessage);
        _messages.add(result.botMessage);
        _isBusy = false;
      });
      _scrollToBottom();
    } catch (e, st) {
      debugPrint('LinkerBotScreen _send error: $e\n$st');
      if (mounted) setState(() => _isBusy = false);
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<void> _openCardTarget(LinkerCardData card) async {
    switch (card.type) {
      case LinkerCardType.note:
        final note = await DatabaseHelper.instance.getNoteById(card.entityId);
        if (!mounted) return;
        if (note == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Note no longer exists.')),
          );
          return;
        }
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => NoteEditorScreen(note: note)),
        );
        return;

      case LinkerCardType.document:
        final doc = await DatabaseHelper.instance.getDocumentById(card.entityId);
        if (!mounted) return;
        if (doc == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Document not found in Ulwazi library.')),
          );
          return;
        }
        final opened = await DocumentLauncher.openDocument(context, doc);
        if (!opened && mounted) {
          AppNavigation.toNust(context, subTab: 2);
        }
        return;

      case LinkerCardType.task:
        if (card.entityId.isNotEmpty) {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => OkumDetailScreen(taskId: card.entityId),
            ),
          );
        } else {
          final isList = card.extra['is_list'] == true;
          OkumScreen.pendingTabRequest.value = isList ? 'Lists' : 'Tasks';
          AppNavigation.toHome(context);
        }
        return;

      case LinkerCardType.printJob:
      case LinkerCardType.client:
        AppNavigation.toTab(context, 3);
        return;

      case LinkerCardType.receipt:
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => MReceiptScreen(initialReceiptId: card.entityId),
          ),
        );
        return;
    }
  }

  Future<void> _showHistorySheet() async {
    final sessions = await DatabaseHelper.instance.getAllLinkerSessions();
    if (!mounted) return;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            return DraggableScrollableSheet(
              initialChildSize: 0.65,
              minChildSize: 0.4,
              maxChildSize: 0.9,
              expand: false,
              builder: (_, sc) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 38,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 14),
                          decoration: BoxDecoration(
                            color: AppColors.border,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          const Icon(
                            Icons.history_rounded,
                            size: 19,
                            color: AppColors.okumPurple,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Linker Chat History (${sessions.length})',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: () {
                              Navigator.pop(sheetCtx);
                              _startNewChat();
                            },
                            icon: const Icon(Icons.add_rounded, size: 16),
                            label: const Text('New Chat'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (sessions.isEmpty)
                        Expanded(
                          child: Center(
                            child: Text(
                              'No saved chats yet — your quick actions appear here automatically.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ),
                        )
                      else
                        Expanded(
                          child: ListView.builder(
                            controller: sc,
                            itemCount: sessions.length,
                            itemBuilder: (_, idx) {
                              final session = sessions[idx];
                              final isActive = session.id == _sessionId;
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Material(
                                  color: isActive
                                      ? AppColors.okumPurple.withValues(alpha: 0.12)
                                      : AppColors.surfaceElevated.withValues(alpha: 0.55),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    side: BorderSide(
                                      color: isActive
                                          ? AppColors.okumPurple
                                          : AppColors.border,
                                    ),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: ListTile(
                                    onTap: () async {
                                      Navigator.pop(sheetCtx);
                                      await _loadExistingSession(session);
                                    },
                                    title: Text(
                                      session.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    subtitle: Text(
                                      '${DateFormat('d MMM, HH:mm').format(session.updatedAt)} • ${session.lastSnippet}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: AppColors.textMuted,
                                      ),
                                    ),
                                    trailing: IconButton(
                                      icon: Icon(
                                        Icons.delete_outline_rounded,
                                        size: 18,
                                        color: AppColors.textMuted,
                                      ),
                                      onPressed: () async {
                                        await DatabaseHelper.instance
                                            .deleteLinkerSession(session.id);
                                        setSheetState(() {
                                          sessions.removeAt(idx);
                                        });
                                        if (session.id == _sessionId && mounted) {
                                          _startNewChat(focusInput: false);
                                        }
                                      },
                                    ),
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
      },
    );
  }

  Future<void> _loadExistingSession(LinkerSession session) async {
    final msgs =
        await DatabaseHelper.instance.getLinkerMessagesBySession(session.id);
    if (!mounted) return;
    _bot.resetFlow();
    setState(() {
      _sessionId = session.id;
      _isHistoryMode = true;
      _messages
        ..clear()
        ..addAll(msgs.isEmpty ? [_bot.createInitialGreeting(session.id)] : msgs);
    });
    _scrollToBottom();
  }

  @override
  Widget build(BuildContext context) {
    final isFreshNewChat = _messages.length == 1 && !_isHistoryMode;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: AppColors.textPrimary),
          tooltip: 'Back to Okum',
          onPressed: () => Navigator.pop(context),
        ),
        titleSpacing: 0,
        title: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: AppColors.okumPurple.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppColors.okumPurple.withValues(alpha: 0.35),
                ),
              ),
              child: const Icon(
                Icons.smart_toy_outlined,
                size: 18,
                color: AppColors.okumPurple,
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Quick Linker Bot',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
                Text(
                  _isHistoryMode ? 'Chat History • Offline' : 'New Chat • Offline 0ms',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: AppColors.mint,
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.history_rounded, color: AppColors.textPrimary),
            tooltip: 'Chat History',
            onPressed: _showHistorySheet,
          ),
          IconButton(
            icon: const Icon(
              Icons.add_comment_outlined,
              color: AppColors.okumPurple,
            ),
            tooltip: 'New Chat',
            onPressed: _startNewChat,
          ),
          const SizedBox(width: 4),
          const ThemeToggleButton(),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: Column(
              children: [
                Expanded(
                  child: ListView.builder(
                    controller: _scrollController,
                    padding: EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: isFreshNewChat ? 32 : 18,
                    ),
                    itemCount: _messages.length,
                    itemBuilder: (ctx, idx) {
                      final msg = _messages[idx];
                      final isLastBot =
                          idx == _messages.length - 1 && msg.role == 'bot';
                      return _buildMessageTurn(msg, showChips: isLastBot);
                    },
                  ),
                ),

                // Airy Bottom Composer Pill
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 16),
                  child: FrostedGlass(
                    useBlur: false,
                    borderRadius: BorderRadius.circular(24),
                    color: AppColors.surface,
                    border: Border.all(color: AppColors.border, width: 1.2),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    child: Row(
                      children: [
                        Tooltip(
                          message: 'Show Root Menu',
                          child: IconButton(
                            icon: const Icon(
                              Icons.grid_view_rounded,
                              size: 20,
                              color: AppColors.okumPurple,
                            ),
                            onPressed: () =>
                                _send('menu:root', displayLabel: 'Main Menu'),
                          ),
                        ),
                        Expanded(
                          child: TextField(
                            controller: _inputController,
                            focusNode: _inputFocusNode,
                            onSubmitted: (val) => _send(val),
                            textInputAction: TextInputAction.send,
                            style: TextStyle(
                              fontSize: 14,
                              color: AppColors.textPrimary,
                            ),
                            decoration: InputDecoration(
                              hintText: _composerHintForStep(_bot.step),
                              hintStyle: TextStyle(
                                fontSize: 13,
                                color: AppColors.textMuted,
                              ),
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 10,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Material(
                          color: AppColors.okumPurple,
                          borderRadius: BorderRadius.circular(18),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: _isBusy
                                ? null
                                : () => _send(_inputController.text),
                            child: const Padding(
                              padding: EdgeInsets.all(10),
                              child: Icon(
                                Icons.arrow_upward_rounded,
                                size: 18,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _composerHintForStep(LinkerFlowStep step) {
    switch (step) {
      case LinkerFlowStep.awaitTaskInput:
        return 'Task text (e.g. Revise EVM tomorrow !high)...';
      case LinkerFlowStep.awaitNoteTitle:
        return 'Note title (or "Title - note body")...';
      case LinkerFlowStep.awaitNoteBody:
        return 'Note details...';
      case LinkerFlowStep.awaitListTitle:
        return 'Shopping list title...';
      case LinkerFlowStep.awaitListItems:
        return 'Items separated by commas (bread, milk, tea)...';
      case LinkerFlowStep.awaitPrintClient:
        return 'Client name...';
      case LinkerFlowStep.awaitPrintQuantity:
        return 'Enter copy / unit count...';
      case LinkerFlowStep.awaitSearchNotes:
        return 'Search Notak notes & topics...';
      case LinkerFlowStep.awaitSearchDocs:
        return 'Search Ulwazi files (e.g. mguni care)...';
      case LinkerFlowStep.awaitPrintService:
      case LinkerFlowStep.awaitPrintConfirm:
      case LinkerFlowStep.root:
        return 'Search notes, docs, or type task: / note: ...';
    }
  }

  Widget _buildMessageTurn(LinkerMessage msg, {required bool showChips}) {
    final isUser = msg.role == 'user';

    if (isUser) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Align(
          alignment: Alignment.centerRight,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 480),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            decoration: BoxDecoration(
              color: AppColors.okumPurple,
              borderRadius: BorderRadius.circular(18).copyWith(
                bottomRight: const Radius.circular(6),
              ),
            ),
            child: Text(
              msg.text,
              style: const TextStyle(
                fontSize: 13.5,
                color: Colors.white,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            constraints: const BoxConstraints(maxWidth: 560),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(18).copyWith(
                topLeft: const Radius.circular(6),
              ),
              border: Border.all(color: AppColors.border),
            ),
            child: Text(
              msg.text,
              style: TextStyle(
                fontSize: 14,
                height: 1.45,
                color: AppColors.textPrimary,
              ),
            ),
          ),

          if (msg.cards.isNotEmpty) ...[
            const SizedBox(height: 12),
            ...msg.cards.map((c) => _buildEntityCard(c)),
          ],

          if (showChips && msg.chips.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: msg.chips.map((chip) => _buildQuickChip(chip)).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEntityCard(LinkerCardData card) {
    Color accent;
    IconData icon;
    switch (card.type) {
      case LinkerCardType.note:
        accent = AppColors.cyan;
        icon = Icons.sticky_note_2_rounded;
        break;
      case LinkerCardType.document:
        accent = AppColors.okumPurple;
        icon = Icons.description_rounded;
        break;
      case LinkerCardType.task:
        accent = card.extra['is_list'] == true ? AppColors.amber : AppColors.mint;
        icon = card.extra['is_list'] == true
            ? Icons.shopping_cart_rounded
            : Icons.check_circle_outline_rounded;
        break;
      case LinkerCardType.printJob:
      case LinkerCardType.client:
        accent = AppColors.amber;
        icon = Icons.print_rounded;
        break;
      case LinkerCardType.receipt:
        accent = AppColors.amber;
        icon = Icons.receipt_long_rounded;
        break;
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _openCardTarget(card),
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: accent.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, size: 19, color: accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        card.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        card.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (card.badge != null) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      card.badge!,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: accent,
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 6),
                Icon(Icons.open_in_new_rounded, size: 16, color: accent),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildQuickChip(LinkerQuickChip chip) {
    final isBack = chip.command == 'menu:root';
    final color = isBack ? AppColors.textSecondary : AppColors.okumPurple;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _send(chip.command, displayLabel: chip.label),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          decoration: BoxDecoration(
            color: isBack
                ? AppColors.surfaceElevated.withValues(alpha: 0.65)
                : AppColors.okumPurple.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isBack
                  ? AppColors.border
                  : AppColors.okumPurple.withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(_chipIcon(chip.iconKey), size: 15, color: color),
              const SizedBox(width: 7),
              Text(
                chip.label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: isBack ? AppColors.textPrimary : AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  IconData _chipIcon(String key) {
    switch (key) {
      case 'check':
        return Icons.check_circle_outline_rounded;
      case 'note':
        return Icons.sticky_note_2_outlined;
      case 'cart':
        return Icons.shopping_cart_outlined;
      case 'print':
        return Icons.print_rounded;
      case 'search_note':
        return Icons.manage_search_rounded;
      case 'search_doc':
        return Icons.find_in_page_rounded;
      case 'menu':
        return Icons.grid_view_rounded;
      case 'person':
        return Icons.person_outline_rounded;
      case 'tag':
        return Icons.tag_rounded;
      default:
        return Icons.bolt_rounded;
    }
  }
}
