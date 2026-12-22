import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/models/course_model.dart';
import '../../../core/models/document_model.dart';
import '../../../core/models/lecture_log_model.dart';
import '../../../core/models/note_model.dart';
import '../../../core/p2p/device_identity.dart';
import '../../../core/p2p/sync_engine.dart';
import '../../../core/storage/vault_service.dart';
import '../../../core/theme/theme.dart';
import '../focusy/focusy_screen.dart';
import 'focus_room_models.dart';
import 'focus_room_service.dart';
import 'widgets/focus_doc_pane.dart';
import 'widgets/focus_note_pane.dart';
import 'widgets/focus_side_panels.dart';
import 'widgets/focus_timio_strip.dart';

/// Distinguishes Priority Focus Room studios from All-Courses general workspaces
/// without duplicating the 3-panel + LeftV/RightV engine or polluting Focus Room stats.
enum CourseWorkspaceMode { focusRoom, generalCourse }

/// Dedicated distraction-free Course Study Studio inside Zwanane Focus Room
/// and All-Courses Hub.
class CourseFocusWorkspaceScreen extends StatefulWidget {
  final CourseModel initialCourse;
  final List<CourseModel> activeCourses;
  final DocumentModel? initialDocument;
  final CourseWorkspaceMode mode;

  const CourseFocusWorkspaceScreen({
    super.key,
    required this.initialCourse,
    this.activeCourses = const [],
    this.initialDocument,
    this.mode = CourseWorkspaceMode.focusRoom,
  });

  @override
  State<CourseFocusWorkspaceScreen> createState() =>
      _CourseFocusWorkspaceScreenState();
}

