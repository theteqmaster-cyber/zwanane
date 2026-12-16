import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/database/database_helper.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/p2p/sync_engine.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/theme_controller.dart';
import '../fr/widgets/p2p_sync_pill.dart';
import '../notak/course_management_screen.dart';
import '../ulwazi/academic_tracker/academic_tracker_screen.dart';
import '../ulwazi/academic_tracker/widgets/study_graph_painter.dart';
import 'course_focus_workspace_screen.dart';
import 'focus_room_models.dart';
import 'focus_room_service.dart';
import 'widgets/focus_timio_strip.dart';

/// Calm, distraction-free Focus Room Lobby.
/// Displays your active modules (configured in Course Management) as spacious,
/// honest-truth course cards alongside a clean Timio blocks strip and a 3-line
/// Study & Focus Room activity graph.
class FocusRoomHubScreen extends StatefulWidget {
  final ScrollController? scrollController;
  final VoidCallback? onRaiseDashboard;

  const FocusRoomHubScreen({
    super.key,
    this.scrollController,
    this.onRaiseDashboard,
  });

  @override
  State<FocusRoomHubScreen> createState() => _FocusRoomHubScreenState();
}

class _FocusRoomHubScreenState extends State<FocusRoomHubScreen> {
  List<FocusCourseBundle> _bundles = [];
  int _totalCourses = 0;
  int _totalLibraryDocs = 0;
  Map<String, dynamic> _studyAnalytics = {};
  String _selectedGraphTimeframe = 'daily';
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadLobby();
    SyncEngine.instance.remoteChangeVersion.addListener(_onRemoteSync);
  }

  @override
  void dispose() {
    SyncEngine.instance.remoteChangeVersion.removeListener(_onRemoteSync);
    super.dispose();
  }

  void _onRemoteSync() {
    if (mounted) _loadLobby(silent: true);
  }

  Future<void> _loadLobby({bool silent = false}) async {
    if (!silent && mounted) setState(() => _isLoading = true);
    final results = await Future.wait([
      FocusRoomService.loadLobbySnapshot(),
      DatabaseHelper.instance.getStudyAnalytics(),
    ]);
    if (!mounted) return;
    final snapshot = results[0] as ({
      List<FocusCourseBundle> bundles,
      int totalCourses,
      int totalLibraryDocs,
    });
    final analytics = results[1] as Map<String, dynamic>;
    setState(() {
      _bundles = snapshot.bundles;
      _totalCourses = snapshot.totalCourses;
      _totalLibraryDocs = snapshot.totalLibraryDocs;
      _studyAnalytics = analytics;
      _isLoading = false;
    });
  }

  Future<void> _openCourseManagement() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const CourseManagementScreen()),
    );
    if (mounted) _loadLobby();
  }

  Future<void> _enterCourseStudio(FocusCourseBundle bundle) async {
    final activeCourses = _bundles.map((b) => b.course).toList();
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CourseFocusWorkspaceScreen(
          initialCourse: bundle.course,
          activeCourses: activeCourses,
        ),
      ),
    );
    if (mounted) _loadLobby(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    final activeCourses = _bundles.map((b) => b.course).toList();
    final activeDocCount = _bundles.fold<int>(0, (sum, b) => sum + b.documents.length);
    final activeNoteCount = _bundles.fold<int>(0, (sum, b) => sum + b.notes.length);
    final activeOpenTasks = _bundles.fold<int>(0, (sum, b) => sum + b.openTaskCount);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Soft calm ambient pastel glows
          Positioned(
            top: -90,
            left: -50,
            child: IgnorePointer(
              child: Container(
                width: 380,
                height: 380,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      AppColors.mint.withValues(alpha: 0.09),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: -70,
            right: -60,
            child: IgnorePointer(
              child: Container(
                width: 420,
                height: 420,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      AppColors.indigo.withValues(alpha: 0.09),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),

          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 850;
                return RefreshIndicator(
                  onRefresh: () => _loadLobby(),
                  color: AppColors.mint,
                  child: SingleChildScrollView(
                    controller: widget.scrollController,
                    physics: const BouncingScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    padding: EdgeInsets.symmetric(
                      horizontal: isWide ? 36 : 16,
                      vertical: isWide ? 28 : 16,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1120),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // 1. Calm Room Header
                            _buildRoomHeader(
                              isWide: isWide,
                              activeNoteCount: activeNoteCount,
                              activeDocCount: activeDocCount,
                              activeOpenTasks: activeOpenTasks,
                            ),
                            const SizedBox(height: 20),

                            // 2. Clean Timio Blocks Strip
                            FocusTimioLobbyStrip(activeCourses: activeCourses),
                            const SizedBox(height: 26),

                            // 3. Active Modules Section Title
                            Row(
                              children: [
                                Text(
                                  'Active Study Rooms',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                                const SizedBox(width: 9),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.mint.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '${_bundles.length} active',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.mint,
                                    ),
                                  ),
                                ),
                                if (_totalLibraryDocs > activeDocCount &&
                                    _bundles.isNotEmpty) ...[
                                  const SizedBox(width: 10),
                                  if (isWide)
                                    Text(
                                      'Quiet view · $activeDocCount of $_totalLibraryDocs Ulwazi docs in focus',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: AppColors.textMuted,
                                      ),
                                    ),
                                ],
                                const Spacer(),
                                TextButton.icon(
                                  onPressed: _openCourseManagement,
                                  icon: const Icon(
                                    Icons.tune_rounded,
                                    size: 15,
                                    color: AppColors.mint,
                                  ),
                                  label: Text(
                                    isWide ? 'Set Active Modules' : 'Modules',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.mint,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),

                            // 4. Active Course Cards (tuned for 3–4 modules)
                            if (_isLoading)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 64),
                                child: Center(
                                  child: CircularProgressIndicator(
                                    color: AppColors.mint,
                                  ),
                                ),
                              )
                            else if (_bundles.isEmpty)
                              _buildEmptyActiveModulesCard()
                            else
                              _buildActiveCourseGrid(constraints.maxWidth),

                            const SizedBox(height: 24),

                            // 5. Calm 3-Line Study & Focus Room Activity Graph
                            _buildFocusActivityGraphCard(isWide),

                            // Quiet bottom return cue for hidden upstairs stage
                            if (widget.onRaiseDashboard != null) ...[
                              const SizedBox(height: 24),
                              Center(
                                child: InkWell(
                                  onTap: widget.onRaiseDashboard,
                                  borderRadius: BorderRadius.circular(14),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 8,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.keyboard_arrow_up_rounded,
                                          size: 16,
                                          color: AppColors.textMuted,
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          'Scroll from bottom to raise Dashboard',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w500,
                                            color: AppColors.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],

                            const SizedBox(height: 52),
                          ],
                        ),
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
  }

  Widget _buildRoomHeader({
    required bool isWide,
    required int activeNoteCount,
    required int activeDocCount,
    required int activeOpenTasks,
  }) {
    final now = DateTime.now();
    final dateStr = DateFormat('EEEE, d MMMM').format(now);
    final isDark = ThemeController.instance.isDark;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (!isWide) ...[
          IconButton(
            tooltip: 'Menu',
            icon: Icon(Icons.menu_rounded, color: AppColors.textPrimary),
            onPressed: () => Scaffold.maybeOf(context)?.openDrawer(),
          ),
          const SizedBox(width: 2),
        ],
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: AppColors.mint.withValues(alpha: 0.13),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: AppColors.mint.withValues(alpha: 0.3)),
          ),
          child: const Icon(
            Icons.spa_rounded,
            size: 21,
            color: AppColors.mint,
          ),
        ),
        const SizedBox(width: 13),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Focus Room',
                style: TextStyle(
                  fontSize: isWide ? 24 : 20,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '$dateStr  ·  $activeNoteCount notes · $activeDocCount docs · $activeOpenTasks open tasks',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        if (!isWide)
          IconButton(
            tooltip: 'Switch to Okum Dashboard',
            icon: Icon(Icons.dashboard_outlined, size: 20, color: AppColors.textSecondary),
            onPressed: () => AppNavigation.toHome(context),
          ),
        IconButton(
          tooltip: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
          icon: Icon(
            isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            size: 19,
            color: AppColors.textSecondary,
          ),
          onPressed: () => ThemeController.instance.toggleTheme(),
        ),
        const SizedBox(width: 4),
        const P2PSyncPill(),
      ],
    );
  }

  Widget _buildActiveCourseGrid(double availableWidth) {
    final count = _bundles.length;

    // Optimal calm column count tuned for 3 or 4 active modules on desktop
    final int cols;
    if (availableWidth < 600) {
      cols = 1;
    } else if (availableWidth < 940) {
      cols = 2;
    } else if (count == 1) {
      cols = 1;
    } else if (count == 2 || count == 4) {
      cols = 2; // 2x2 balanced room cards for 4 modules!
    } else {
      cols = 3; // 3-across for 3 modules or 5+
    }

    if (cols == 1 && availableWidth >= 600) {
      return Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: _FocusCourseCard(
            bundle: _bundles.first,
            onTap: () => _enterCourseStudio(_bundles.first),
          ),
        ),
      );
    }

    final rows = <Widget>[];
    for (int i = 0; i < count; i += cols) {
      final rowItems = <Widget>[];
      for (int c = 0; c < cols; c++) {
        final idx = i + c;
        if (c > 0) rowItems.add(const SizedBox(width: 16));
        if (idx < count) {
          rowItems.add(
            Expanded(
              child: _FocusCourseCard(
                bundle: _bundles[idx],
                onTap: () => _enterCourseStudio(_bundles[idx]),
              ),
            ),
          );
        } else {
          rowItems.add(const Expanded(child: SizedBox.shrink()));
        }
      }
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 16));
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: rowItems,
          ),
        ),
      );
    }

    return Column(children: rows);
  }

  Widget _buildEmptyActiveModulesCard() {
    return FrostedGlass(
      useBlur: false,
      borderRadius: BorderRadius.circular(20),
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 44),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: AppColors.mint.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.school_outlined,
              size: 28,
              color: AppColors.mint,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            _totalCourses == 0
                ? 'Set Up Your Active Modules'
                : 'No Active Modules Selected',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Text(
              'Mark 3 or 4 active semester courses in Course Management. Each active module gets its own quiet Focus Room with only its Notak notes, Ulwazi docs, and Okum tasks.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            onPressed: _openCourseManagement,
            icon: const Icon(Icons.tune_rounded, size: 17),
            label: const Text('Open Course Management'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.mint,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFocusActivityGraphCard(bool isWide) {
    final rawSeries = _studyAnalytics[_selectedGraphTimeframe];
    final List<Map<String, dynamic>> seriesData = rawSeries is List
        ? rawSeries.map((e) => Map<String, dynamic>.from(e as Map)).toList()
        : [];
    final dayOpens = (_studyAnalytics['dayOpens'] as num?)?.toInt() ?? 0;
    final nightOpens = (_studyAnalytics['nightOpens'] as num?)?.toInt() ?? 0;
    final focusRoomOpens = (_studyAnalytics['focusRoomOpens'] as num?)?.toInt() ?? 0;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return FrostedGlass(
      useBlur: false,
      borderRadius: BorderRadius.circular(18),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.insights_rounded, size: 17, color: AppColors.mint),
                  const SizedBox(width: 8),
                  Text(
                    'Study & Focus Room Activity',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _timeframeChip('7D', 'daily'),
                  const SizedBox(width: 4),
                  _timeframeChip('6W', 'weekly'),
                  const SizedBox(width: 4),
                  _timeframeChip('6M', 'monthly'),
                  const SizedBox(width: 10),
                  InkWell(
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const AcademicTrackerScreen(initialTab: 1),
                        ),
                      ).then((_) => _loadLobby(silent: true));
                    },
                    borderRadius: BorderRadius.circular(7),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.mint.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                          color: AppColors.mint.withValues(alpha: 0.35),
                        ),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'STrack',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.mint,
                            ),
                          ),
                          SizedBox(width: 3),
                          Icon(Icons.arrow_forward_rounded, size: 12, color: AppColors.mint),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              _legendPill(const Color(0xFF10B981), 'Focus Room ($focusRoomOpens)'),
              _legendPill(const Color(0xFFF59E0B), 'Day Study ($dayOpens)'),
              _legendPill(const Color(0xFF06B6D4), 'Night Study ($nightOpens)'),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: isWide ? 185 : 165,
            width: double.infinity,
            child: seriesData.isEmpty
                ? Center(
                    child: Text(
                      'Your Focus Room sessions and study opens will plot here automatically.',
                      style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                    ),
                  )
                : CustomPaint(
                    painter: StudyGraphPainter(
                      data: seriesData,
                      isDark: isDark,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _timeframeChip(String label, String key) {
    final active = _selectedGraphTimeframe == key;
    return InkWell(
      onTap: () => setState(() => _selectedGraphTimeframe = key),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: active
              ? AppColors.mint.withValues(alpha: 0.18)
              : AppColors.surfaceElevated.withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: active ? AppColors.mint.withValues(alpha: 0.5) : AppColors.borderSubtle,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: active ? FontWeight.w800 : FontWeight.w500,
            color: active ? AppColors.mint : AppColors.textMuted,
          ),
        ),
      ),
    );
  }

  Widget _legendPill(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _FocusCourseCard extends StatefulWidget {
  final FocusCourseBundle bundle;
  final VoidCallback onTap;

  const _FocusCourseCard({
    required this.bundle,
    required this.onTap,
  });

  @override
  State<_FocusCourseCard> createState() => _FocusCourseCardState();
}

class _FocusCourseCardState extends State<_FocusCourseCard> {
  bool _hovered = false;

  String _relativeDate(DateTime? dt) {
    if (dt == null) return 'Quiet';
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 60) return '${diff.inMinutes.clamp(1, 59)}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return DateFormat('MMM d').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    final course = widget.bundle.course;
    final accent = Color(course.colorValue);
    final latestNote = widget.bundle.latestNote;
    final nextTask = widget.bundle.nextOpenTask;

    String previewIconLabel;
    String previewText;
    if (nextTask != null) {
      previewIconLabel = 'Next task';
      previewText = FocusCourseMatcher.stripCourseHashtagForDisplay(
        nextTask.title,
        course.code,
      );
    } else if (latestNote != null) {
      previewIconLabel = 'Latest note';
      previewText = latestNote.title.trim().isEmpty
          ? 'Untitled Note'
          : latestNote.title.trim();
    } else if (widget.bundle.latestDocument != null) {
      previewIconLabel = 'Recent doc';
      final d = widget.bundle.latestDocument!;
      previewText = d.title.isNotEmpty ? d.title : d.fileName;
    } else {
      previewIconLabel = 'Ready';
      previewText = 'Calm desk ready for your notes and docs';
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        transform: Matrix4.translationValues(0, _hovered ? -2 : 0, 0),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(20),
            child: FrostedGlass(
              useBlur: false,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: _hovered
                    ? accent.withValues(alpha: 0.65)
                    : accent.withValues(alpha: 0.24),
                width: _hovered ? 1.4 : 1.0,
              ),
              child: Stack(
                children: [
                  // Gentle top-right color wash
                  Positioned(
                    top: -40,
                    right: -40,
                    child: IgnorePointer(
                      child: Container(
                        width: 150,
                        height: 150,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              accent.withValues(alpha: _hovered ? 0.16 : 0.10),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Top row: Course code pill + activity timestamp
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: accent.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: accent.withValues(alpha: 0.35),
                                    ),
                                  ),
                                  child: Text(
                                    course.code,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.3,
                                      color: accent,
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  _relativeDate(widget.bundle.lastActivityAt),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),

                            // Course Name
                            Text(
                              course.name.isNotEmpty ? course.name : course.code,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                height: 1.25,
                                letterSpacing: -0.3,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 16),

                            // Honest-Truth Scoped Metrics
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                _metricChip(
                                  icon: Icons.edit_note_rounded,
                                  label:
                                      '${widget.bundle.notes.length} ${widget.bundle.notes.length == 1 ? 'note' : 'notes'}',
                                  color: accent,
                                ),
                                _metricChip(
                                  icon: Icons.local_library_rounded,
                                  label:
                                      '${widget.bundle.documents.length} ${widget.bundle.documents.length == 1 ? 'doc' : 'docs'}',
                                  color: AppColors.cyan,
                                ),
                                _metricChip(
                                  icon: Icons.checklist_rounded,
                                  label:
                                      '${widget.bundle.openTaskCount} ${widget.bundle.openTaskCount == 1 ? 'task' : 'tasks'}',
                                  color: AppColors.okumPurple,
                                ),
                              ],
                            ),
                          ],
                        ),

                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 18),
                            // Subtle divider + quiet footer preview
                            Divider(height: 1, color: AppColors.borderSubtle),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: RichText(
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    text: TextSpan(
                                      children: [
                                        TextSpan(
                                          text: '$previewIconLabel: ',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.textMuted,
                                          ),
                                        ),
                                        TextSpan(
                                          text: previewText,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: accent.withValues(
                                      alpha: _hovered ? 0.2 : 0.11,
                                    ),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'Enter',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: accent,
                                        ),
                                      ),
                                      const SizedBox(width: 3),
                                      Icon(
                                        Icons.arrow_forward_rounded,
                                        size: 13,
                                        color: accent,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _metricChip({
    required IconData icon,
    required String label,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13.5, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
