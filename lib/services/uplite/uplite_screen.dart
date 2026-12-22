import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/database/database_helper.dart';
import '../../core/models/document_model.dart';
import '../../core/models/uplite_models.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/navigation/document_launcher.dart';
import '../../core/storage/thumbnail_service.dart';
import '../../core/theme/theme.dart';
import '../focus_room/course_focus_workspace_screen.dart';
import '../fr/widgets/p2p_sync_pill.dart';
import '../notak/note_editor_screen.dart';
import '../okum/okum_detail_screen.dart';
import 'uplite_service.dart';
import 'widgets/uplite_3day_graph_card.dart';

/// UPLITE — Calm HD WhatsApp-style Study Messenger replacing Federal Reserve.
/// Your notes, books, lists, neglected courses, and 3-day reading graphs message YOU proactively.
class UpliteScreen extends StatefulWidget {
  const UpliteScreen({super.key});

  @override
  State<UpliteScreen> createState() => _UpliteScreenState();
}

class _UpliteScreenState extends State<UpliteScreen> {
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    UpliteService.instance.setViewingInbox(true);
    UpliteService.instance.addListener(_onServiceChanged);
    UpliteService.instance.reload().then((_) => _scrollToBottom());
  }

  @override
  void dispose() {
    UpliteService.instance.setViewingInbox(false);
    UpliteService.instance.removeListener(_onServiceChanged);
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onServiceChanged() {
    if (!mounted) return;
    setState(() {});
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  Future<void> _runQuickAction(Future<void> Function() fn) async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      await fn();
    } finally {
      if (mounted) setState(() => _isBusy = false);
      _scrollToBottom();
    }
  }

  Future<void> _sendText() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty || _isBusy) return;
    _inputCtrl.clear();
    await _runQuickAction(() => UpliteService.instance.sendUserCommand(text));
  }

  Future<void> _openTarget(UpliteMessage msg) async {
    if (msg.targetType == 'course' && msg.targetId.isNotEmpty) {
      final courses = await DatabaseHelper.instance.getAllCourses();
      final match = courses.where((c) => c.id == msg.targetId).firstOrNull;
      if (match != null && mounted) {
        final activeList = courses.where((c) => c.isActive).toList();
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => CourseFocusWorkspaceScreen(
              initialCourse: match,
              activeCourses: activeList.isNotEmpty ? activeList : [match],
              mode: match.isActive
                  ? CourseWorkspaceMode.focusRoom
                  : CourseWorkspaceMode.generalCourse,
            ),
          ),
        );
        return;
      }
      if (mounted) AppNavigation.toNust(context, subTab: 3);
      return;
    }

    if (msg.targetType == 'document' && msg.targetId.isNotEmpty) {
      final doc = await DatabaseHelper.instance.getDocumentById(msg.targetId);
      if (doc != null && mounted) {
        final opened = await DocumentLauncher.openDocument(context, doc);
        if (!opened && mounted) {
          AppNavigation.toNust(context, subTab: 2);
        }
        return;
      }
      if (mounted) AppNavigation.toNust(context, subTab: 2);
      return;
    }

    if (msg.targetType == 'note' && msg.targetId.isNotEmpty) {
      final note = await DatabaseHelper.instance.getNoteById(msg.targetId);
      if (note != null && mounted) {
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => NoteEditorScreen(note: note)),
        );
        return;
      }
      if (mounted) AppNavigation.toNust(context, subTab: 1);
      return;
    }

    if (msg.targetType == 'task' && msg.targetId.isNotEmpty) {
      if (mounted) {
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => OkumDetailScreen(taskId: msg.targetId)),
        );
      }
    }
  }

  void _showSettingsSheet() {
    UpliteSettings draft = UpliteService.instance.settings;
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.notifications_active_rounded, color: AppColors.emerald, size: 20),
                  const SizedBox(width: 8),
                  const Text('Uplite Nudge Settings', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  const Spacer(),
                  IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(ctx)),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('OS Desktop / Android Notifications', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                subtitle: Text('Nudge you even when Zwanane is minimized', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                value: draft.notificationsEnabled,
                activeThumbColor: AppColors.emerald,
                onChanged: (v) => setSheetState(() => draft = draft.copyWith(notificationsEnabled: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('In-App WhatsApp-Style Banner', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                subtitle: Text('Brief calm drop preview when browsing other tabs', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                value: draft.inAppBannersEnabled,
                activeThumbColor: AppColors.cyan,
                onChanged: (v) => setSheetState(() => draft = draft.copyWith(inAppBannersEnabled: v)),
              ),
              const SizedBox(height: 8),
              Text('Organic Nudge Cadence (±25% randomized jitter):', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  (label: 'Study Crunch (~1h)', min: 60),
                  (label: 'Active (~2h)', min: 120),
                  (label: 'Gentle (~4h)', min: 240),
                ].map((opt) {
                  final sel = draft.cadenceMinutes == opt.min;
                  return ChoiceChip(
                    label: Text(opt.label, style: const TextStyle(fontSize: 11.5)),
                    selected: sel,
                    selectedColor: AppColors.emerald.withValues(alpha: 0.25),
                    onSelected: (_) => setSheetState(() => draft = draft.copyWith(cadenceMinutes: opt.min)),
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              Text(
                'Quiet Hours: ${draft.quietStartHour}:00 – 0${draft.quietEndHour}:00 (no midnight interruptions)',
                style: TextStyle(fontSize: 11, color: AppColors.textMuted),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await UpliteService.instance.triggerProactiveNudge(fireOsNotification: true);
                      },
                      icon: const Icon(Icons.notifications_outlined, size: 16),
                      label: const Text('Send Test Drop'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: AppColors.emerald, foregroundColor: Colors.black),
                      onPressed: () async {
                        await UpliteService.instance.updateSettings(draft);
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      child: const Text('Save Settings', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final messages = UpliteService.instance.messages;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          // WhatsApp-inspired Calm HD Header
          Container(
            color: AppColors.surface,
            padding: EdgeInsets.only(
              top: MediaQuery.of(context).padding.top + 8,
              left: 12,
              right: 12,
              bottom: 10,
            ),
            child: Row(
              children: [
                IconButton(
                  icon: Icon(Icons.home_rounded, size: 20, color: AppColors.textPrimary),
                  tooltip: 'Home Dashboard',
                  onPressed: () => AppNavigation.toHome(context),
                ),
                if (Navigator.canPop(context))
                  IconButton(
                    icon: Icon(Icons.arrow_back_rounded, size: 20, color: AppColors.textPrimary),
                    onPressed: () => Navigator.pop(context),
                  ),
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppColors.emerald, AppColors.cyan],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.bolt_rounded, size: 20, color: Colors.black),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Uplite',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: AppColors.textPrimary, letterSpacing: -0.3),
                      ),
                      Row(
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(color: AppColors.emerald, shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'Your notes, books & study pulse · online offline',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10.5, color: AppColors.emerald, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Tooltip(
                  message: 'Send a live test notification & surprise drop',
                  child: IconButton(
                    icon: const Icon(Icons.notifications_active_outlined, size: 19, color: AppColors.emerald),
                    onPressed: _isBusy
                        ? null
                        : () => _runQuickAction(
                              () => UpliteService.instance.triggerProactiveNudge(fireOsNotification: true),
                            ),
                  ),
                ),
                IconButton(
                  tooltip: 'Uplite Cadence & Quiet Hours',
                  icon: Icon(Icons.tune_rounded, size: 19, color: AppColors.textSecondary),
                  onPressed: _showSettingsSheet,
                ),
                const P2PSyncPill(),
              ],
            ),
          ),
          Divider(height: 1, color: AppColors.border),

          // Chat Canvas
          Expanded(
            child: messages.isEmpty
                ? Center(
                    child: Text(
                      'Tap "Surprise Me" below to wake Uplite up!',
                      style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                    ),
                  )
                : ListView.builder(
                    controller: _scrollCtrl,
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
                    itemCount: messages.length,
                    itemBuilder: (_, idx) {
                      final msg = messages[idx];
                      final showDatePill = idx == 0 ||
                          !_sameDay(messages[idx - 1].createdAt, msg.createdAt);
                      return Column(
                        children: [
                          if (showDatePill) _buildDateDivider(msg.createdAt),
                          _buildMessageBubble(msg),
                        ],
                      );
                    },
                  ),
          ),

          // Qlinker-style Pre-Buttons + Input Bar
          Container(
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
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _quickTrigger('Surprise Me', Icons.casino_rounded, AppColors.emerald, () {
                        _runQuickAction(() => UpliteService.instance.triggerProactiveNudge(fireOsNotification: false));
                      }),
                      _quickTrigger('3-Day Graph', Icons.auto_graph_rounded, AppColors.cyan, () {
                        _runQuickAction(() => UpliteService.instance.dropReadingGraph3d());
                      }),
                      _quickTrigger('Neglect Check', Icons.local_fire_department_rounded, AppColors.rose, () {
                        _runQuickAction(() => UpliteService.instance.dropNeglectCourseNudge());
                      }),
                      _quickTrigger('Random Book', Icons.menu_book_rounded, AppColors.amber, () {
                        _runQuickAction(() => UpliteService.instance.dropRandomUlwaziDoc());
                      }),
                      _quickTrigger('Random Note', Icons.edit_note_rounded, AppColors.okumPurpleLight, () {
                        _runQuickAction(() => UpliteService.instance.dropRandomNotakNote());
                      }),
                      _quickTrigger('Open Lists', Icons.checklist_rounded, AppColors.mint, () {
                        _runQuickAction(() => UpliteService.instance.dropUnfinishedList());
                      }),
                      _quickTrigger('Study Spark', Icons.auto_awesome_rounded, AppColors.indigo, () {
                        _runQuickAction(() => UpliteService.instance.dropStudySpark());
                      }),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          color: AppColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: AppColors.borderSubtle),
                        ),
                        child: TextField(
                          controller: _inputCtrl,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _sendText(),
                          style: TextStyle(fontSize: 13.5, color: AppColors.textPrimary),
                          decoration: InputDecoration(
                            hintText: 'Ask Uplite: "surprise", "graph", "scs 2210", "random book"...',
                            hintStyle: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            border: InputBorder.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: _isBusy ? null : _sendText,
                      style: IconButton.styleFrom(
                        backgroundColor: AppColors.emerald,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.all(11),
                      ),
                      icon: _isBusy
                          ? const SizedBox(
                              width: 17,
                              height: 17,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                            )
                          : const Icon(Icons.send_rounded, size: 19),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Widget _buildDateDivider(DateTime dt) {
    final now = DateTime.now();
    final label = _sameDay(dt, now)
        ? 'Today'
        : (_sameDay(dt, now.subtract(const Duration(days: 1)))
            ? 'Yesterday'
            : DateFormat('EEE, d MMM').format(dt));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated.withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.textMuted)),
      ),
    );
  }

  Widget _quickTrigger(String label, IconData icon, Color color, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        onTap: _isBusy ? null : onTap,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.13),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13.5, color: color),
              const SizedBox(width: 5),
              Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: color)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMessageBubble(UpliteMessage msg) {
    if (msg.isUser) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Flexible(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 460),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.emerald.withValues(alpha: 0.2),
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(16),
                    topRight: Radius.circular(4),
                    bottomLeft: Radius.circular(16),
                    bottomRight: Radius.circular(16),
                  ),
                  border: Border.all(color: AppColors.emerald.withValues(alpha: 0.45)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(msg.body, style: TextStyle(fontSize: 13, color: AppColors.textPrimary)),
                    const SizedBox(height: 3),
                    Text(DateFormat('HH:mm').format(msg.createdAt),
                        style: TextStyle(fontSize: 9.5, color: AppColors.textMuted)),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    final accent = _accentForKind(msg.kind);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 560),
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(4),
                  topRight: Radius.circular(18),
                  bottomLeft: Radius.circular(18),
                  bottomRight: Radius.circular(18),
                ),
                border: Border.all(color: accent.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(_iconForKind(msg.kind), size: 13.5, color: accent),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          msg.senderLabel,
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: accent),
                        ),
                      ),
                      Text(
                        DateFormat('HH:mm').format(msg.createdAt),
                        style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                  if (msg.title.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(
                      msg.title,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                    ),
                  ],
                  if (msg.body.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      msg.body,
                      style: TextStyle(fontSize: 12.5, height: 1.4, color: AppColors.textSecondary),
                    ),
                  ],

                  // Rich embedded card per signal type
                  if (msg.kind == UpliteMessageKind.readingGraph3d) ...[
                    const SizedBox(height: 10),
                    Uplite3DayGraphCard(payload: msg.payload),
                  ] else if (msg.kind == UpliteMessageKind.randomDoc) ...[
                    const SizedBox(height: 10),
                    _buildDocPreviewCard(msg, accent),
                  ] else if (msg.kind == UpliteMessageKind.unfinishedList) ...[
                    const SizedBox(height: 10),
                    _buildListProgressCard(msg, accent),
                  ] else if (msg.targetType.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: ElevatedButton.icon(
                        onPressed: () => _openTarget(msg),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accent.withValues(alpha: 0.18),
                          foregroundColor: accent,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        ),
                        icon: Icon(_ctaIcon(msg.targetType), size: 15),
                        label: Text(_ctaLabel(msg.targetType), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDocPreviewCard(UpliteMessage msg, Color accent) {
    final docTitle = (msg.payload['doc_title'] as String?) ?? msg.title;
    final category = (msg.payload['category'] as String?) ?? 'Books';
    final sizeLabel = (msg.payload['size_label'] as String?) ?? '';

    return InkWell(
      onTap: () => _openTarget(msg),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: accent.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            _UpliteDocThumbnail(docId: msg.targetId, accent: accent),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (msg.courseCode.isNotEmpty)
                    Text(msg.courseCode, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: accent)),
                  Text(
                    docTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '$category${sizeLabel.isNotEmpty ? " · $sizeLabel" : ""} · Tap to read →',
                    style: TextStyle(fontSize: 10.5, color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildListProgressCard(UpliteMessage msg, Color accent) {
    final title = (msg.payload['list_title'] as String?) ?? msg.title;
    final done = (msg.payload['done_items'] as num?)?.toInt() ?? 0;
    final total = (msg.payload['total_items'] as num?)?.toInt() ?? 1;
    final frac = total > 0 ? (done / total).clamp(0.0, 1.0) : 0.0;

    return InkWell(
      onTap: () => _openTarget(msg),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: accent.withValues(alpha: 0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(title, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                ),
                Text('$done/$total', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: accent)),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(
                value: frac,
                minHeight: 6,
                backgroundColor: AppColors.background,
                valueColor: AlwaysStoppedAnimation(accent),
              ),
            ),
            const SizedBox(height: 5),
            Text('Tap to open checklist →', style: TextStyle(fontSize: 10.5, color: AppColors.textMuted)),
          ],
        ),
      ),
    );
  }

  Color _accentForKind(UpliteMessageKind kind) {
    switch (kind) {
      case UpliteMessageKind.neglectCourse:
        return AppColors.rose;
      case UpliteMessageKind.randomDoc:
        return AppColors.amber;
      case UpliteMessageKind.unfinishedList:
        return AppColors.mint;
      case UpliteMessageKind.randomNote:
        return AppColors.okumPurpleLight;
      case UpliteMessageKind.readingGraph3d:
        return AppColors.cyan;
      case UpliteMessageKind.studySpark:
        return AppColors.indigo;
      default:
        return AppColors.emerald;
    }
  }

  IconData _iconForKind(UpliteMessageKind kind) {
    switch (kind) {
      case UpliteMessageKind.neglectCourse:
        return Icons.local_fire_department_rounded;
      case UpliteMessageKind.randomDoc:
        return Icons.menu_book_rounded;
      case UpliteMessageKind.unfinishedList:
        return Icons.checklist_rounded;
      case UpliteMessageKind.randomNote:
        return Icons.edit_note_rounded;
      case UpliteMessageKind.readingGraph3d:
        return Icons.auto_graph_rounded;
      default:
        return Icons.bolt_rounded;
    }
  }

  String _ctaLabel(String targetType) {
    switch (targetType) {
      case 'course':
        return 'Open Focus Room →';
      case 'note':
        return 'Open Note →';
      case 'document':
        return 'Read Book →';
      case 'task':
        return 'Open Task →';
      default:
        return 'Open →';
    }
  }

  IconData _ctaIcon(String targetType) {
    switch (targetType) {
      case 'course':
        return Icons.spa_rounded;
      case 'note':
        return Icons.edit_note_rounded;
      case 'document':
        return Icons.menu_book_rounded;
      default:
        return Icons.open_in_new_rounded;
    }
  }
}

class _UpliteDocThumbnail extends StatelessWidget {
  final String docId;
  final Color accent;

  const _UpliteDocThumbnail({required this.docId, required this.accent});

  Future<File?> _loadThumb() async {
    final DocumentModel? doc = await DatabaseHelper.instance.getDocumentById(docId);
    if (doc == null) return null;
    return await ThumbnailService.instance.getThumbnail(doc);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<File?>(
      future: _loadThumb(),
      builder: (_, snap) {
        final file = snap.data;
        if (file != null && file.existsSync()) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.file(file, width: 46, height: 60, fit: BoxFit.cover),
          );
        }
        return Container(
          width: 46,
          height: 60,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(Icons.picture_as_pdf_rounded, size: 22, color: accent),
        );
      },
    );
  }
}
