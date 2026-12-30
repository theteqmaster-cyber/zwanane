import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/database_helper.dart';
import '../../core/export/zwanane_pdf_generator.dart';
import '../../core/markdown/markdown_aware_text_controller.dart';
import '../../core/markdown/zwanane_markdown_helper.dart';
import '../../core/markdown/zwanane_markdown_view.dart';
import '../../core/models/course_model.dart';
import '../../core/models/document_model.dart';
import '../../core/models/focus_model.dart';
import '../../core/models/print_job_model.dart';
import '../../core/models/task_model.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/p2p/device_identity.dart';
import '../../core/p2p/sync_engine.dart';
import '../../core/theme/theme.dart';
import '../focus/focus_room_screen.dart';
import '../focus_room/course_focus_workspace_screen.dart';
import '../focus_room/focus_room_models.dart';
import '../focus_room/focus_room_service.dart';
import '../uplite/uplite_screen.dart';
import '../uplite/uplite_service.dart';
import '../fr/widgets/p2p_sync_pill.dart';
import '../linker/linker_bot_screen.dart';
import '../mshare/mshare_screen.dart';
import '../notak/notak_screen.dart';
import '../printing/printcraft_screen.dart';
import '../receipts/mreceipt_screen.dart';
import '../timio/analytics/timio_analytics_service.dart';
import '../timio/widgets/timio_mirror_strip.dart';
import '../ulwazi/academic_tracker/academic_tracker_screen.dart';
import '../ulwazi/ulwazi_screen.dart';
import 'okum_detail_screen.dart';
import 'widgets/dashboard_ulwazi_focus_view.dart';
import 'widgets/top_brief_drawer.dart';

enum OmnibarMode { task, list, note }

class OkumScreen extends StatefulWidget {
  final bool isAcademicMode;
  final void Function(int tabIndex)? onAcademicTabSelected;
  final ScrollController? scrollController;
  final Duration autoSwitchToUlwaziAfter;

  const OkumScreen({
    super.key,
    this.isAcademicMode = false,
    this.onAcademicTabSelected,
    this.scrollController,
    this.autoSwitchToUlwaziAfter = const Duration(minutes: 5),
  });

  static final ValueNotifier<String?> pendingTabRequest = ValueNotifier<String?>(null);

  /// Quick helper to extract genuine hashtags from text (ignoring Markdown headings, code blocks, and hex colors)
  static List<String> extractTags(String text) {
    return ZwananeMarkdownHelper.extractCleanHashtags(text);
  }

  @override
  State<OkumScreen> createState() => _OkumScreenState();
}

class _OkumScreenState extends State<OkumScreen> {
  final TextEditingController _omnibarController = TextEditingController();
  final MarkdownAwareTextController _noteBodyController =
      MarkdownAwareTextController(
    accentColor: AppColors.cyan,
    preserveLineHeight: false,
  );
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _omnibarFocusNode = FocusNode();
  final FocusNode _searchFocusNode = FocusNode();

  List<TaskModel> _items = [];
  bool _isLoading = true;

  // Filter state
  String _activeTab = 'All'; // 'All', 'Lists', 'Tasks', 'Done'
  String? _selectedTag;
  String _searchQuery = '';
  bool _isSearchExpanded = false;

  // Omnibar state
  OmnibarMode _omniMode = OmnibarMode.task;
  bool _isExpandedBody = false;
  bool _isExpandedListBuilder = false;
  ListCurrency _newListCurrency = ListCurrency.usd;
  final List<String> _pendingListItems = [];
  final TextEditingController _pendingItemInputController = TextEditingController();
  final FocusNode _pendingItemFocusNode = FocusNode();

  // Parsed metadata from omnibar
  List<String> _parsedTags = [];
  String _parsedPriority = 'medium';
  DateTime? _parsedDueDate;

  // Live Pulse Carousel state (isolated ValueNotifier avoids full-screen rebuilds)
  final ValueNotifier<int> _pulseIndexNotifier = ValueNotifier<int>(0);
  Timer? _pulseTimer;
  late final PageController _servicesPageController;
  int _mobileServicesPage = 0;
  String _pulseTasksText = 'Tasks to be done';
  String _pulseFrText = 'Uplite · Your notes & study pulse';
  String _pulseQprintText = 'Qprint jobs';
  String _pulseShoppingText = 'Shopping lists in Okum';

  // Landing Dashboard Notes <-> Ulwazi Focus switcher + 5-min auto-switch
  bool _showUlwaziFocusView = false;
  bool _userManuallySwitchedFeed = false;
  Timer? _ulwaziAutoSwitchTimer;
  List<FocusCourseBundle> _activeFocusBundles = const [];
  bool _loadingUlwaziFocus = true;

  @override
  void initState() {
    super.initState();
    _mobileServicesPage = widget.isAcademicMode ? 1 : 0;
    _servicesPageController = PageController(initialPage: _mobileServicesPage);
    _loadItems();
    if (!widget.isAcademicMode) {
      _loadActiveUlwaziFocus();
      if (widget.autoSwitchToUlwaziAfter > Duration.zero) {
        _ulwaziAutoSwitchTimer = Timer(
          widget.autoSwitchToUlwaziAfter,
          _onUlwaziAutoSwitchTimer,
        );
      }
    }
    SyncEngine.instance.remoteChangeVersion.addListener(_onRemoteSync);
    OkumScreen.pendingTabRequest.addListener(_onPendingTabRequest);
    _omnibarController.addListener(_onOmnibarChanged);
    _searchFocusNode.addListener(_onSearchFocusChanged);

    // Auto-cycle through the 4 live pulse cards every 6 seconds without full-screen setState
    _pulseTimer = Timer.periodic(const Duration(seconds: 6), (timer) {
      if (mounted) {
        _pulseIndexNotifier.value = (_pulseIndexNotifier.value + 1) % 4;
      }
    });
  }