class _CourseFocusWorkspaceScreenState
    extends State<CourseFocusWorkspaceScreen> {
  late CourseModel _course;
  late List<CourseModel> _activeCourses;
  FocusCourseBundle? _bundle;
  List<LectureLog> _lectures = [];
  bool _isLoading = true;

  FocusWorkspacePrefs _prefs = const FocusWorkspacePrefs();

  // Main view dual panes: LeftV & RightV
  FocusPaneItem? _leftItem;
  FocusPaneItem? _rightItem;
  FocusPaneSlot _focusedSlot = FocusPaneSlot.left;
  bool _autoEditNextNewNote = false;

  // Mobile active pane selector
  FocusPaneSlot _mobileVisibleSlot = FocusPaneSlot.left;

  @override
  void initState() {
    super.initState();
    _course = widget.initialCourse;
    _activeCourses = widget.activeCourses.isNotEmpty
        ? widget.activeCourses
        : [widget.initialCourse];
    SyncEngine.instance.remoteChangeVersion.addListener(_onRemoteSync);
    _initStudio();
  }

  @override
  void dispose() {
    SyncEngine.instance.remoteChangeVersion.removeListener(_onRemoteSync);
    super.dispose();
  }

  Future<void> _initStudio() async {
    final prefs = await FocusRoomService.loadPrefs();
    final bundle = await FocusRoomService.loadBundleForCourse(_course);
    final lectures = await _loadCourseLectures(_course.code);
    if (!mounted) return;
    FocusPaneItem? startLeft = _leftItem;
    FocusPaneItem? startRight = _rightItem;
    FocusPaneSlot startFocus = _focusedSlot;
    FocusPaneSlot startMobile = _mobileVisibleSlot;

    final initDoc = widget.initialDocument;
    if (initDoc != null) {
      final matchedDoc =
          bundle.documents.where((d) => d.id == initDoc.id).firstOrNull ??
              initDoc;
      final docItem = FocusPaneItem.document(matchedDoc);
      if (prefs.splitMode) {
        startRight = docItem;
        startFocus = FocusPaneSlot.right;
        startMobile = FocusPaneSlot.right;
        // Pair latest course note alongside the book when available
        if (bundle.notes.isNotEmpty) {
          startLeft = FocusPaneItem.note(bundle.notes.first);
        }
      } else {
        startLeft = docItem;
        startFocus = FocusPaneSlot.left;
        startMobile = FocusPaneSlot.left;
      }
    }

    setState(() {
      _prefs = prefs;
      _bundle = bundle;
      _lectures = lectures;
      _leftItem = startLeft;
      _rightItem = startRight;
      _focusedSlot = startFocus;
      _mobileVisibleSlot = startMobile;
      _isLoading = false;
    });
    _recordStudioOpen(_course.code);
  }

  Future<List<LectureLog>> _loadCourseLectures(String courseCode) async {
    final all = await DatabaseHelper.instance.getAllLectureLogs();
    final norm = VaultService.normalizeCode(courseCode);
    return all
        .where((l) => VaultService.normalizeCode(l.courseCode) == norm)
        .toList();
  }

  Future<void> _recordStudioOpen(String courseCode) async {
    if (widget.mode != CourseWorkspaceMode.focusRoom) return;
    final recorded = await DatabaseHelper.instance.recordFocusRoomOpen(
      courseCode: courseCode,
    );
    if (recorded) {
      SyncEngine.instance.triggerQuickSync();
    }
  }

  void _onRemoteSync() {
    if (mounted) _reloadBundle(silent: true);
  }

  Future<void> _reloadBundle({bool silent = false}) async {
    if (!silent && mounted) setState(() => _isLoading = true);
    final bundle = await FocusRoomService.loadBundleForCourse(_course);
    final lectures = await _loadCourseLectures(_course.code);
    if (!mounted) return;

    // Refresh any open pane references with fresh DB records
    FocusPaneItem? refreshedLeft = _refreshPaneItem(_leftItem, bundle);
    FocusPaneItem? refreshedRight = _refreshPaneItem(_rightItem, bundle);

    setState(() {
      _bundle = bundle;
      _lectures = lectures;
      _leftItem = refreshedLeft;
      _rightItem = refreshedRight;
      _isLoading = false;
    });
  }

  FocusPaneItem? _refreshPaneItem(FocusPaneItem? item, FocusCourseBundle bundle) {
    if (item == null) return null;
    if (item.kind == FocusPaneKind.note) {
      final found = bundle.notes.where((n) => n.id == item.id).firstOrNull;
      return found != null ? FocusPaneItem.note(found) : null;
    } else if (item.kind == FocusPaneKind.document) {
      final found = bundle.documents.where((d) => d.id == item.id).firstOrNull;
      return found != null ? FocusPaneItem.document(found) : null;
    } else {
      return FocusPaneItem.focusy(bundle.course.code);
    }
  }

  Future<void> _switchCourse(CourseModel next) async {
    if (next.id == _course.id) return;
    setState(() {
      _course = next;
      _leftItem = _leftItem?.kind == FocusPaneKind.focusy
          ? FocusPaneItem.focusy(next.code)
          : null;
      _rightItem = _rightItem?.kind == FocusPaneKind.focusy
          ? FocusPaneItem.focusy(next.code)
          : null;
      _focusedSlot = FocusPaneSlot.left;
      _mobileVisibleSlot = FocusPaneSlot.left;
      _isLoading = true;
    });
    final bundle = await FocusRoomService.loadBundleForCourse(next);
    final lectures = await _loadCourseLectures(next.code);
    if (!mounted) return;
    setState(() {
      _bundle = bundle;
      _lectures = lectures;
      _isLoading = false;
    });
    _recordStudioOpen(next.code);
  }

  void _updatePrefs(FocusWorkspacePrefs next, {bool persist = true}) {
    setState(() => _prefs = next);
    if (persist) {
      FocusRoomService.savePrefs(next);
    }
  }

  void _openNote(NoteModel note, {FocusPaneSlot? targetSlot, bool edit = false}) {
    final item = FocusPaneItem.note(note);
    final slot = targetSlot ??
        (_prefs.splitMode
            ? (_focusedSlot == FocusPaneSlot.right && _leftItem != null
                ? FocusPaneSlot.right
                : FocusPaneSlot.left)
            : FocusPaneSlot.left);

    setState(() {
      _autoEditNextNewNote = edit;
      if (slot == FocusPaneSlot.right && _prefs.splitMode) {
        _rightItem = item;
        _focusedSlot = FocusPaneSlot.right;
        _mobileVisibleSlot = FocusPaneSlot.right;
      } else {
        _leftItem = item;
        _focusedSlot = FocusPaneSlot.left;
        _mobileVisibleSlot = FocusPaneSlot.left;
      }
    });
  }

  void _openDocument(DocumentModel doc, {FocusPaneSlot? targetSlot}) {
    final item = FocusPaneItem.document(doc);
    // Natural split workflow: Notes on LeftV, Ulwazi Docs on RightV!
    final slot = targetSlot ??
        (_prefs.splitMode ? FocusPaneSlot.right : FocusPaneSlot.left);

    setState(() {
      _autoEditNextNewNote = false;
      if (slot == FocusPaneSlot.right && _prefs.splitMode) {
        _rightItem = item;
        _focusedSlot = FocusPaneSlot.right;
        _mobileVisibleSlot = FocusPaneSlot.right;
      } else {
        _leftItem = item;
        _focusedSlot = FocusPaneSlot.left;
        _mobileVisibleSlot = FocusPaneSlot.left;
      }
    });
  }

  Future<void> _createNewCourseNote() async {
    final now = DateTime.now();
    final newNote = NoteModel(
      id: const Uuid().v4(),
      title: '${_course.code} Study Note',
      content: '',
      courseCode: _course.code,
      createdAt: now,
      updatedAt: now,
    );
    await DatabaseHelper.instance.upsertNote(
      newNote,
      DeviceIdentity.instance.deviceId,
    );
    SyncEngine.instance.notifyLocalMutation();
    SyncEngine.instance.triggerQuickSync();
    await _reloadBundle(silent: true);
    if (!mounted) return;
    _openNote(newNote, targetSlot: FocusPaneSlot.left, edit: true);
  }

  void _onNoteSaved(NoteModel updated) {
    final cur = _bundle;
    if (cur == null) return;
    final nextNotes = List<NoteModel>.from(cur.notes);
    final idx = nextNotes.indexWhere((n) => n.id == updated.id);
    if (idx >= 0) {
      nextNotes[idx] = updated;
    } else {
      nextNotes.insert(0, updated);
    }
    nextNotes.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    setState(() {
      _bundle = FocusCourseBundle(
        course: cur.course,
        notes: nextNotes,
        documents: cur.documents,
        tasks: cur.tasks,
      );
      if (_leftItem?.matches(FocusPaneKind.note, updated.id) ?? false) {
        _leftItem = FocusPaneItem.note(updated);
      }
      if (_rightItem?.matches(FocusPaneKind.note, updated.id) ?? false) {
        _rightItem = FocusPaneItem.note(updated);
      }
    });
  }

  bool get _isFocusyOpen =>
      _leftItem?.kind == FocusPaneKind.focusy ||
      _rightItem?.kind == FocusPaneKind.focusy;

  void _openFocusy({FocusPaneSlot? targetSlot, bool ensureSplitOnRight = true}) {
    final item = FocusPaneItem.focusy(_course.code);
    final slot = targetSlot ??
        (_prefs.splitMode ? FocusPaneSlot.right : FocusPaneSlot.left);

    if (slot == FocusPaneSlot.right && !_prefs.splitMode && ensureSplitOnRight) {
      _updatePrefs(_prefs.copyWith(splitMode: true));
    }

    setState(() {
      _autoEditNextNewNote = false;
      if (slot == FocusPaneSlot.right) {
        if (_leftItem?.kind == FocusPaneKind.focusy) {
          _leftItem = null;
        }
        _rightItem = item;
        _focusedSlot = FocusPaneSlot.right;
        _mobileVisibleSlot = FocusPaneSlot.right;
      } else {
        if (_rightItem?.kind == FocusPaneKind.focusy) {
          _rightItem = null;
        }
        _leftItem = item;
        _focusedSlot = FocusPaneSlot.left;
        _mobileVisibleSlot = FocusPaneSlot.left;
      }
    });
  }

  void _closeFocusy() {
    setState(() {
      if (_leftItem?.kind == FocusPaneKind.focusy) {
        _leftItem = null;
      }
      if (_rightItem?.kind == FocusPaneKind.focusy) {
        _rightItem = null;
      }
    });
  }

  void _swapPanes() {
    setState(() {
      final tmp = _leftItem;
      _leftItem = _rightItem;
      _rightItem = tmp;
    });
  }

  @override
  Widget build(BuildContext context) {
    final accent = Color(_course.colorValue);
    final bundle = _bundle;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 850;
        return Scaffold(
          backgroundColor: AppColors.background,
          body: SafeArea(
            child: Column(
              children: [
                _buildTopWorkspaceBar(isDesktop: isDesktop, accent: accent, bundle: bundle),
                Expanded(
                  child: _isLoading || bundle == null
                      ? const Center(child: CircularProgressIndicator())
                      : isDesktop
                          ? _buildDesktopBody(bundle, accent)
                          : _buildMobileBody(bundle, accent),
                ),
                if (!isDesktop && bundle != null)
                  _buildMobileBottomDock(bundle, accent),
              ],
            ),
          ),
        );
      },
    );
  }

  // =================== MINIMAL TOP WORKSPACE BAR ===================
  Widget _buildTopWorkspaceBar({
    required bool isDesktop,
    required Color accent,
    required FocusCourseBundle? bundle,
  }) {
    final notesCount = bundle?.notes.length ?? 0;
    final docsCount = bundle?.documents.length ?? 0;
    final openTaskCount = bundle?.openTaskCount ?? 0;

    return Container(
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.borderSubtle)),
      ),
      child: Row(
        children: [
          // Back to Focus Room Lobby
          Tooltip(
            message: 'Back to Focus Room',
            child: InkWell(
              onTap: () => Navigator.pop(context),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.borderSubtle),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.arrow_back_rounded, size: 16, color: AppColors.textPrimary),
                    if (isDesktop) ...[
                      const SizedBox(width: 5),
                      Text(
                        'Room',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),

          // Active Course Switcher Pill
          _buildCourseSwitcher(accent, isDesktop),

          if (isDesktop) ...[
            const SizedBox(width: 10),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Main View Mode Toggle: Single (1 Pane) vs Split (LeftV + RightV)
                      Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceElevated.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.borderSubtle),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _modeToggleChip(
                              label: 'Single',
                              icon: Icons.crop_square_rounded,
                              selected: !_prefs.splitMode,
                              accent: accent,
                              onTap: () => _updatePrefs(_prefs.copyWith(splitMode: false)),
                            ),
                            const SizedBox(width: 2),
                            _modeToggleChip(
                              label: 'Split',
                              icon: Icons.vertical_split_rounded,
                              selected: _prefs.splitMode,
                              accent: accent,
                              onTap: () => _updatePrefs(_prefs.copyWith(splitMode: true)),
                            ),
                          ],
                        ),
                      ),

                      if (_prefs.splitMode) ...[
                        const SizedBox(width: 4),
                        Tooltip(
                          message: 'Swap LeftV ↔ RightV',
                          child: IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                            icon: Icon(
                              Icons.swap_horiz_rounded,
                              size: 18,
                              color: AppColors.textSecondary,
                            ),
                            onPressed: _swapPanes,
                          ),
                        ),
                      ],

                      const SizedBox(width: 14),

                      // 3 Expandable Side-Panel Toggles
                      _panelToggleChip(
                        label: 'Notes',
                        count: notesCount,
                        icon: Icons.edit_note_rounded,
                        active: _prefs.leftNotesExpanded,
                        color: accent,
                        onTap: () => _updatePrefs(
                          _prefs.copyWith(leftNotesExpanded: !_prefs.leftNotesExpanded),
                        ),
                      ),
                      const SizedBox(width: 6),
                      _panelToggleChip(
                        label: 'Tasks',
                        count: openTaskCount,
                        icon: Icons.checklist_rounded,
                        active: _prefs.bottomTasksExpanded,
                        color: AppColors.okumPurple,
                        onTap: () => _updatePrefs(
                          _prefs.copyWith(bottomTasksExpanded: !_prefs.bottomTasksExpanded),
                        ),
                      ),
                      const SizedBox(width: 6),
                      _panelToggleChip(
                        label: 'Docs',
                        count: docsCount,
                        icon: Icons.local_library_rounded,
                        active: _prefs.rightDocsExpanded,
                        color: AppColors.cyan,
                        onTap: () => _updatePrefs(
                          _prefs.copyWith(rightDocsExpanded: !_prefs.rightDocsExpanded),
                        ),
                      ),
                      const SizedBox(width: 6),
                      _panelToggleChip(
                        label: 'Lectures',
                        count: _lectures.length,
                        icon: Icons.history_edu_rounded,
                        active: _lectures.isNotEmpty,
                        color: AppColors.amber,
                        onTap: _showCourseLecturesSheet,
                      ),
                      const SizedBox(width: 6),
                      _buildFocusyTopToggle(),
                      const SizedBox(width: 10),
                      const FocusTimioAmbientPill(),
                    ],
                  ),
                ),
              ),
            ),
          ] else ...[
            const SizedBox(width: 6),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Mobile LeftV / RightV quick toggle
                      Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceElevated.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: AppColors.borderSubtle),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _mobilePaneChip('LeftV', FocusPaneSlot.left, accent),
                            _mobilePaneChip('RightV', FocusPaneSlot.right, AppColors.cyan),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      Tooltip(
                        message: _isFocusyOpen
                            ? 'Close Focusy AI'
                            : 'Open Focusy AI in ${_mobileVisibleSlot == FocusPaneSlot.left ? "LeftV" : "RightV"}',
                        child: InkWell(
                          onTap: () {
                            final activeIsFocusy = (_mobileVisibleSlot == FocusPaneSlot.left
                                    ? _leftItem?.kind
                                    : _rightItem?.kind) ==
                                FocusPaneKind.focusy;
                            if (activeIsFocusy) {
                              _closeFocusy();
                            } else {
                              _openFocusy(
                                targetSlot: _mobileVisibleSlot,
                                ensureSplitOnRight: false,
                              );
                            }
                          },
                          borderRadius: BorderRadius.circular(9),
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: _isFocusyOpen
                                  ? AppColors.rose.withValues(alpha: 0.16)
                                  : AppColors.surfaceElevated.withValues(alpha: 0.7),
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(
                                color: _isFocusyOpen
                                    ? AppColors.rose.withValues(alpha: 0.45)
                                    : AppColors.borderSubtle,
                              ),
                            ),
                            child: Icon(
                              Icons.psychology_rounded,
                              size: 15,
                              color: _isFocusyOpen ? AppColors.rose : AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      const FocusTimioAmbientPill(),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCourseSwitcher(Color accent, bool isDesktop) {
    if (_activeCourses.length <= 1) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: accent.withValues(alpha: 0.4)),
            ),
            child: Text(
              _course.code,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: accent,
              ),
            ),
          ),
          if (isDesktop && _course.name.isNotEmpty && _course.name != _course.code) ...[
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 200),
              child: Text(
                _course.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ],
        ],
      );
    }

    return PopupMenuButton<CourseModel>(
      tooltip: 'Switch Active Course',
      color: AppColors.surface,
      onSelected: _switchCourse,
      itemBuilder: (context) {
        return _activeCourses.map((c) {
          final col = Color(c.colorValue);
          final selected = c.id == _course.id;
          return PopupMenuItem<CourseModel>(
            value: c,
            child: Row(
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(color: col, shape: BoxShape.circle),
                ),
                const SizedBox(width: 9),
                Text(
                  c.code,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: col,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    c.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textPrimary,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
                if (selected) Icon(Icons.check_rounded, size: 16, color: col),
              ],
            ),
          );
        }).toList();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: accent.withValues(alpha: 0.35)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
            ),
            const SizedBox(width: 7),
            Text(
              _course.code,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: accent,
              ),
            ),
            if (isDesktop && _course.name.isNotEmpty && _course.name != _course.code) ...[
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: Text(
                  '· ${_course.name}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
            if (widget.mode == CourseWorkspaceMode.generalCourse) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(
                  'COURSE',
                  style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w800, color: AppColors.textMuted),
                ),
              ),
            ],
            const SizedBox(width: 4),
            Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: accent),
          ],
        ),
      ),
    );
  }

  Widget _modeToggleChip({
    required String label,
    required IconData icon,
    required bool selected,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.18) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: selected ? accent : AppColors.textMuted,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? accent : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFocusyTopToggle() {
    final inLeft = _leftItem?.kind == FocusPaneKind.focusy;
    final inRight = _rightItem?.kind == FocusPaneKind.focusy;
    final active = inLeft || inRight;

    final chipChild = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: active ? AppColors.rose.withValues(alpha: 0.14) : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: active ? AppColors.rose.withValues(alpha: 0.45) : AppColors.borderSubtle,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.psychology_rounded,
            size: 13.5,
            color: active ? AppColors.rose : AppColors.textMuted,
          ),
          const SizedBox(width: 4),
          Text(
            inLeft
                ? 'Focusy · L'
                : (inRight ? 'Focusy · R' : 'Focusy'),
            style: TextStyle(
              fontSize: 11,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active ? AppColors.rose : AppColors.textSecondary,
            ),
          ),
          if (_prefs.splitMode) ...[
            const SizedBox(width: 2),
            Icon(
              Icons.arrow_drop_down_rounded,
              size: 14,
              color: active ? AppColors.rose : AppColors.textMuted,
            ),
          ],
        ],
      ),
    );

    if (!_prefs.splitMode) {
      return Tooltip(
        message: active ? 'Close Focusy AI' : 'Open Focusy AI in LeftV',
        child: InkWell(
          key: const Key('focus_workspace_focusy_btn'),
          onTap: () => active ? _closeFocusy() : _openFocusy(targetSlot: FocusPaneSlot.left),
          borderRadius: BorderRadius.circular(9),
          child: chipChild,
        ),
      );
    }

    return PopupMenuButton<String>(
      key: const Key('focus_workspace_focusy_btn'),
      tooltip: 'Open or close Focusy AI in LeftV / RightV',
      color: AppColors.surface,
      onSelected: (choice) {
        if (choice == 'left') {
          _openFocusy(targetSlot: FocusPaneSlot.left);
        } else if (choice == 'right') {
          _openFocusy(targetSlot: FocusPaneSlot.right);
        } else if (choice == 'close') {
          _closeFocusy();
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem<String>(
          value: 'left',
          child: Row(
            children: [
              const Icon(Icons.psychology_rounded, size: 16, color: AppColors.rose),
              const SizedBox(width: 8),
              Text(
                inLeft ? 'Focusy AI in LeftV (Active)' : 'Open Focusy AI in LeftV',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: inLeft ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem<String>(
          value: 'right',
          child: Row(
            children: [
              const Icon(Icons.psychology_rounded, size: 16, color: AppColors.rose),
              const SizedBox(width: 8),
              Text(
                inRight ? 'Focusy AI in RightV (Active)' : 'Open Focusy AI in RightV',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: inRight ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        if (active)
          PopupMenuItem<String>(
            value: 'close',
            child: Row(
              children: [
                Icon(Icons.close_rounded, size: 16, color: AppColors.textMuted),
                const SizedBox(width: 8),
                const Text('Close Focusy AI', style: TextStyle(fontSize: 12.5)),
              ],
            ),
          ),
      ],
      child: chipChild,
    );
  }

  Widget _panelToggleChip({
    required String label,
    required int count,
    required IconData icon,
    required bool active,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: active ? color.withValues(alpha: 0.14) : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: active ? color.withValues(alpha: 0.4) : AppColors.borderSubtle,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13.5, color: active ? color : AppColors.textMuted),
            const SizedBox(width: 4),
            Text(
              '$label ($count)',
              style: TextStyle(
                fontSize: 11,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? color : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _mobilePaneChip(String label, FocusPaneSlot slot, Color color) {
    final selected = _mobileVisibleSlot == slot;
    return InkWell(
      onTap: () => setState(() {
        _mobileVisibleSlot = slot;
        _focusedSlot = slot;
      }),
      borderRadius: BorderRadius.circular(7),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.18) : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
            color: selected ? color : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  // =================== DESKTOP BODY: 3 PANELS + DRAGGABLE LEFTV/RIGHTV ===================
  Widget _buildDesktopBody(FocusCourseBundle bundle, Color accent) {
    return Row(
      children: [
        // 1. Left Expandable Side Panel: Notak Notes
        FocusLeftNotesPanel(
          course: _course,
          notes: bundle.notes,
          isExpanded: _prefs.leftNotesExpanded,
          splitMode: _prefs.splitMode,
          leftItem: _leftItem,
          rightItem: _rightItem,
          onToggleExpand: () => _updatePrefs(
            _prefs.copyWith(leftNotesExpanded: !_prefs.leftNotesExpanded),
          ),
          onOpenNote: (n, {targetSlot}) => _openNote(n, targetSlot: targetSlot),
          onCreateNote: _createNewCourseNote,
        ),

        // Center Column: Main Dual View + Bottom Expandable Okum Tasks
        Expanded(
          child: Column(
            children: [
              // Main View: LeftV (and RightV when splitMode == true)
              Expanded(
                child: _buildDesktopMainPanes(bundle, accent),
              ),

              // 3. Bottom Expandable Panel: Okum Tasks for Course
              FocusBottomTasksPanel(
                course: _course,
                tasks: bundle.tasks,
                isExpanded: _prefs.bottomTasksExpanded,
                height: _prefs.bottomTasksHeight,
                onToggleExpand: () => _updatePrefs(
                  _prefs.copyWith(
                    bottomTasksExpanded: !_prefs.bottomTasksExpanded,
                  ),
                ),
                onResizeDelta: (dy) {
                  _updatePrefs(
                    _prefs.copyWith(
                      bottomTasksHeight: _prefs.bottomTasksHeight + dy,
                    ),
                    persist: false,
                  );
                },
                onResizeEnd: () => FocusRoomService.savePrefs(_prefs),
                onTasksMutated: () => _reloadBundle(silent: true),
              ),
            ],
          ),
        ),

        // 2. Right Expandable Side Panel: Ulwazi Docs
        FocusRightDocsPanel(
          course: _course,
          documents: bundle.documents,
          isExpanded: _prefs.rightDocsExpanded,
          splitMode: _prefs.splitMode,
          leftItem: _leftItem,
          rightItem: _rightItem,
          onToggleExpand: () => _updatePrefs(
            _prefs.copyWith(rightDocsExpanded: !_prefs.rightDocsExpanded),
          ),
          onOpenDocument: (d, {targetSlot}) =>
              _openDocument(d, targetSlot: targetSlot),
        ),
      ],
    );
  }

  Widget _buildDesktopMainPanes(FocusCourseBundle bundle, Color accent) {
    if (!_prefs.splitMode) {
      return _buildPaneFrame(
        slot: FocusPaneSlot.left,
        item: _leftItem,
        bundle: bundle,
        accent: accent,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        const dividerWidth = 10.0;
        final usableWidth = (constraints.maxWidth - dividerWidth).clamp(200.0, 10000.0);
        final leftWidth = usableWidth * _prefs.splitRatio;
        final rightWidth = usableWidth - leftWidth;

        return Row(
          children: [
            SizedBox(
              width: leftWidth,
              child: _buildPaneFrame(
                slot: FocusPaneSlot.left,
                item: _leftItem,
                bundle: bundle,
                accent: accent,
              ),
            ),

            // Draggable Horizontal Resize Divider (LeftV <-> RightV)
            MouseRegion(
              cursor: SystemMouseCursors.resizeColumn,
              child: GestureDetector(
                key: const Key('focus_split_divider'),
                behavior: HitTestBehavior.opaque,
                onHorizontalDragUpdate: (details) {
                  if (usableWidth <= 0) return;
                  final nextRatio =
                      (_prefs.splitRatio + (details.delta.dx / usableWidth))
                          .clamp(0.22, 0.78);
                  _updatePrefs(_prefs.copyWith(splitRatio: nextRatio), persist: false);
                },
                onHorizontalDragEnd: (_) => FocusRoomService.savePrefs(_prefs),
                onDoubleTap: () => _updatePrefs(_prefs.copyWith(splitRatio: 0.5)),
                child: Container(
                  width: dividerWidth,
                  color: AppColors.background,
                  alignment: Alignment.center,
                  child: Container(
                    width: 3,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppColors.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
            ),

            SizedBox(
              width: rightWidth,
              child: _buildPaneFrame(
                slot: FocusPaneSlot.right,
                item: _rightItem,
                bundle: bundle,
                accent: accent,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildPaneFrame({
    required FocusPaneSlot slot,
    required FocusPaneItem? item,
    required FocusCourseBundle bundle,
    required Color accent,
  }) {
    final isFocused = _focusedSlot == slot;
    final slotLabel = slot == FocusPaneSlot.left ? 'LeftV' : 'RightV';

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapDown: (_) {
        if (_focusedSlot != slot) {
          setState(() => _focusedSlot = slot);
        }
      },
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.background,
          border: _prefs.splitMode
              ? Border.all(
                  color: isFocused
                      ? accent.withValues(alpha: 0.35)
                      : AppColors.borderSubtle.withValues(alpha: 0.5),
                  width: isFocused ? 1.2 : 0.8,
                )
              : null,
        ),
        child: item == null
            ? _buildCalmEmptyPane(slot: slot, bundle: bundle, accent: accent)
            : (item.kind == FocusPaneKind.note
                ? FocusNotePane(
                    key: ValueKey('pane_${slot.name}_note_${item.id}'),
                    note: item.note!,
                    courseAccent: accent,
                    slotLabel: slotLabel,
                    startInEditMode: _autoEditNextNewNote && slot == FocusPaneSlot.left,
                    onNoteSaved: _onNoteSaved,
                    onClose: () => setState(() {
                      if (slot == FocusPaneSlot.left) {
                        _leftItem = null;
                      } else {
                        _rightItem = null;
                      }
                    }),
                  )
                : item.kind == FocusPaneKind.document
                    ? FocusDocPane(
                        key: ValueKey('pane_${slot.name}_doc_${item.id}'),
                        document: item.document!,
                        courseAccent: accent,
                        slotLabel: slotLabel,
                        onClose: () => setState(() {
                          if (slot == FocusPaneSlot.left) {
                            _leftItem = null;
                          } else {
                            _rightItem = null;
                          }
                        }),
                      )
                    : FocusyScreen(
                        key: ValueKey('pane_${slot.name}_focusy'),
                        initialCourseCode: item.courseCode ?? _course.code,
                        embeddedInPane: true,
                        slotLabel: slotLabel,
                        courseAccent: accent,
                        siblingArtifactTitle: _siblingItemFor(slot)?.title,
                        siblingArtifactContent: _siblingItemFor(slot)?.note?.content,
                        siblingArtifactType: _siblingItemFor(slot)?.kind == FocusPaneKind.note
                            ? 'note'
                            : (_siblingItemFor(slot)?.kind == FocusPaneKind.document ? 'document' : null),
                        onClosePane: () => setState(() {
                          if (slot == FocusPaneSlot.left) {
                            _leftItem = null;
                          } else {
                            _rightItem = null;
                          }
                        }),
                      )),
      ),
    );
  }

  FocusPaneItem? _siblingItemFor(FocusPaneSlot slot) {
    final other = slot == FocusPaneSlot.left ? _rightItem : _leftItem;
    if (other == null || other.kind == FocusPaneKind.focusy) return null;
    return other;
  }

  Widget _buildCalmEmptyPane({
    required FocusPaneSlot slot,
    required FocusCourseBundle bundle,
    required Color accent,
  }) {
    final isLeft = slot == FocusPaneSlot.left;
    final slotName = isLeft ? 'LeftV' : 'RightV';

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: (isLeft ? accent : AppColors.cyan).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '$slotName  ·  ${_course.code}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: isLeft ? accent : AppColors.cyan,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                isLeft ? 'Open a note to study or write' : 'Open a doc or note side-by-side',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isLeft
                    ? 'Pick any Notak note from the left panel or start a fresh one.'
                    : 'Pick any Ulwazi doc from the right panel to read alongside your notes.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 18),

              if (isLeft) ...[
                for (final note in bundle.notes.take(3))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: _quickPickTile(
                      icon: Icons.edit_note_rounded,
                      color: accent,
                      title: note.title.trim().isEmpty ? 'Untitled Note' : note.title.trim(),
                      onTap: () => _openNote(note, targetSlot: slot),
                    ),
                  ),
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  onPressed: _createNewCourseNote,
                  icon: Icon(Icons.add_rounded, size: 16, color: accent),
                  label: Text('New Note for ${_course.code}'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: accent,
                    side: BorderSide(color: accent.withValues(alpha: 0.4)),
                  ),
                ),
              ] else ...[
                for (final doc in bundle.documents.take(3))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: _quickPickTile(
                      icon: Icons.description_outlined,
                      leading: FocusDocThumbnail(
                        doc: doc,
                        width: 34,
                        height: 44,
                        borderRadius: 7,
                        showExtBadge: false,
                      ),
                      color: AppColors.cyan,
                      title: doc.title.isNotEmpty ? doc.title : doc.fileName,
                      subtitle: doc.category.isNotEmpty ? doc.category : null,
                      onTap: () => _openDocument(doc, targetSlot: slot),
                    ),
                  ),
                if (bundle.documents.isEmpty && bundle.notes.isNotEmpty)
                  for (final note in bundle.notes.take(2))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 7),
                      child: _quickPickTile(
                        icon: Icons.edit_note_rounded,
                        color: accent,
                        title: note.title.trim().isEmpty ? 'Untitled Note' : note.title.trim(),
                        onTap: () => _openNote(note, targetSlot: slot),
                      ),
                    ),
              ],
              const SizedBox(height: 10),
              _quickPickTile(
                key: Key('empty_open_focusy_${slot.name}'),
                icon: Icons.psychology_rounded,
                color: AppColors.rose,
                title: 'Open Focusy AI in $slotName',
                subtitle: 'Grounded in ${_course.code} vault & study tutor',
                onTap: () => _openFocusy(
                  targetSlot: slot,
                  ensureSplitOnRight: false,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _quickPickTile({
    Key? key,
    required IconData icon,
    Widget? leading,
    required Color color,
    required String title,
    String? subtitle,
    required VoidCallback onTap,
  }) {
    return Material(
      key: key,
      color: AppColors.surface.withValues(alpha: 0.8),
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: leading != null ? 10 : 12,
            vertical: leading != null ? 8 : 10,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: subtitle != null && leading == null
                  ? color.withValues(alpha: 0.32)
                  : AppColors.borderSubtle,
            ),
          ),
          child: Row(
            children: [
              leading ?? Icon(icon, size: 16, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_rounded, size: 14, color: AppColors.textMuted),
            ],
          ),
        ),
      ),
    );
  }

  // =================== MOBILE INCLUSION (< 850px) ===================
  Widget _buildMobileBody(FocusCourseBundle bundle, Color accent) {
    final activeSlot = _mobileVisibleSlot;
    final activeItem = activeSlot == FocusPaneSlot.left ? _leftItem : _rightItem;
    return _buildPaneFrame(
      slot: activeSlot,
      item: activeItem,
      bundle: bundle,
      accent: accent,
    );
  }

  Widget _buildMobileBottomDock(FocusCourseBundle bundle, Color accent) {
    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.borderSubtle)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _mobileDockButton(
              label: 'Notes (${bundle.notes.length})',
              icon: Icons.edit_note_rounded,
              color: accent,
              onTap: () => _showMobileNotesSheet(bundle, accent),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _mobileDockButton(
              label: 'Docs (${bundle.documents.length})',
              icon: Icons.local_library_rounded,
              color: AppColors.cyan,
              onTap: () => _showMobileDocsSheet(bundle),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _mobileDockButton(
              label: 'Tasks (${bundle.openTaskCount})',
              icon: Icons.checklist_rounded,
              color: AppColors.okumPurple,
              onTap: () => _showMobileTasksSheet(bundle),
            ),
          ),
        ],
      ),
    );
  }

  Widget _mobileDockButton({
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(11),
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showMobileNotesSheet(FocusCourseBundle bundle, Color accent) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        maxChildSize: 0.9,
        minChildSize: 0.4,
        builder: (_, _) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
              child: Row(
                children: [
                  Icon(Icons.edit_note_rounded, size: 18, color: accent),
                  const SizedBox(width: 8),
                  Text(
                    'Notak Notes · ${_course.code}',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _createNewCourseNote();
                    },
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('New'),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: AppColors.borderSubtle),
            Expanded(
              child: FocusNotesListBody(
                course: _course,
                notes: bundle.notes,
                splitMode: false,
                leftItem: _leftItem,
                rightItem: _rightItem,
                onOpenNote: (n, {targetSlot}) {
                  Navigator.pop(ctx);
                  _openNote(n, targetSlot: _mobileVisibleSlot);
                },
                onCreateNote: () {
                  Navigator.pop(ctx);
                  _createNewCourseNote();
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showMobileDocsSheet(FocusCourseBundle bundle) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        maxChildSize: 0.9,
        minChildSize: 0.4,
        builder: (_, _) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(
                children: [
                  const Icon(Icons.local_library_rounded, size: 18, color: AppColors.cyan),
                  const SizedBox(width: 8),
                  Text(
                    'Ulwazi Docs · ${_course.code}',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: AppColors.borderSubtle),
            Expanded(
              child: FocusDocsListBody(
                course: _course,
                documents: bundle.documents,
                splitMode: false,
                leftItem: _leftItem,
                rightItem: _rightItem,
                onOpenDocument: (d, {targetSlot}) {
                  Navigator.pop(ctx);
                  _openDocument(d, targetSlot: _mobileVisibleSlot);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showMobileTasksSheet(FocusCourseBundle bundle) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.62,
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: FocusTasksDrawerBody(
                course: _course,
                tasks: _bundle?.tasks ?? bundle.tasks,
                onTasksMutated: () async {
                  await _reloadBundle(silent: true);
                  if (ctx.mounted) setSheetState(() {});
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showCourseLecturesSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.65,
          maxChildSize: 0.9,
          minChildSize: 0.4,
          builder: (_, sc) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
                child: Row(
                  children: [
                    const Icon(Icons.history_edu_rounded, size: 18, color: AppColors.amber),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Lecture Logs (LTrack) · ${_course.code}',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.amber,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      ),
                      onPressed: () async {
                        await _showQuickAddLectureDialog();
                        if (ctx.mounted) setSheetState(() {});
                      },
                      icon: const Icon(Icons.add_rounded, size: 15),
                      label: const Text('Log Lecture', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: AppColors.borderSubtle),
              Expanded(
                child: _lectures.isEmpty
                    ? Center(
                        child: Text(
                          'No lecture logs recorded for ${_course.code} yet.',
                          style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                        ),
                      )
                    : ListView.separated(
                        controller: sc,
                        padding: const EdgeInsets.all(14),
                        itemCount: _lectures.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final lec = _lectures[idx];
                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceElevated,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        lec.topic.isNotEmpty ? lec.topic : 'Lecture Session',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      DateFormat('d MMM yyyy').format(lec.lectureDate),
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.amber,
                                      ),
                                    ),
                                  ],
                                ),
                                if (lec.lecturerName.isNotEmpty || lec.venue.isNotEmpty) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    [
                                      if (lec.lecturerName.isNotEmpty) lec.lecturerName,
                                      if (lec.venue.isNotEmpty) lec.venue,
                                    ].join(' · '),
                                    style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                                  ),
                                ],
                                if (lec.description.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    lec.description,
                                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.4),
                                  ),
                                ],
                              ],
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

  Future<void> _showQuickAddLectureDialog() async {
    final topicCtrl = TextEditingController();
    final venueCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text('Log ${_course.code} Lecture', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: topicCtrl,
              decoration: const InputDecoration(labelText: 'Lecture Topic *'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: venueCtrl,
              decoration: const InputDecoration(labelText: 'Venue / Lab (Optional)'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: descCtrl,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Key Points / Homework'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              if (topicCtrl.text.trim().isEmpty) return;
              final now = DateTime.now();
              final log = LectureLog(
                id: const Uuid().v4(),
                courseCode: _course.code,
                topic: topicCtrl.text.trim(),
                venue: venueCtrl.text.trim(),
                description: descCtrl.text.trim(),
                lectureDate: now,
                createdAt: now,
                updatedAt: now,
              );
              await DatabaseHelper.instance.insertLectureLog(log, DeviceIdentity.instance.deviceId);
              SyncEngine.instance.triggerQuickSync();
              await _reloadBundle(silent: true);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Save Lecture'),
          ),
        ],
      ),
    );
    topicCtrl.dispose();
    venueCtrl.dispose();
    descCtrl.dispose();
  }
}