  Future<void> _loadActiveUlwaziFocus() async {
    try {
      final snap = await FocusRoomService.loadLobbySnapshot();
      if (!mounted) return;
      setState(() {
        _activeFocusBundles = snap.bundles;
        _loadingUlwaziFocus = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingUlwaziFocus = false);
    }
  }

  void _onUlwaziAutoSwitchTimer() {
    if (!mounted ||
        _userManuallySwitchedFeed ||
        _showUlwaziFocusView ||
        widget.isAcademicMode) {
      return;
    }
    // Don't hijack the screen if the user is actively typing or filtering lists/tasks
    if (_activeTab != 'All' ||
        _selectedTag != null ||
        _searchQuery.trim().isNotEmpty ||
        _omnibarFocusNode.hasFocus ||
        _searchFocusNode.hasFocus) {
      return;
    }
    setState(() {
      _showUlwaziFocusView = true;
    });
  }

  void _setDashboardFeedMode(bool showUlwazi) {
    _ulwaziAutoSwitchTimer?.cancel();
    setState(() {
      _userManuallySwitchedFeed = true;
      _showUlwaziFocusView = showUlwazi;
    });
  }

  Future<void> _openUlwaziFocusBook(
    DocumentModel doc,
    CourseModel course,
    List<CourseModel> activeCourses,
  ) async {
    await DatabaseHelper.instance.recordStudySession(doc);
    TimioAnalyticsService.instance.logAppActivity(
      tool: 'ulwazi',
      action: 'dashboard_focus_open',
      courseCode: course.code,
      targetId: doc.id,
      targetTitle: doc.title,
    );
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CourseFocusWorkspaceScreen(
          initialCourse: course,
          activeCourses: activeCourses,
          initialDocument: doc,
        ),
      ),
    );
    if (mounted) {
      _loadActiveUlwaziFocus();
      _loadItems();
    }
  }

  Future<void> _openUlwaziFocusCourse(
    CourseModel course,
    List<CourseModel> activeCourses,
  ) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CourseFocusWorkspaceScreen(
          initialCourse: course,
          activeCourses: activeCourses,
        ),
      ),
    );
    if (mounted) {
      _loadActiveUlwaziFocus();
      _loadItems();
    }
  }

  void _onRemoteSync() {
    if (mounted) {
      _loadItems();
      if (!widget.isAcademicMode) {
        _loadActiveUlwaziFocus();
      }
    }
  }

  void _onPendingTabRequest() {
    final target = OkumScreen.pendingTabRequest.value;
    if (target == null) return;
    OkumScreen.pendingTabRequest.value = null;
    if (mounted && (_activeTab != target || _showUlwaziFocusView)) {
      setState(() {
        _activeTab = target;
        _showUlwaziFocusView = false;
      });
    }
  }

  void _onSearchFocusChanged() {
    final expanded = _searchFocusNode.hasFocus || _searchController.text.isNotEmpty;
    if (mounted && expanded != _isSearchExpanded) {
      setState(() {
        _isSearchExpanded = expanded;
      });
    }
  }

  @override
  void dispose() {
    _pulseTimer?.cancel();
    _ulwaziAutoSwitchTimer?.cancel();
    _pulseIndexNotifier.dispose();
    SyncEngine.instance.remoteChangeVersion.removeListener(_onRemoteSync);
    OkumScreen.pendingTabRequest.removeListener(_onPendingTabRequest);
    _servicesPageController.dispose();
    _searchFocusNode.removeListener(_onSearchFocusChanged);
    _searchFocusNode.dispose();
    _omnibarController.removeListener(_onOmnibarChanged);
    _omnibarController.dispose();
    _noteBodyController.dispose();
    _searchController.dispose();
    _omnibarFocusNode.dispose();
    _pendingItemInputController.dispose();
    _pendingItemFocusNode.dispose();
    super.dispose();
  }

  Future<void> _loadItems() async {
    try {
      final list = await DatabaseHelper.instance.getAllTasks();
      if (!mounted) return;
      // Sort strictly by date modified (updatedAt descending)
      list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      setState(() {
        _items = list;
        _isLoading = false;
      });
      _loadPulseData(preloadedTasks: list);
    } catch (e) {
      debugPrint('OkumScreen._loadItems warning: $e');
      if (mounted && _isLoading) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _loadPulseData({List<TaskModel>? preloadedTasks}) async {
    try {
      final allTasks = preloadedTasks ?? await DatabaseHelper.instance.getAllTasks();

      if (widget.isAcademicMode) {
        // 1. Pending Academic Tasks
        final pendingTasks = allTasks.where((t) => !t.isCompleted).length;
        final tasksText = '$pendingTasks academic ${pendingTasks == 1 ? "task" : "tasks"} to be done';

        // 2. Notak Notes Count
        final allNotes = await DatabaseHelper.instance.getAllNotes();
        final notesText = '${allNotes.length} ${allNotes.length == 1 ? "note" : "notes"} in Notak';

        // 3. Ulwazi Library Documents
        final allDocs = await DatabaseHelper.instance.getAllDocuments();
        final ulwaziText = '${allDocs.length} ${allDocs.length == 1 ? "paper" : "papers"} in Ulwazi';

        // 4. Focus Room
        const focusText = 'Focus Room: Quiet Active Workspace';

        if (mounted) {
          setState(() {
            _pulseTasksText = tasksText;
            _pulseFrText = notesText;
            _pulseQprintText = ulwaziText;
            _pulseShoppingText = focusText;
          });
        }
        return;
      }

      // 1. Pending Tasks
      final pendingTasks = allTasks.where((t) => !t.isCompleted && !t.isList).length;
      final tasksText = '$pendingTasks ${pendingTasks == 1 ? "task" : "tasks"} to be done';

      // 2. Uplite Proactive Study Inbox
      final unreadUplite = UpliteService.instance.unreadCount;
      final latestUplite = UpliteService.instance.latestIncoming;
      final frText = unreadUplite > 0
          ? 'Uplite ($unreadUplite new): ${latestUplite?.title ?? "Check your study drop"}'
          : (latestUplite != null
              ? 'Uplite: ${latestUplite.title.isNotEmpty ? latestUplite.title : latestUplite.body}'
              : 'Uplite: Random books, notes & 3-day graph');

      // 3. Qprint jobs today
      String qprintText = '0 jobs today, keep it up';
      final allJobs = await DatabaseHelper.instance.getAllPrintJobs();
      final now = DateTime.now();
      final todayJobs = allJobs.where((j) =>
        j.createdAt.year == now.year &&
        j.createdAt.month == now.month &&
        j.createdAt.day == now.day &&
        j.status != PrintJobStatus.cancelled
      ).length;
      qprintText = '$todayJobs ${todayJobs == 1 ? "job" : "jobs"} today, keep it up';

      // 4. Shopping Lists
      final shoppingLists = allTasks.where((t) => t.isList).toList();
      final activeLists = shoppingLists.where((t) => !t.isCompleted).length;
      final totalPendingItems = shoppingLists.fold<int>(
        0,
        (sum, t) => sum + (t.checklistItems.length - t.completedChecklistCount),
      );
      final shoppingText = activeLists == 0
          ? 'Shopping Lists: 0 active'
          : '$activeLists ${activeLists == 1 ? "shopping list" : "shopping lists"} ($totalPendingItems items)';

      if (mounted) {
        setState(() {
          _pulseTasksText = tasksText;
          _pulseFrText = frText;
          _pulseQprintText = qprintText;
          _pulseShoppingText = shoppingText;
        });
      }
    } catch (_) {}
  }

  Future<void> _exportTaskPdf(TaskModel item) async {
    final bytes = ZwananePdfGenerator.generateTaskOrListPdf(item);
    if (!mounted) return;
    await ZwananePdfGenerator.exportAndPresentSheet(
      context: context,
      pdfBytes: bytes,
      rawTitle: item.title,
      documentKind: item.isList
          ? 'Shopping List'
          : (item.isQuickNote ? 'Quick Note' : 'Okum Task'),
    );
  }

  void _openDetailScreen(TaskModel task) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => OkumDetailScreen(taskId: task.id)),
    ).then((_) {
      if (mounted) _loadItems();
    });
  }

  void _openGnreRoom(TaskModel task) {
    final focusTask = FocusTask(
      id: task.id,
      title: task.title,
      docContent: task.docContent,
      satisfactionPercent: task.satisfactionPercent,
      status: task.isCompleted ? 'completed' : 'in_progress',
      createdAt: task.createdAt,
      updatedAt: task.updatedAt,
    );

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => FocusRoomScreen(
          task: focusTask,
          onTaskUpdated: () {
            SyncEngine.instance.triggerQuickSync();
            _loadItems();
          },
        ),
      ),
    );
  }

  void _onOmnibarChanged() {
    final text = _omnibarController.text;
    final lower = text.toLowerCase();

    // 1. Parse Tags (#tag)
    final tags = OkumScreen.extractTags(text);

    // 2. Parse Priority (!high, !urgent, #urgent, !med, !low)
    String priority = 'medium';
    if (lower.contains('!high') || lower.contains('!urgent') || tags.contains('urgent') || tags.contains('high')) {
      priority = 'high';
    } else if (lower.contains('!low') || tags.contains('low')) {
      priority = 'low';
    } else if (lower.contains('!med') || lower.contains('!medium')) {
      priority = 'medium';
    }

    // 3. Parse Due Date (today, tomorrow, next week)
    DateTime? dueDate;
    final now = DateTime.now();
    if (lower.contains('tomorrow')) {
      dueDate = DateTime(now.year, now.month, now.day + 1, 18, 0);
    } else if (lower.contains('today') || lower.contains('tonight')) {
      dueDate = DateTime(now.year, now.month, now.day, 21, 0);
    } else if (lower.contains('next week')) {
      dueDate = DateTime(now.year, now.month, now.day + 7, 12, 0);
    }

    // Skip full-screen rebuilds on keystrokes when parsed metadata hasn't changed
    if (listEquals(_parsedTags, tags) &&
        _parsedPriority == priority &&
        _parsedDueDate == dueDate) {
      return;
    }

    setState(() {
      _parsedTags = tags;
      _parsedPriority = priority;
      _parsedDueDate = dueDate;
    });
  }

  Future<void> _saveAndSyncTask(TaskModel task) async {
    final deviceId = DeviceIdentity.instance.deviceId;
    await DatabaseHelper.instance.upsertTask(task, deviceId);
    SyncEngine.instance.triggerQuickSync();
    await _loadItems();
  }

  // Filtered items ordered by modified date
  List<TaskModel> get _filteredItems {
    return _items.where((item) {
      final isList = item.isList;
      final isTask = !item.isQuickNote && !isList;

      if (_activeTab == 'Lists' && !isList) return false;
      if (_activeTab == 'Tasks' && (!isTask || item.isCompleted)) return false;
      if (_activeTab == 'Done') {
        if (isList) {
          final isDone = item.isListClosed ||
              (item.checklistItems.isNotEmpty &&
                  item.completedChecklistCount == item.checklistItems.length);
          if (!isDone) return false;
        } else {
          if (!item.isCompleted) return false;
        }
      }

      // Tag filter
      if (_selectedTag != null) {
        final text = '${item.title} ${item.description}'.toLowerCase();
        if (!text.contains('#$_selectedTag')) return false;
      }

      // Search query
      final q = _searchQuery.trim().toLowerCase();
      if (q.isNotEmpty) {
        final title = item.title.toLowerCase();
        final desc = item.description.toLowerCase();
        final listContent = item.checklistItems.map((c) => c.title.toLowerCase()).join(' ');
        if (!title.contains(q) && !desc.contains(q) && !listContent.contains(q)) return false;
      }

      return true;
    }).toList();
  }

  // Save from Omnibar
  Future<void> _captureFromOmnibar() async {
    final rawText = _omnibarController.text.trim();
    final bodyText = _noteBodyController.text.trim();

    if (rawText.isEmpty && bodyText.isEmpty && _pendingListItems.isEmpty) return;

    final deviceId = DeviceIdentity.instance.deviceId;
    final now = DateTime.now();

    String title;
    if (_omniMode == OmnibarMode.list) {
      title = rawText.isNotEmpty ? rawText : 'Shopping List';
    } else {
      title = rawText.isNotEmpty ? rawText : (bodyText.length > 40 ? '${bodyText.substring(0, 40)}...' : bodyText);
    }

    final bool isQuick = _omniMode == OmnibarMode.note;
    final String priority = _omniMode == OmnibarMode.list ? 'list' : _parsedPriority;

    String docContent = '';
    if (_omniMode == OmnibarMode.list) {
      final items = _pendingListItems
          .map((text) => ChecklistItem(id: const Uuid().v4(), title: text))
          .toList();
      docContent = TaskModel.encodeShoppingListData(
        ShoppingListData(
          items: items,
          currencyCode: _newListCurrency.code,
        ),
      );
    }

    final task = TaskModel(
      id: const Uuid().v4(),
      title: title,
      description: bodyText,
      docContent: docContent,
      isCompleted: false,
      isQuickNote: isQuick,
      priority: priority,
      dueDate: _parsedDueDate,
      createdAt: now,
      updatedAt: now,
    );

    await DatabaseHelper.instance.upsertTask(task, deviceId);
    SyncEngine.instance.triggerQuickSync();

    _omnibarController.clear();
    _noteBodyController.clear();
    _pendingItemInputController.clear();
    setState(() {
      _pendingListItems.clear();
      _isExpandedBody = false;
      _isExpandedListBuilder = false;
    });

    _loadItems();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(
                _omniMode == OmnibarMode.list
                    ? Icons.shopping_bag_outlined
                    : _omniMode == OmnibarMode.task
                        ? Icons.check_circle_outline
                        : Icons.note_alt_outlined,
                color: Colors.white,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Saved "${task.title.length > 28 ? '${task.title.substring(0, 28)}...' : task.title}"',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          backgroundColor: AppColors.okumPurple,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  // Toggle task completion
  Future<void> _toggleTaskCompletion(TaskModel task) async {
    final updated = task.copyWith(
      isCompleted: !task.isCompleted,
      updatedAt: DateTime.now(),
    );
    await _saveAndSyncTask(updated);
  }

  // Delete task
  Future<void> _deleteItem(String id) async {
    final deviceId = DeviceIdentity.instance.deviceId;
    await DatabaseHelper.instance.softDeleteTask(id, deviceId);
    SyncEngine.instance.triggerQuickSync();
    await _loadItems();
  }

  // Edit dialog
  void _showEditDialog(TaskModel item) {
    final titleController = TextEditingController(text: item.title);
    final descController = TextEditingController(text: item.description);
    String priority = item.priority;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: AppColors.border),
          ),
          title: const Row(
            children: [
              Icon(Icons.edit_note, color: AppColors.okumPurpleLight),
              SizedBox(width: 8),
              Text('Edit Item', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: titleController,
                  style: TextStyle(color: AppColors.textPrimary),
                  decoration: InputDecoration(
                    labelText: 'Title',
                    labelStyle: TextStyle(color: AppColors.textMuted),
                    filled: true,
                    fillColor: AppColors.surfaceElevated,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: AppColors.border),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descController,
                  maxLines: 4,
                  style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'Description / Notes',
                    labelStyle: TextStyle(color: AppColors.textMuted),
                    filled: true,
                    fillColor: AppColors.surfaceElevated,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: AppColors.border),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text('Priority / Type: ', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                    const SizedBox(width: 8),
                    DropdownButton<String>(
                      value: ['high', 'medium', 'low', 'list'].contains(priority) ? priority : 'medium',
                      dropdownColor: AppColors.surface,
                      underline: const SizedBox(),
                      style: TextStyle(color: AppColors.textPrimary, fontSize: 12, fontWeight: FontWeight.w600),
                      items: const [
                        DropdownMenuItem(value: 'high', child: Text('🔴 High')),
                        DropdownMenuItem(value: 'medium', child: Text('🟡 Medium')),
                        DropdownMenuItem(value: 'low', child: Text('🔵 Low')),
                        DropdownMenuItem(value: 'list', child: Text('🛒 List')),
                      ],
                      onChanged: (val) {
                        if (val != null) setDialogState(() => priority = val);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancel', style: TextStyle(color: AppColors.textMuted)),
            ),
            ElevatedButton(
              onPressed: () async {
                final updated = item.copyWith(
                  title: titleController.text.trim(),
                  description: descController.text.trim(),
                  priority: priority,
                  updatedAt: DateTime.now(),
                );
                if (ctx.mounted) Navigator.pop(ctx);
                await _saveAndSyncTask(updated);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.okumPurple,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text('Save Changes', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }


  String _formatModifiedDate(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24 && dt.day == now.day) {
      return 'Today, ${DateFormat('h:mm a').format(dt)}';
    }
    if (diff.inDays == 1 || (diff.inHours < 48 && dt.day == now.day - 1)) {
      return 'Yesterday, ${DateFormat('h:mm a').format(dt)}';
    }
    return DateFormat('MMM d, yyyy • h:mm a').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Zero-resource Ambient Pastel Radial Glows over startup wallpaper
          Positioned(
            top: -80,
            left: -60,
            child: Container(
              width: 360,
              height: 360,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    AppColors.okumPurple.withValues(alpha: 0.14),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: 40,
            right: -60,
            child: Container(
              width: 380,
              height: 380,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    AppColors.cyan.withValues(alpha: 0.10),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            bottom: 40,
            left: 60,
            child: Container(
              width: 360,
              height: 360,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    AppColors.mint.withValues(alpha: 0.08),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),

          // 2. Foreground Content in centered canvas
          SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: CustomScrollView(
                  controller: widget.scrollController,
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  slivers: [
                    // Top Header Pill: Unified Search + Filter Tabs (Frosted Glass)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                        child: _buildTopUnifiedBar(),
                      ),
                    ),

                    // Collapsible Morning Press & Quiet Check-In Doorway Drawer
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: TopBriefDrawer(
                          onOpenNotes: () {
                            if (widget.onAcademicTabSelected != null) {
                              widget.onAcademicTabSelected!(1);
                            } else {
                              AppNavigation.toNust(context, subTab: 1);
                            }
                          },
                          onOpenLibrary: () {
                            if (widget.onAcademicTabSelected != null) {
                              widget.onAcademicTabSelected!(2);
                            } else {
                              AppNavigation.toNust(context, subTab: 2);
                            }
                          },
                          onOpenQuickQuiz: () {
                            if (widget.onAcademicTabSelected != null) {
                              widget.onAcademicTabSelected!(3);
                            } else {
                              AppNavigation.toNust(context, subTab: 3);
                            }
                          },
                          onOpenStudyTracker: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const AcademicTrackerScreen(),
                              ),
                            );
                          },
                          onOpenFocusRoom: () => AppNavigation.toFocusRoom(context),
                        ),
                      ),
                    ),

                    // Standard Timio 48h Ambient Mirror Strip (directly below Morning Press)
                    if (!widget.isAcademicMode)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                          child: TimioMirrorStrip(),
                        ),
                      ),

                    // Okum Dashboard Navigation: 2x3 Services Grid + Live Pulse Carousel
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        child: Column(
                          children: [
                            _buildServicesGrid(),
                            const SizedBox(height: 14),
                            _buildPulseCarousel(),
                          ],
                        ),
                      ),
                    ),

                    // Centered Mode Selector Pills: [Task] [Idea] [Quick note]
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 10, bottom: 8),
                        child: _buildModeSelector(),
                      ),
                    ),

                    // Inviting Spacious Omnibar Card (Frosted Glass)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                        child: _buildSpaciousOmnibar(),
                      ),
                    ),

                    // Section Header: Smooth Notes <-> Ulwazi Focus Switcher
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 22, 18, 12),
                        child: _buildDashboardFeedHeader(),
                      ),
                    ),

                    // Smoothly Animated Switcher: Recent Notes & Tasks <-> Mini Ulwazi Focus Bookshelf
                    SliverToBoxAdapter(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 360),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        layoutBuilder: (currentChild, previousChildren) {
                          return Stack(
                            alignment: Alignment.topCenter,
                            children: [
                              ...previousChildren,
                              ?currentChild,
                            ],
                          );
                        },
                        transitionBuilder: (child, animation) {
                          final slide = Tween<Offset>(
                            begin: const Offset(0, 0.025),
                            end: Offset.zero,
                          ).animate(animation);
                          return FadeTransition(
                            opacity: animation,
                            child: SlideTransition(
                              position: slide,
                              child: child,
                            ),
                          );
                        },
                        child: _showUlwaziFocusView
                            ? DashboardUlwaziFocusView(
                                key: const ValueKey('dash_feed_ulwazi'),
                                activeBundles: _activeFocusBundles,
                                isLoading: _loadingUlwaziFocus,
                                searchQuery: _searchQuery,
                                onOpenBook: _openUlwaziFocusBook,
                                onOpenCourse: _openUlwaziFocusCourse,
                              )
                            : _buildRecordedNotesBoxList(),
                      ),
                    ),

                    // Bottom padding
                    const SliverToBoxAdapter(
                      child: SizedBox(height: 40),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // =================== 1. UNIFIED TOP BAR (Expanding Frosted Glass) ===================
  Widget _buildTopUnifiedBar() {
    final tabs = ['All', 'Lists', 'Tasks', 'Done'];

    return FrostedGlass(
      borderRadius: BorderRadius.circular(26),
      blur: 16,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Row(
        children: [
          // Search input - expands across full width when tapped/focused or typing
          Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutCubic,
              height: 38,
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(19),
                border: Border.all(
                  color: _isSearchExpanded
                      ? AppColors.okumPurple.withValues(alpha: 0.6)
                      : AppColors.borderSubtle,
                  width: _isSearchExpanded ? 1.4 : 1.0,
                ),
              ),
              child: TextField(
                controller: _searchController,
                focusNode: _searchFocusNode,
                onTap: () {
                  if (!_isSearchExpanded) {
                    setState(() => _isSearchExpanded = true);
                  }
                },
                onChanged: (val) => setState(() => _searchQuery = val),
                style: TextStyle(fontSize: 13, color: AppColors.textPrimary),
                decoration: InputDecoration(
                  hintText: widget.isAcademicMode
                      ? 'Search academic notes, tasks, or courses...'
                      : 'Search notes, lists, or tags...',
                  hintStyle: TextStyle(fontSize: 12, color: AppColors.textMuted),
                  prefixIcon: _isSearchExpanded
                      ? IconButton(
                          icon: const Icon(Icons.arrow_back_rounded, size: 18, color: AppColors.okumPurple),
                          tooltip: 'Collapse search',
                          onPressed: () {
                            _searchFocusNode.unfocus();
                            _searchController.clear();
                            setState(() {
                              _searchQuery = '';
                              _isSearchExpanded = false;
                            });
                          },
                        )
                      : Icon(Icons.search, size: 18, color: AppColors.textMuted),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: Icon(Icons.clear, size: 16, color: AppColors.textMuted),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  contentPadding: const EdgeInsets.symmetric(vertical: 8),
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
              ),
            ),
          ),

          // Filter Pills: Smoothly hide when search expands, giving full space on mobile
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeInOutCubic,
            child: _isSearchExpanded
                ? const SizedBox.shrink()
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(width: 8),
                      for (final tab in tabs)
                        Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: InkWell(
                            onTap: () => setState(() {
                              _activeTab = tab;
                              if (tab != 'All' && _showUlwaziFocusView) {
                                _showUlwaziFocusView = false;
                                _userManuallySwitchedFeed = true;
                              }
                            }),
                            borderRadius: BorderRadius.circular(16),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                              decoration: BoxDecoration(
                                color: _activeTab == tab
                                    ? AppColors.okumPurple
                                    : AppColors.surfaceElevated.withValues(alpha: 0.75),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: _activeTab == tab ? AppColors.okumPurpleLight : AppColors.borderSubtle,
                                ),
                                boxShadow: _activeTab == tab
                                    ? [
                                        BoxShadow(
                                          color: AppColors.okumPurple.withValues(alpha: 0.25),
                                          blurRadius: 8,
                                          offset: const Offset(0, 2),
                                        ),
                                      ]
                                    : null,
                              ),
                              child: Text(
                                tab,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: _activeTab == tab ? FontWeight.bold : FontWeight.w500,
                                  color: _activeTab == tab ? Colors.white : AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
          if (!widget.isAcademicMode) ...[
            const SizedBox(width: 8),
            const P2PSyncPill(),
          ],
        ],
      ),
    );
  }

  // =================== 2. UNIFIED SERVICES DOCK (2-Row Desktop / Swipeable Mobile) ===================
  List<_ServiceItem> get _generalServiceItems => [
        _ServiceItem(
          title: 'Uplite',
          icon: Icons.bolt_rounded,
          color: AppColors.emerald,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const UpliteScreen()),
          ),
        ),
        _ServiceItem(
          title: 'Qprint',
          icon: Icons.print_rounded,
          color: AppColors.cyan,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const PrintCraftScreen()),
          ),
        ),
        _ServiceItem(
          title: 'MShare Radar',
          icon: Icons.share_rounded,
          color: AppColors.okumPurple,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const MShareScreen()),
          ),
        ),
        _ServiceItem(
          title: 'mReceipt',
          icon: Icons.receipt_long_rounded,
          color: AppColors.amber,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const MReceiptScreen()),
          ),
        ),
      ];

  List<_ServiceItem> get _academicServiceItems => [
        _ServiceItem(
          title: 'Notak Notes',
          icon: Icons.edit_note_rounded,
          color: AppColors.indigo,
          onTap: () {
            if (widget.onAcademicTabSelected != null) {
              widget.onAcademicTabSelected!(1);
            } else {
              AppNavigation.toNust(context, subTab: 1);
            }
          },
        ),
        _ServiceItem(
          title: 'Ulwazi Library',
          icon: Icons.local_library_rounded,
          color: AppColors.cyan,
          onTap: () {
            if (widget.onAcademicTabSelected != null) {
              widget.onAcademicTabSelected!(2);
            } else {
              AppNavigation.toNust(context, subTab: 2);
            }
          },
        ),
        _ServiceItem(
          title: 'Focus',
          icon: Icons.spa_rounded,
          color: AppColors.mint,
          onTap: () => AppNavigation.toFocusRoom(context),
        ),
        _ServiceItem(
          title: 'All Courses',
          icon: Icons.school_rounded,
          color: AppColors.amber,
          onTap: () {
            if (widget.onAcademicTabSelected != null) {
              widget.onAcademicTabSelected!(4);
            } else {
              AppNavigation.toNust(context, subTab: 4);
            }
          },
        ),
        _ServiceItem(
          title: 'Study & Lecture Tracker',
          icon: Icons.insights_rounded,
          color: AppColors.mint,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const AcademicTrackerScreen()),
          ),
        ),
        _ServiceItem(
          title: 'Academic Lists & Tasks',
          icon: Icons.checklist_rounded,
          color: AppColors.okumPurple,
          onTap: () {
            setState(() => _activeTab = 'Lists');
          },
        ),
      ];

  Widget _buildServicesGrid() {
    final general = _generalServiceItems;
    final academic = _academicServiceItems;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWideUnified = constraints.maxWidth >= 520;
        if (isWideUnified) {
          // Desktop / Wide: Unified 2-Row Service Dock (Row 1 = General, Row 2 = NUST Academics)
          final row1 = widget.isAcademicMode ? academic : general;
          final row2 = widget.isAcademicMode ? general : academic;
          return Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (int i = 0; i < row1.length; i++) ...[
                    if (i > 0) const SizedBox(width: 14),
                    _buildServiceIconTile(row1[i]),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (int i = 0; i < row2.length; i++) ...[
                    if (i > 0) const SizedBox(width: 14),
                    _buildServiceIconTile(row2[i]),
                  ],
                ],
              ),
            ],
          );
        }

        // Smaller Screens / Mobile: Retain compact format with Swipe Left/Right PageView
        return Column(
          children: [
            SizedBox(
              height: 136,
              width: 340,
              child: PageView(
                controller: _servicesPageController,
                onPageChanged: (idx) {
                  setState(() => _mobileServicesPage = idx);
                },
                children: [
                  _buildCompactServicePage(general),
                  _buildCompactServicePage(academic),
                ],
              ),
            ),
            const SizedBox(height: 8),
            // Low-friction swipe indicator pills
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                GestureDetector(
                  onTap: () {
                    _servicesPageController.animateToPage(
                      0,
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                    );
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: _mobileServicesPage == 0
                          ? AppColors.mint.withValues(alpha: 0.16)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'General',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: _mobileServicesPage == 0
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: _mobileServicesPage == 0
                            ? AppColors.mint
                            : AppColors.textMuted,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text('•', style: TextStyle(fontSize: 10, color: AppColors.textMuted)),
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: () {
                    _servicesPageController.animateToPage(
                      1,
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                    );
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: _mobileServicesPage == 1
                          ? AppColors.okumPurple.withValues(alpha: 0.16)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'NUST Academics',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: _mobileServicesPage == 1
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: _mobileServicesPage == 1
                            ? AppColors.okumPurple
                            : AppColors.textMuted,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildCompactServicePage(List<_ServiceItem> services) {
    if (services.length <= 3) {
      return Center(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (int i = 0; i < services.length; i++) ...[
              if (i > 0) const SizedBox(width: 20),
              _buildServiceIconTile(services[i]),
            ],
          ],
        ),
      );
    }
    final topCount = (services.length / 2).ceil();
    final row1 = services.sublist(0, topCount);
    final row2 = services.sublist(topCount);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (int i = 0; i < row1.length; i++) ...[
              if (i > 0) const SizedBox(width: 20),
              _buildServiceIconTile(row1[i]),
            ],
          ],
        ),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (int i = 0; i < row2.length; i++) ...[
              if (i > 0) const SizedBox(width: 20),
              _buildServiceIconTile(row2[i]),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildServiceIconTile(_ServiceItem item) {
    return Tooltip(
      message: item.title,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: item.onTap,
          borderRadius: BorderRadius.circular(16),
          child: FrostedGlass(
            useBlur: false,
            borderRadius: BorderRadius.circular(16),
            color: item.color.withValues(alpha: 0.10),
            border: Border.all(
              color: item.color.withValues(alpha: 0.35),
              width: 1.2,
            ),
            padding: const EdgeInsets.all(14),
            child: Icon(
              item.icon,
              size: 26,
              color: item.color,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPulseCarousel() {
    return ValueListenableBuilder<int>(
      valueListenable: _pulseIndexNotifier,
      builder: (context, pulseIndex, _) {
        IconData icon;
        Color color;
        String text;
        VoidCallback onTap;

        if (widget.isAcademicMode) {
          switch (pulseIndex) {
            case 0:
              icon = Icons.check_circle_outline_rounded;
              color = AppColors.mint;
              text = _pulseTasksText;
              onTap = () {
                setState(() => _activeTab = 'Tasks');
              };
              break;
            case 1:
              icon = Icons.edit_note_rounded;
              color = AppColors.indigo;
              text = _pulseFrText;
              onTap = () {
                if (widget.onAcademicTabSelected != null) {
                  widget.onAcademicTabSelected!(1);
                } else {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const NotakScreen()),
                  );
                }
              };
              break;
            case 2:
              icon = Icons.local_library_rounded;
              color = AppColors.cyan;
              text = _pulseQprintText;
              onTap = () {
                if (widget.onAcademicTabSelected != null) {
                  widget.onAcademicTabSelected!(2);
                } else {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const UlwaziScreen()),
                  );
                }
              };
              break;
            case 3:
            default:
              icon = Icons.spa_rounded;
              color = AppColors.mint;
              text = _pulseShoppingText;
              onTap = () => AppNavigation.toFocusRoom(context);
              break;
          }
        } else {
          switch (pulseIndex) {
            case 0:
              icon = Icons.check_circle_outline_rounded;
              color = AppColors.mint;
              text = _pulseTasksText;
              onTap = () {
                setState(() => _activeTab = 'Tasks');
              };
              break;
            case 1:
              icon = Icons.bolt_rounded;
              color = AppColors.emerald;
              text = _pulseFrText;
              onTap = () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const UpliteScreen()),
              );
              break;
            case 2:
              icon = Icons.print_rounded;
              color = AppColors.cyan;
              text = _pulseQprintText;
              onTap = () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const PrintCraftScreen()),
              );
              break;
            case 3:
            default:
              icon = Icons.shopping_cart_outlined;
              color = AppColors.gold;
              text = _pulseShoppingText;
              onTap = () {
                setState(() => _activeTab = 'Lists');
              };
              break;
          }
        }

        return Column(
          children: [
            // Live Pulse Pill
            InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(22),
              child: FrostedGlass(
                useBlur: false,
                borderRadius: BorderRadius.circular(22),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                color: AppColors.surfaceElevated.withValues(alpha: 0.72),
                border: Border.all(color: color.withValues(alpha: 0.35)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(icon, size: 15, color: color),
                    const SizedBox(width: 8),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 280),
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, 0.2),
                            end: Offset.zero,
                          ).animate(anim),
                          child: child,
                        ),
                      ),
                      child: Text(
                        text,
                        key: ValueKey<String>('${widget.isAcademicMode ? "acad" : "gen"}_$pulseIndex'),
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: 10,
                      color: AppColors.textMuted,
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 8),

            // 4 Indicator Dots
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(4, (index) {
                final isSelected = pulseIndex == index;
                return GestureDetector(
                  onTap: () {
                    _pulseIndexNotifier.value = index;
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: isSelected ? 16 : 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: isSelected ? AppColors.okumPurple : AppColors.border,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                );
              }),
            ),
          ],
        );
      },
    );
  }

  // =================== 3. CENTERED MODE SELECTORS (Icon-only, Spacious) ===================
  Widget _buildModeSelector() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _buildModePill(
          mode: OmnibarMode.task,
          icon: Icons.check_circle_outline_rounded,
          tooltip: 'Task',
          color: AppColors.mint,
        ),
        const SizedBox(width: 10),
        _buildModePill(
          mode: OmnibarMode.list,
          icon: Icons.shopping_cart_outlined,
          tooltip: 'Shopping List',
          color: AppColors.gold,
        ),
        const SizedBox(width: 10),
        _buildModePill(
          mode: OmnibarMode.note,
          icon: Icons.sticky_note_2_outlined,
          tooltip: 'Quick note',
          color: AppColors.cyan,
        ),
        const SizedBox(width: 10),
        // 4th Button: Ulwazi / NUST Academics (toggles mobile swipe page or navigates to NUST Hub)
        if (!widget.isAcademicMode)
          _buildNavActionPill(
            icon: _mobileServicesPage == 1 ? Icons.apps_rounded : Icons.school_rounded,
            tooltip: _mobileServicesPage == 1 ? 'General Services' : 'Ulwazi - NUST Academics',
            color: AppColors.okumPurple,
            onTap: () {
              if (_servicesPageController.hasClients) {
                final next = _mobileServicesPage == 0 ? 1 : 0;
                _servicesPageController.animateToPage(
                  next,
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                );
              } else {
                AppNavigation.toNust(context);
              }
            },
          )
        else
          _buildNavActionPill(
            icon: Icons.home_rounded,
            tooltip: 'Home Dashboard',
            color: AppColors.mint,
            onTap: () => AppNavigation.toHome(context),
          ),
        const SizedBox(width: 10),
        _buildNavActionPill(
          icon: Icons.smart_toy_outlined,
          tooltip: 'Quick Linker Bot',
          color: AppColors.okumPurple,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const LinkerBotScreen()),
          ),
        ),
      ],
    );
  }

  Widget _buildModePill({
    required OmnibarMode mode,
    required IconData icon,
    required String tooltip,
    required Color color,
  }) {
    final isSelected = _omniMode == mode;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => setState(() => _omniMode = mode),
          borderRadius: BorderRadius.circular(16),
          child: FrostedGlass(
            useBlur: false,
            borderRadius: BorderRadius.circular(16),
            color: isSelected
                ? color.withValues(alpha: 0.20)
                : AppColors.surfaceElevated.withValues(alpha: 0.65),
            border: Border.all(
              color: isSelected ? color : AppColors.border,
              width: isSelected ? 1.5 : 1,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Icon(
              icon,
              size: 19,
              color: isSelected ? color : AppColors.textMuted,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNavActionPill({
    required IconData icon,
    required String tooltip,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: FrostedGlass(
            useBlur: false,
            borderRadius: BorderRadius.circular(16),
            color: AppColors.surfaceElevated.withValues(alpha: 0.65),
            border: Border.all(
              color: color.withValues(alpha: 0.4),
              width: 1.2,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Icon(
              icon,
              size: 19,
              color: color,
            ),
          ),
        ),
      ),
    );
  }

  // =================== 4. SPACIOUS HERO OMNIBAR (Frosted Glass) ===================
  Widget _buildSpaciousOmnibar() {
    final isNote = _omniMode == OmnibarMode.note;
    final isList = _omniMode == OmnibarMode.list;

    return FrostedGlass(
      borderRadius: BorderRadius.circular(22),
      blur: 20,
      color: AppColors.surfaceElevated.withValues(alpha: 0.70),
      border: Border.all(
        color: _omnibarFocusNode.hasFocus ? AppColors.okumPurpleLight : AppColors.border,
        width: 1.2,
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x33000000),
          blurRadius: 20,
          offset: Offset(0, 8),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                Icon(
                  isList
                      ? Icons.shopping_cart_rounded
                      : isNote
                          ? Icons.edit_note
                          : Icons.add_task,
                  color: isList
                      ? AppColors.gold
                      : isNote
                          ? AppColors.cyan
                          : AppColors.mint,
                  size: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _omnibarController,
                    focusNode: _omnibarFocusNode,
                    onSubmitted: (_) => _captureFromOmnibar(),
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.textPrimary),
                    decoration: InputDecoration(
                      hintText: isList
                          ? 'Create shopping or to-do list... 🛒'
                          : isNote
                              ? 'Write quick note or thought... ✏️'
                              : 'Capture task... try "Review protocol tomorrow #dev !high" ✏️',
                      hintStyle: TextStyle(color: AppColors.textMuted, fontSize: 13),
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: isList
                      ? (_isExpandedListBuilder ? 'Collapse item builder' : 'Add items to list')
                      : (_isExpandedBody ? 'Collapse details' : 'Add multi-line details'),
                  icon: Icon(
                    isList
                        ? (_isExpandedListBuilder ? Icons.playlist_add_check_rounded : Icons.playlist_add_rounded)
                        : (_isExpandedBody ? Icons.unfold_less : Icons.unfold_more),
                    size: 19,
                    color: isList
                        ? (_isExpandedListBuilder ? AppColors.gold : AppColors.textMuted)
                        : (_isExpandedBody ? AppColors.okumPurpleLight : AppColors.textMuted),
                  ),
                  onPressed: () {
                    setState(() {
                      if (isList) {
                        _isExpandedListBuilder = !_isExpandedListBuilder;
                      } else {
                        _isExpandedBody = !_isExpandedBody;
                      }
                    });
                  },
                ),
                const SizedBox(width: 4),
                // Capture button
                InkWell(
                  onTap: _captureFromOmnibar,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: isList
                            ? [const Color(0xFFD97706), AppColors.gold]
                            : [AppColors.okumPurple, AppColors.okumPurpleLight],
                      ),
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: (isList ? AppColors.gold : AppColors.okumPurple).withValues(alpha: 0.35),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(isList ? Icons.add_shopping_cart_rounded : Icons.arrow_upward, size: 15, color: Colors.white),
                        const SizedBox(width: 4),
                        Text(
                          isList ? 'Save List' : 'Capture',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Inline Item Builder for Shopping List mode
          if (isList && _isExpandedListBuilder) ...[
            Divider(height: 1, color: AppColors.borderSubtle),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'Currency:',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(width: 8),
                      for (final c in ListCurrency.values) ...[
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => setState(() => _newListCurrency = c),
                          child: Container(
                            margin: const EdgeInsets.only(right: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: _newListCurrency == c
                                  ? AppColors.gold.withValues(alpha: 0.18)
                                  : AppColors.surfaceElevated,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: _newListCurrency == c
                                    ? AppColors.gold
                                    : AppColors.borderSubtle,
                              ),
                            ),
                            child: Text(
                              c == ListCurrency.usd
                                  ? 'USD (\$)'
                                  : (c == ListCurrency.zar ? 'Rand (R)' : 'ZWG'),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: _newListCurrency == c
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: _newListCurrency == c
                                    ? AppColors.gold
                                    : AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_pendingListItems.isNotEmpty) ...[
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (int i = 0; i < _pendingListItems.length; i++)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: AppColors.gold.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppColors.gold.withValues(alpha: 0.35)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _pendingListItems[i],
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                                ),
                                const SizedBox(width: 6),
                                InkWell(
                                  onTap: () => setState(() => _pendingListItems.removeAt(i)),
                                  child: Icon(Icons.close, size: 13, color: AppColors.textMuted),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          height: 36,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceElevated,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: TextField(
                            controller: _pendingItemInputController,
                            focusNode: _pendingItemFocusNode,
                            onSubmitted: (val) {
                              final t = val.trim();
                              if (t.isNotEmpty) {
                                setState(() {
                                  _pendingListItems.add(t);
                                  _pendingItemInputController.clear();
                                });
                                _pendingItemFocusNode.requestFocus();
                              }
                            },
                            style: TextStyle(fontSize: 13, color: AppColors.textPrimary),
                            decoration: InputDecoration(
                              hintText: 'Type item and press Enter (e.g. Milk, Apples)...',
                              hintStyle: TextStyle(fontSize: 12, color: AppColors.textMuted),
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding: EdgeInsets.symmetric(vertical: 8),
                              isDense: true,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        onPressed: () {
                          final t = _pendingItemInputController.text.trim();
                          if (t.isNotEmpty) {
                            setState(() {
                              _pendingListItems.add(t);
                              _pendingItemInputController.clear();
                            });
                            _pendingItemFocusNode.requestFocus();
                          }
                        },
                        icon: const Icon(Icons.add, size: 15),
                        label: const Text('Add'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.gold,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],

          // Optional multiline body (for Note or Task)
          if (!isList && _isExpandedBody) ...[
            Divider(height: 1, color: AppColors.borderSubtle),
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                controller: _noteBodyController,
                maxLines: 4,
                style: TextStyle(fontSize: 13, height: 1.45, color: AppColors.textPrimary),
                decoration: InputDecoration(
                  hintText: 'Add details, markdown, or extra notes...',
                  hintStyle: TextStyle(color: AppColors.textMuted, fontSize: 12),
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
          ],

          // Parsed preview chips
          if (_parsedTags.isNotEmpty || _parsedPriority != 'medium' || _parsedDueDate != null) ...[
            Divider(height: 1, color: AppColors.borderSubtle),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('PARSED: ', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textMuted)),
                  if (_parsedPriority == 'high')
                    _buildMetaChip(label: 'HIGH PRIORITY', color: AppColors.rose, icon: Icons.priority_high),
                  if (_parsedPriority == 'low')
                    _buildMetaChip(label: 'LOW PRIORITY', color: AppColors.cyan, icon: Icons.arrow_downward),
                  if (_parsedDueDate != null)
                    _buildMetaChip(
                      label: DateFormat('MMM d, h:mm a').format(_parsedDueDate!),
                      color: AppColors.mint,
                      icon: Icons.calendar_today,
                    ),
                  ..._parsedTags.map((t) => _buildMetaChip(label: '#$t', color: AppColors.okumPurpleLight)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMetaChip({required String label, required Color color, IconData? icon}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: color),
            const SizedBox(width: 4),
          ],
          Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color)),
        ],
      ),
    );
  }

  Widget _buildDashboardFeedHeader() {
    final totalActiveBooks = _activeFocusBundles.fold<int>(
      0,
      (sum, b) => sum + b.documents.length,
    );

    return Wrap(
      spacing: 10,
      runSpacing: 8,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        // Sleek Segmented Pill Switcher: Notes <-> Ulwazi Focus + Focus Room Entry
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: AppColors.surfaceElevated.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildFeedSwitchPill(
                  key: const Key('dashboard_switch_notes'),
                  label: _activeTab == 'All' ? 'Notes' : 'Notes · $_activeTab',
                  icon: Icons.notes_rounded,
                  selected: !_showUlwaziFocusView,
                  activeColor: AppColors.okumPurpleLight,
                  onTap: () => _setDashboardFeedMode(false),
                ),
                const SizedBox(width: 3),
                _buildFeedSwitchPill(
                  key: const Key('dashboard_switch_ulwazi_focus'),
                  label: 'Ulwazi Focus',
                  badge: totalActiveBooks > 0 ? '$totalActiveBooks' : null,
                  icon: Icons.auto_stories_rounded,
                  selected: _showUlwaziFocusView,
                  activeColor: AppColors.cyan,
                  onTap: () => _setDashboardFeedMode(true),
                ),
                const SizedBox(width: 3),
                _buildFeedSwitchPill(
                  key: const Key('dashboard_switch_focus_room'),
                  label: 'Focus Room',
                  badge: _activeFocusBundles.isNotEmpty
                      ? '${_activeFocusBundles.length}'
                      : null,
                  icon: Icons.spa_rounded,
                  selected: false,
                  activeColor: AppColors.mint,
                  onTap: () => AppNavigation.toFocusRoom(context),
                ),
              ],
            ),
          ),
        ),

        // Right-side active #tag badge or helpful contextual subtitle
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!_showUlwaziFocusView && _selectedTag != null) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.okumPurple.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '#$_selectedTag',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.okumPurple,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: () => setState(() => _selectedTag = null),
                      child: const Icon(
                        Icons.close,
                        size: 12,
                        color: AppColors.okumPurple,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
            ],
            Text(
              _showUlwaziFocusView
                  ? 'Active Focus Room courses (${_activeFocusBundles.length})'
                  : 'Sorted by modified date',
              style: TextStyle(fontSize: 11, color: AppColors.textMuted),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFeedSwitchPill({
    required Key key,
    required String label,
    required IconData icon,
    required bool selected,
    required Color activeColor,
    required VoidCallback onTap,
    String? badge,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? activeColor.withValues(alpha: 0.18)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected
                ? activeColor.withValues(alpha: 0.50)
                : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: selected ? activeColor : AppColors.textMuted,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                color: selected ? activeColor : AppColors.textSecondary,
              ),
            ),
            if (badge != null) ...[
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: (selected ? activeColor : AppColors.textMuted)
                      .withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    color: selected ? activeColor : AppColors.textMuted,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // =================== 5. RECORDED NOTES STREAM (Sorted by Date Modified) ===================
  Widget _buildRecordedNotesBoxList() {
    if (_isLoading) {
      return const Padding(
        key: ValueKey('dash_feed_notes_loading'),
        padding: EdgeInsets.all(40.0),
        child: Center(
          child: CircularProgressIndicator(color: AppColors.okumPurpleLight),
        ),
      );
    }

    final list = _filteredItems;

    if (list.isEmpty) {
      return Padding(
        key: const ValueKey('dash_feed_notes_empty'),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        child: FrostedGlass(
          useBlur: false,
          borderRadius: BorderRadius.circular(20),
          padding: const EdgeInsets.all(36),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.auto_awesome,
                  size: 30,
                  color: AppColors.okumPurpleLight,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'No notes recorded yet in this view',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Capture your next shopping list, task, or note above to begin your stream',
                style: TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      key: const ValueKey('dash_feed_notes_list'),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: ListView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: list.length,
        itemBuilder: (context, idx) {
          final item = list[idx];

          Widget card;
          if (item.isList) {
            card = _buildListCard(item);
          } else if (!item.isQuickNote) {
            card = _buildTaskCard(item);
          } else {
            card = _buildNoteCard(item);
          }

          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: card,
          );
        },
      ),
    );
  }

  // Stream: TASK CARD (Dark Translucent Glass - 120 FPS Zero Blur)
  Widget _buildTaskCard(TaskModel item) {
    final tags = OkumScreen.extractTags('${item.title} ${item.description}');
    final isOverdue = item.dueDate != null && item.dueDate!.isBefore(DateTime.now()) && !item.isCompleted;

    return FrostedGlass(
      useBlur: false,
      borderRadius: BorderRadius.circular(16),
      color: AppColors.surfaceElevated.withValues(alpha: item.isCompleted ? 0.42 : 0.68),
      border: Border.all(
        color: item.priority == 'high'
            ? AppColors.rose.withValues(alpha: 0.45)
            : item.isCompleted
                ? AppColors.borderSubtle
                : AppColors.border,
        width: item.priority == 'high' ? 1.3 : 1.0,
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x2A000000),
          blurRadius: 12,
          offset: Offset(0, 4),
        ),
      ],
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _openDetailScreen(item),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Tactile Squircle Checkbox
                InkWell(
                  onTap: () => _toggleTaskCompletion(item),
                  borderRadius: BorderRadius.circular(8),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 22,
                    height: 22,
                    margin: const EdgeInsets.only(top: 1, right: 14),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(7),
                      color: item.isCompleted
                          ? AppColors.mint
                          : AppColors.surface.withValues(alpha: 0.75),
                      border: Border.all(
                        color: item.isCompleted
                            ? AppColors.mint
                            : AppColors.okumPurpleLight.withValues(alpha: 0.5),
                        width: 1.5,
                      ),
                    ),
                    child: item.isCompleted
                        ? const Icon(Icons.check_rounded, size: 15, color: Colors.white)
                        : null,
                  ),
                ),

                // Content
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.title,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: item.isCompleted ? AppColors.textMuted : AppColors.textPrimary,
                                decoration: item.isCompleted ? TextDecoration.lineThrough : null,
                                decorationColor: AppColors.textMuted,
                                letterSpacing: -0.1,
                              ),
                            ),
                          ),
                          if (item.priority == 'high') ...[
                            _buildPriorityBadge('HIGH', AppColors.rose),
                            const SizedBox(width: 6),
                          ] else if (item.priority == 'low') ...[
                            _buildPriorityBadge('LOW', AppColors.cyan),
                            const SizedBox(width: 6),
                          ],
                          Builder(
                            builder: (context) {
                              final picCount = item.gnreImageHashes.length;
                              final Color gnreColor = picCount >= TaskModel.maxGnreImages
                                  ? AppColors.error
                                  : (picCount > 0
                                      ? const Color(0xFFF59E0B)
                                      : AppColors.okumPurpleLight);
                              final String gnreLabel = picCount >= TaskModel.maxGnreImages
                                  ? 'GNRE • 4/4'
                                  : (picCount > 0 ? 'GNRE • $picCount' : 'GNRE');
                              return InkWell(
                                onTap: () => _openGnreRoom(item),
                                borderRadius: BorderRadius.circular(7),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: gnreColor.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(7),
                                    border: Border.all(color: gnreColor.withValues(alpha: 0.38)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        picCount > 0
                                            ? Icons.collections_rounded
                                            : Icons.gps_fixed_rounded,
                                        size: 11,
                                        color: gnreColor,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        gnreLabel,
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w700,
                                          color: gnreColor,
                                          letterSpacing: 0.3,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                      if (item.description.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Builder(
                          builder: (context) {
                            final mdSummary =
                                ZwananeMarkdownHelper.analyze(item.description);
                            final preview = ZwananeMarkdownHelper.toCleanPreview(
                              item.description,
                              maxChars: 160,
                            );
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (preview.isNotEmpty)
                                  Text(
                                    preview,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: item.isCompleted
                                          ? AppColors.textMuted
                                              .withValues(alpha: 0.6)
                                          : AppColors.textSecondary,
                                      height: 1.4,
                                    ),
                                  ),
                                if (mdSummary.hasTables ||
                                    mdSummary.hasCodeBlocks ||
                                    mdSummary.hasChecklists) ...[
                                  const SizedBox(height: 5),
                                  ZwananeMarkdownBadges(
                                    summary: mdSummary,
                                    accentColor: AppColors.okumPurpleLight,
                                  ),
                                ],
                              ],
                            );
                          },
                        ),
                      ],
                      const SizedBox(height: 8),
                      // Meta row: due date, tags, date modified
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (item.dueDate != null)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                              decoration: BoxDecoration(
                                color: (isOverdue ? AppColors.rose : AppColors.mint).withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: (isOverdue ? AppColors.rose : AppColors.mint).withValues(alpha: 0.35),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.access_time_rounded, size: 11, color: isOverdue ? AppColors.rose : AppColors.mint),
                                  const SizedBox(width: 4),
                                  Text(
                                    isOverdue
                                        ? 'Overdue (${DateFormat('MMM d').format(item.dueDate!)})'
                                        : DateFormat('MMM d, h:mm a').format(item.dueDate!),
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: isOverdue ? AppColors.rose : AppColors.mint,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ...tags.map((t) => InkWell(
                                onTap: () => setState(() => _selectedTag = t),
                                borderRadius: BorderRadius.circular(5),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: AppColors.okumPurple.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    '#$t',
                                    style: const TextStyle(fontSize: 10.5, color: AppColors.okumPurpleLight, fontWeight: FontWeight.w600),
                                  ),
                                ),
                              )),
                          Text(
                            _formatModifiedDate(item.updatedAt),
                            style: TextStyle(fontSize: 10.5, color: AppColors.textMuted),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // Edit & Delete Menu
                PopupMenuButton<String>(
                  icon: Icon(Icons.more_vert, size: 16, color: AppColors.textMuted),
                  color: AppColors.surface,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  onSelected: (action) {
                    if (action == 'gnre') _openGnreRoom(item);
                    if (action == 'pdf') _exportTaskPdf(item);
                    if (action == 'edit') _showEditDialog(item);
                    if (action == 'delete') _deleteItem(item.id);
                  },
                  itemBuilder: (ctx) => [
                    const PopupMenuItem(
                      value: 'gnre',
                      child: Row(
                        children: [
                          Icon(Icons.gps_fixed_rounded, size: 14, color: AppColors.okumPurple),
                          SizedBox(width: 8),
                          Text('GNRE Canvas', style: TextStyle(fontSize: 12, color: AppColors.okumPurple)),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'pdf',
                      child: Row(
                        children: [
                          Icon(Icons.picture_as_pdf_rounded, size: 14, color: AppColors.amber),
                          SizedBox(width: 8),
                          Text('Share / Print PDF', style: TextStyle(fontSize: 12, color: AppColors.amber)),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'edit',
                      child: Row(
                        children: [
                          Icon(Icons.edit, size: 14, color: AppColors.textSecondary),
                          SizedBox(width: 8),
                          Text('Edit', style: TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          Icon(Icons.delete_outline, size: 14, color: AppColors.rose),
                          SizedBox(width: 8),
                          Text('Delete', style: TextStyle(fontSize: 12, color: AppColors.rose)),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // Stream: SHOPPING LIST CARD (Spacious Glass + Currency Totals + Out-of-Stock + Close/Reopen)
  Widget _buildListCard(TaskModel item) {
    final listData = item.shoppingListData;
    final checklist = listData.items;
    final completedCount = listData.doneCount;
    final oosCount = listData.unavailableCount;
    final totalCount = checklist.length;
    final isClosed = item.isListClosed;
    final isAllDone = totalCount > 0 && completedCount == totalCount;
    final resolved = completedCount + oosCount;
    final progress = totalCount == 0 ? 0.0 : (resolved / totalCount);
    final currency = listData.currency;
    final photoCount = listData.imageHashes.length;
    final hasReceipt = listData.hasLinkedReceipt;

    final cardAccent = (isClosed || isAllDone) ? AppColors.mint : AppColors.gold;
    final statusBadgeText = isClosed
        ? 'Closed ✓'
        : (isAllDone
            ? 'All Done ✓'
            : (oosCount > 0
                ? '$completedCount/$totalCount · $oosCount ×'
                : '$completedCount / $totalCount items'));

    return FrostedGlass(
      useBlur: false,
      borderRadius: BorderRadius.circular(18),
      color: AppColors.surfaceElevated.withValues(alpha: (isClosed || isAllDone) ? 0.45 : 0.68),
      border: Border.all(
        color: cardAccent.withValues(alpha: 0.42),
        width: 1.1,
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x2A000000),
          blurRadius: 12,
          offset: Offset(0, 4),
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header Row: Icon, Title (tap opens dedicated full-page list), Progress Badge, Menu
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => _openDetailScreen(item),
                    borderRadius: BorderRadius.circular(8),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: cardAccent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Icon(
                            isClosed
                                ? Icons.task_alt_rounded
                                : (isAllDone
                                    ? Icons.check_circle_rounded
                                    : Icons.shopping_bag_outlined),
                            size: 17,
                            color: cardAccent,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.title,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: (isClosed || isAllDone)
                                      ? AppColors.textMuted
                                      : AppColors.textPrimary,
                                  decoration: (isClosed || isAllDone)
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                              if (item.description.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  ZwananeMarkdownHelper.toCleanPreview(
                                    item.description,
                                    maxChars: 130,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: () => _openDetailScreen(item),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: cardAccent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: cardAccent.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      statusBadgeText,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: cardAccent,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Open Full Page List',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.open_in_full_rounded, size: 15, color: AppColors.textSecondary),
                  onPressed: () => _openDetailScreen(item),
                ),
                PopupMenuButton<String>(
                  icon: Icon(Icons.more_vert, size: 16, color: AppColors.textMuted),
                  color: AppColors.surface,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  onSelected: (action) async {
                    if (action == 'open') _openDetailScreen(item);
                    if (action == 'close_toggle') {
                      final nextData = isClosed
                          ? listData.copyWith(clearClosedAt: true)
                          : listData.copyWith(closedAt: DateTime.now());
                      await _saveAndSyncTask(
                        item.copyWith(
                          docContent: TaskModel.encodeShoppingListData(nextData),
                          isCompleted: !isClosed,
                          updatedAt: DateTime.now(),
                        ),
                      );
                    }
                    if (action == 'pdf') _exportTaskPdf(item);
                    if (action == 'edit') _showEditDialog(item);
                    if (action == 'delete') _deleteItem(item.id);
                  },
                  itemBuilder: (ctx) => [
                    const PopupMenuItem(
                      value: 'open',
                      child: Row(
                        children: [
                          Icon(Icons.open_in_full_rounded, size: 14, color: AppColors.gold),
                          SizedBox(width: 8),
                          Text('Open Full Page', style: TextStyle(fontSize: 12, color: AppColors.gold)),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'close_toggle',
                      child: Row(
                        children: [
                          Icon(
                            isClosed ? Icons.lock_open_rounded : Icons.task_alt_rounded,
                            size: 14,
                            color: isClosed ? AppColors.amber : AppColors.mint,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            isClosed ? 'Reopen List' : 'Close List',
                            style: TextStyle(
                              fontSize: 12,
                              color: isClosed ? AppColors.amber : AppColors.mint,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'pdf',
                      child: Row(
                        children: [
                          Icon(Icons.picture_as_pdf_rounded, size: 14, color: AppColors.amber),
                          SizedBox(width: 8),
                          Text('Share / Print PDF', style: TextStyle(fontSize: 12, color: AppColors.amber)),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'edit',
                      child: Row(
                        children: [
                          Icon(Icons.edit, size: 14, color: AppColors.textSecondary),
                          const SizedBox(width: 8),
                          const Text('Edit Title', style: TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          Icon(Icons.delete_outline, size: 14, color: AppColors.rose),
                          SizedBox(width: 8),
                          Text('Delete List', style: TextStyle(fontSize: 12, color: AppColors.rose)),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),

            // Optional clean chips row: Currency Totals, Photos, Receipt
            if (listData.hasAnyPrice || photoCount > 0 || hasReceipt) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (listData.hasAnyPrice)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.cyan.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.cyan.withValues(alpha: 0.30)),
                      ),
                      child: Text(
                        listData.foundTotal > 0 && listData.pendingTotal > 0
                            ? '${currency.format(listData.foundTotal)} / ${currency.format(listData.activeTotal)}'
                            : '${currency.label} · ${currency.format(listData.activeTotal)}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: AppColors.cyan,
                        ),
                      ),
                    ),
                  if (photoCount > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.okumPurple.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.photo_outlined,
                            size: 12,
                            color: AppColors.okumPurpleLight,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '$photoCount/${TaskModel.maxListImages}',
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.okumPurpleLight,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (hasReceipt)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.amber.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.receipt_long_rounded,
                            size: 12,
                            color: AppColors.amber,
                          ),
                          SizedBox(width: 4),
                          Text(
                            'Receipt',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.amber,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],

            // Progress bar
            if (totalCount > 0) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress,
                  backgroundColor: AppColors.surfaceElevated,
                  valueColor: AlwaysStoppedAnimation<Color>(cardAccent),
                  minHeight: 5,
                ),
              ),
            ],

            const SizedBox(height: 12),

            // Checklist Items (preview top 5 cleanly on dashboard; overflow links straight to dedicated page)
            if (checklist.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  'No items yet. Add items below or open the full list.',
                  style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: AppColors.textMuted),
                ),
              )
            else ...[
              for (final ci in checklist.take(5))
                InkWell(
                  onTap: () async {
                    final nextStatus = ci.isDone
                        ? ChecklistItemStatus.pending
                        : ChecklistItemStatus.done;
                    final updatedList = listData.items.map((c) {
                      if (c.id == ci.id) {
                        return c.copyWith(status: nextStatus);
                      }
                      return c;
                    }).toList();
                    final nextData = listData.copyWith(items: updatedList);
                    final updatedTask = item.copyWith(
                      docContent: TaskModel.encodeShoppingListData(nextData),
                      updatedAt: DateTime.now(),
                    );
                    await _saveAndSyncTask(updatedTask);
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
                    child: Row(
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(6),
                            color: ci.isDone
                                ? AppColors.mint
                                : (ci.isUnavailable
                                    ? AppColors.rose.withValues(alpha: 0.16)
                                    : AppColors.surface.withValues(alpha: 0.75)),
                            border: Border.all(
                              color: ci.isDone
                                  ? AppColors.mint
                                  : (ci.isUnavailable
                                      ? AppColors.rose
                                      : AppColors.gold.withValues(alpha: 0.5)),
                              width: 1.5,
                            ),
                          ),
                          child: ci.isDone
                              ? const Icon(Icons.check_rounded, size: 13, color: Colors.white)
                              : (ci.isUnavailable
                                  ? const Icon(Icons.close_rounded, size: 13, color: AppColors.rose)
                                  : null),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Text(
                            ci.title,
                            style: TextStyle(
                              fontSize: 13.5,
                              color: (ci.isDone || ci.isUnavailable)
                                  ? AppColors.textMuted
                                  : AppColors.textPrimary,
                              decoration: (ci.isDone || ci.isUnavailable)
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                        ),
                        if (ci.isUnavailable)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: Text(
                              'OOS',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: AppColors.rose.withValues(alpha: 0.85),
                              ),
                            ),
                          ),
                        if (ci.hasPrice)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: Text(
                              currency.format(ci.price!),
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                decoration: ci.isUnavailable
                                    ? TextDecoration.lineThrough
                                    : null,
                                color: ci.isUnavailable
                                    ? AppColors.textMuted
                                    : (ci.isDone ? AppColors.mint : AppColors.gold),
                              ),
                            ),
                          ),
                        InkWell(
                          onTap: () async {
                            final updatedList =
                                listData.items.where((c) => c.id != ci.id).toList();
                            final nextData = listData.copyWith(items: updatedList);
                            final updatedTask = item.copyWith(
                              docContent: TaskModel.encodeShoppingListData(nextData),
                              updatedAt: DateTime.now(),
                            );
                            await _saveAndSyncTask(updatedTask);
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(Icons.close, size: 14, color: AppColors.textMuted),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (checklist.length > 5)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: InkWell(
                    onTap: () => _openDetailScreen(item),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppColors.gold.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.gold.withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            '+ ${checklist.length - 5} more items • Open Full List',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.gold,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.arrow_forward_rounded, size: 13, color: AppColors.gold),
                        ],
                      ),
                    ),
                  ),
                ),
            ],

            if (!isClosed) ...[
              const SizedBox(height: 10),
              Divider(height: 1, color: AppColors.borderSubtle),
              const SizedBox(height: 10),

              // Inline item adder input row
              _ListCardInlineAdder(
                onAdd: (newTitle) async {
                  final updatedList = List<ChecklistItem>.from(listData.items)
                    ..add(ChecklistItem(id: const Uuid().v4(), title: newTitle));
                  final nextData = listData.copyWith(
                    items: updatedList,
                    clearClosedAt: true,
                  );
                  final updatedTask = item.copyWith(
                    docContent: TaskModel.encodeShoppingListData(nextData),
                    isCompleted: false,
                    updatedAt: DateTime.now(),
                  );
                  await _saveAndSyncTask(updatedTask);
                },
              ),
            ],

            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Text(
                  'Created ${DateFormat('MMM d, yyyy').format(item.createdAt)}',
                  style: TextStyle(fontSize: 10.5, color: AppColors.textMuted),
                ),
                Text(
                  _formatModifiedDate(item.updatedAt),
                  style: TextStyle(fontSize: 10.5, color: AppColors.textMuted),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // Stream: QUICK NOTE CARD (Translucent Dark Glass)
  Widget _buildNoteCard(TaskModel item) {
    final words = item.description.trim().isEmpty ? 0 : item.description.trim().split(RegExp(r'\s+')).length;
    final tags = OkumScreen.extractTags('${item.title} ${item.description}');

    return FrostedGlass(
      useBlur: false,
      borderRadius: BorderRadius.circular(16),
      color: AppColors.surfaceElevated.withValues(alpha: 0.68),
      border: Border.all(color: AppColors.border),
      boxShadow: const [
        BoxShadow(
          color: Color(0x2A000000),
          blurRadius: 12,
          offset: Offset(0, 4),
        ),
      ],
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => _openDetailScreen(item),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: AppColors.cyan.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.sticky_note_2, size: 15, color: AppColors.cyan),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        item.title,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text('$words words', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Share / Print PDF',
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 16, color: AppColors.amber),
                      onPressed: () => _exportTaskPdf(item),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      icon: Icon(Icons.delete_outline, size: 16, color: AppColors.textMuted),
                      onPressed: () => _deleteItem(item.id),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  ],
                ),
                if (item.description.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Builder(
                    builder: (context) {
                      final mdSummary =
                          ZwananeMarkdownHelper.analyze(item.description);
                      final preview = ZwananeMarkdownHelper.toCleanPreview(
                        item.description,
                        maxChars: 220,
                      );
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (preview.isNotEmpty)
                            Text(
                              preview,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                                height: 1.45,
                              ),
                            ),
                          if (mdSummary.hasTables ||
                              mdSummary.hasCodeBlocks ||
                              mdSummary.hasChecklists) ...[
                            const SizedBox(height: 7),
                            ZwananeMarkdownBadges(
                              summary: mdSummary,
                              accentColor: AppColors.cyan,
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    ...tags.map((t) => Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: InkWell(
                            onTap: () => setState(() => _selectedTag = t),
                            child: Text('#$t', style: const TextStyle(fontSize: 11, color: AppColors.cyan)),
                          ),
                        )),
                    const Spacer(),
                    Text(
                      _formatModifiedDate(item.updatedAt),
                      style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPriorityBadge(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: color),
      ),
    );
  }
}

// =================== SERVICE ITEM MODEL ===================
class _ServiceItem {
  final String title;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _ServiceItem({
    required this.title,
    required this.icon,
    required this.color,
    required this.onTap,
  });
}

// =================== INLINE ITEM ADDER FOR LIST CARD ===================
class _ListCardInlineAdder extends StatefulWidget {
  final Future<void> Function(String title) onAdd;

  const _ListCardInlineAdder({required this.onAdd});

  @override
  State<_ListCardInlineAdder> createState() => _ListCardInlineAdderState();
}

class _ListCardInlineAdderState extends State<_ListCardInlineAdder> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isNotEmpty) {
      widget.onAdd(text);
      _controller.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: AppColors.surfaceElevated.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.border),
            ),
            child: TextField(
              controller: _controller,
              onSubmitted: (_) => _submit(),
              style: TextStyle(fontSize: 12, color: AppColors.textPrimary),
              decoration: InputDecoration(
                hintText: '+ Add item to list...',
                hintStyle: TextStyle(fontSize: 11, color: AppColors.textMuted),
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(vertical: 8),
                isDense: true,
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        InkWell(
          onTap: _submit,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: AppColors.gold.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.gold.withValues(alpha: 0.4)),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.add, size: 14, color: AppColors.gold),
                SizedBox(width: 3),
                Text(
                  'Add',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.gold),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
