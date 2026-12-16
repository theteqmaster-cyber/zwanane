import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/database_helper.dart';
import '../../core/export/zwanane_pdf_generator.dart';
import '../../core/markdown/markdown_aware_text_controller.dart';
import '../../core/markdown/zwanane_markdown_helper.dart';
import '../../core/markdown/zwanane_markdown_view.dart';
import '../../core/models/course_model.dart';
import '../../core/models/lecture_log_model.dart';
import '../../core/models/lecturer_model.dart';
import '../../core/models/note_model.dart';
import '../../core/p2p/device_identity.dart';
import '../../core/theme/theme.dart';
import 'course_management_screen.dart';
import '../timio/analytics/timio_analytics_service.dart';
import 'widgets/diary_paper_background.dart';

class NoteEditorScreen extends StatefulWidget {
  final NoteModel? note;

  const NoteEditorScreen({super.key, this.note});

  @override
  State<NoteEditorScreen> createState() => _NoteEditorScreenState();
}

class _NoteEditorScreenState extends State<NoteEditorScreen> {
  late final TextEditingController _titleController;
  late final MarkdownAwareTextController _contentController;
  late final TextEditingController _topicController;
  late final TextEditingController _tagsController;
  final ScrollController _bodyScrollController = ScrollController();
  final ScrollController _previewScrollController = ScrollController();
  final FocusNode _contentFocusNode = FocusNode();

  List<CourseModel> _courses = [];
  List<LecturerModel> _allLecturers = [];
  String? _selectedCourseCode;
  String? _selectedLecturer;

  late String _noteId;
  late DateTime _createdAt;
  bool _isNewNote = true;
  bool _hasMarkdown = false;
  bool _isPreviewMode = false;
  bool _showAiPasteBanner = false;
  bool _showRuledLines = true;
  bool _isSaving = false;
  DateTime? _lastSavedAt;
  Timer? _debounceTimer;

  @override
  void initState() {
    super.initState();
    if (widget.note != null) {
      _isNewNote = false;
      _noteId = widget.note!.id;
      _createdAt = widget.note!.createdAt;
      _titleController = TextEditingController(text: widget.note!.title);
      _contentController = MarkdownAwareTextController(
        text: widget.note!.content,
        preserveLineHeight: true,
      );
      _topicController = TextEditingController(text: widget.note!.topic);
      _tagsController = TextEditingController(text: widget.note!.tags.join(', '));
      _selectedCourseCode = widget.note!.courseCode.trim().isNotEmpty
          ? widget.note!.courseCode.trim().toUpperCase()
          : null;
      _selectedLecturer = widget.note!.lecturer.trim().isNotEmpty
          ? widget.note!.lecturer.trim()
          : null;
      _hasMarkdown = ZwananeMarkdownHelper.hasRichMarkdown(widget.note!.content);
      _isPreviewMode = _hasMarkdown;
    } else {
      _noteId = const Uuid().v4();
      _createdAt = DateTime.now();
      _titleController = TextEditingController();
      _contentController = MarkdownAwareTextController(
        preserveLineHeight: true,
      );
      _topicController = TextEditingController();
      _tagsController = TextEditingController();
    }

    _titleController.addListener(_onTextChanged);
    _contentController.addListener(_onContentChanged);
    _topicController.addListener(_onTextChanged);
    _tagsController.addListener(_onTextChanged);

    _loadCoursesAndLecturers();
  }

  Future<void> _loadCoursesAndLecturers() async {
    final courses = await DatabaseHelper.instance.getAllCourses();
    final lecturers = await DatabaseHelper.instance.getAllLecturers();
    final linkedLecture = await DatabaseHelper.instance.getLectureLogById('ltrack_$_noteId');
    if (mounted) {
      setState(() {
        // Prioritize active courses first
        courses.sort((a, b) {
          if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
          return a.code.compareTo(b.code);
        });
        _courses = courses;
        _allLecturers = lecturers;

        if (linkedLecture != null && _tagsController.text.trim().isEmpty) {
          _tagsController.text = linkedLecture.topic;
        }

        // If existing note courseCode isn't in courses list yet, auto-match or keep
        if (_selectedCourseCode != null && _selectedCourseCode!.isNotEmpty) {
          final exists = _courses.any((c) => c.code.toUpperCase() == _selectedCourseCode);
          if (!exists) {
            // Keep it visible as custom or auto-select closest
            final found = _courses.where((c) => c.code.replaceAll(' ', '').toUpperCase() == _selectedCourseCode!.replaceAll(' ', '').toUpperCase()).firstOrNull;
            if (found != null) {
              _selectedCourseCode = found.code;
            }
          }
        }
      });
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _bodyScrollController.dispose();
    _previewScrollController.dispose();
    _contentFocusNode.dispose();
    _titleController.dispose();
    _contentController.dispose();
    _topicController.dispose();
    _tagsController.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 400), () {
      _saveNote();
    });
  }

  void _onContentChanged() {
    final detected = ZwananeMarkdownHelper.hasRichMarkdown(_contentController.text);
    if (detected != _hasMarkdown) {
      setState(() {
        if (!_hasMarkdown && detected && !_isPreviewMode) {
          _showAiPasteBanner = true;
        }
        _hasMarkdown = detected;
        if (!detected) {
          _showAiPasteBanner = false;
          _isPreviewMode = false;
        }
      });
    }
    _onTextChanged();
  }

  void _enterEditMode({bool moveCursorToEnd = false}) {
    setState(() {
      _isPreviewMode = false;
      _showAiPasteBanner = false;
    });
    if (moveCursorToEnd) {
      _contentController.selection = TextSelection.collapsed(
        offset: _contentController.text.length,
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _contentFocusNode.requestFocus();
    });
  }

  void _enterCleanView() {
    setState(() {
      _isPreviewMode = true;
      _showAiPasteBanner = false;
    });
  }

  void _toggleChecklistLine(int lineIndex) {
    final updated = ZwananeMarkdownHelper.toggleCheckboxAtLine(
      _contentController.text,
      lineIndex,
    );
    if (updated == _contentController.text) return;
    _contentController.text = updated;
    _debounceTimer?.cancel();
    setState(() {});
    _saveNote();
  }

  void _tidyAiPaste() {
    final cleaned = ZwananeMarkdownHelper.tidyAiPaste(_contentController.text);
    if (cleaned != _contentController.text) {
      _contentController.text = cleaned;
      _saveNote();
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tidied AI formatting & table spacing'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  CourseModel? get _currentCourse {
    if (_selectedCourseCode == null) return null;
    return _courses.where((c) => c.code.toUpperCase() == _selectedCourseCode!.toUpperCase()).firstOrNull;
  }

  List<LecturerModel> get _availableLecturersForSelectedCourse {
    final cur = _currentCourse;
    if (cur == null) return _allLecturers;
    return _allLecturers.where((l) => l.courseId == cur.id).toList();
  }

  Future<void> _quickAddCourse() async {
    final created = await CourseDialogHelper.showAddCourseDialog(context);
    if (created != null && mounted) {
      await _loadCoursesAndLecturers();
      setState(() {
        _selectedCourseCode = created.code;
        _selectedLecturer = null;
      });
      _saveNote();
    }
  }

  Future<void> _quickAddLecturer() async {
    final curCourse = _currentCourse;
    final created = await CourseDialogHelper.showAddLecturerDialog(
      context,
      preselectedCourseId: curCourse?.id,
    );
    if (created != null && mounted) {
      await _loadCoursesAndLecturers();
      setState(() {
        _selectedLecturer = created.name;
      });
      _saveNote();
    }
  }

  Future<void> _saveNote({bool showFeedback = false}) async {
    final title = _titleController.text.trim();
    final content = _contentController.text.trim();
    final ltrackTitle = _tagsController.text.trim();
    final venue = _topicController.text.trim();

    // If completely blank and new, don't persist
    if (title.isEmpty && content.isEmpty && ltrackTitle.isEmpty && _isNewNote) {
      return;
    }

    setState(() {
      _isSaving = true;
    });

    final effectiveTitle = title.isNotEmpty
        ? title
        : (ltrackTitle.isNotEmpty ? ltrackTitle : 'Untitled Note');

    final note = NoteModel(
      id: _noteId,
      title: effectiveTitle,
      content: content,
      courseCode: _selectedCourseCode ?? '',
      topic: venue,
      lecturer: _selectedLecturer ?? '',
      tags: ltrackTitle.isNotEmpty ? [ltrackTitle] : const [],
      createdAt: _createdAt,
      updatedAt: DateTime.now(),
    );

    final deviceId = DeviceIdentity.instance.deviceId;
    await DatabaseHelper.instance.upsertNote(note, deviceId);
    TimioAnalyticsService.instance.logAppActivity(
      tool: 'notak',
      action: 'note_write',
      courseCode: note.courseCode,
      targetId: note.id,
      targetTitle: note.title,
    );

    // Auto-save to LTrack whenever LTrack Title is entered
    if (ltrackTitle.isNotEmpty) {
      final ltrackId = 'ltrack_$_noteId';
      final courseForLTrack = (_selectedCourseCode != null && _selectedCourseCode!.trim().isNotEmpty)
          ? _selectedCourseCode!.trim()
          : 'GENERAL';
      final existingLTrack = await DatabaseHelper.instance.getLectureLogById(ltrackId);
      if (existingLTrack != null) {
        final updatedLog = existingLTrack.copyWith(
          courseCode: courseForLTrack,
          topic: ltrackTitle,
          description: existingLTrack.description, // Preserve human summary; do not dump raw note content
          venue: venue,
          lecturerName: _selectedLecturer ?? '',
          lectureDate: _createdAt,
          updatedAt: DateTime.now(),
        );
        await DatabaseHelper.instance.updateLectureLog(updatedLog, deviceId);
      } else {
        final newLog = LectureLog(
          id: ltrackId,
          courseCode: courseForLTrack,
          topic: ltrackTitle,
          description: '', // Left empty for human synthesis in LTrack; not raw note dump
          venue: venue,
          lecturerName: _selectedLecturer ?? '',
          lectureDate: _createdAt,
          createdAt: _createdAt,
          updatedAt: DateTime.now(),
        );
        await DatabaseHelper.instance.insertLectureLog(newLog, deviceId);
      }
    }

    if (mounted) {
      setState(() {
        _isSaving = false;
        _isNewNote = false;
        _lastSavedAt = DateTime.now();
      });
      if (showFeedback) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Note saved to ~/Zwanane/notes/${note.title}.md and synced!'),
            backgroundColor: AppColors.okumPurple,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  Future<void> _exportNotePdf() async {
    await _saveNote();
    final title = _titleController.text.trim().isEmpty
        ? 'Untitled Lecture Note'
        : _titleController.text.trim();
    final tags = _tagsController.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final note = NoteModel(
      id: _noteId,
      title: title,
      content: _contentController.text,
      courseCode: _selectedCourseCode ?? '',
      topic: _topicController.text.trim(),
      lecturer: _selectedLecturer ?? '',
      tags: tags,
      createdAt: _createdAt,
      updatedAt: DateTime.now(),
    );
    final bytes = ZwananePdfGenerator.generateNotePdf(note);
    if (!mounted) return;
    await ZwananePdfGenerator.exportAndPresentSheet(
      context: context,
      pdfBytes: bytes,
      rawTitle: title,
      documentKind: 'Notak Note',
    );
  }

  Future<void> _deleteNote() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Delete Note'),
        content: const Text('Are you sure you want to delete this lecture note? It will be removed across all synced devices.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel', style: TextStyle(color: AppColors.textMuted)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      final deviceId = DeviceIdentity.instance.deviceId;
      await DatabaseHelper.instance.softDeleteNote(_noteId, deviceId);
      if (mounted) {
        Navigator.pop(context, true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentCourse = _currentCourse;
    final availableLecturers = _availableLecturersForSelectedCourse;
    final courseColor = currentCourse != null ? Color(currentCourse.colorValue) : AppColors.primaryLight;
    final isCompactBar = MediaQuery.sizeOf(context).width < 540;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        titleSpacing: isCompactBar ? 4 : null,
        title: Text(
          _isNewNote ? 'New Note' : 'Note',
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: isCompactBar ? 15 : 16),
        ),
        actions: [
          // Save status indicator
          if (!isCompactBar)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8.0),
              child: Center(
                child: _isSaving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primaryLight),
                      )
                    : Text(
                        _lastSavedAt != null
                            ? 'Saved ${DateFormat('HH:mm:ss').format(_lastSavedAt!)}'
                            : '',
                        style: const TextStyle(fontSize: 11, color: AppColors.success),
                      ),
              ),
            )
          else if (_isSaving)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: Center(
                child: SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primaryLight),
                ),
              ),
            ),
          // Smart Auto-Detected Clean / Edit Toggle (ONLY shown when AI Markdown is caught!)
          if (_hasMarkdown)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
              child: InkWell(
                key: const Key('notak_markdown_mode_toggle'),
                onTap: () {
                  if (_isPreviewMode) {
                    _enterEditMode();
                  } else {
                    _enterCleanView();
                  }
                },
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: isCompactBar ? 8 : 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: _isPreviewMode
                        ? courseColor.withValues(alpha: 0.16)
                        : AppColors.mint.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: _isPreviewMode
                          ? courseColor.withValues(alpha: 0.45)
                          : AppColors.mint.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _isPreviewMode
                            ? Icons.edit_rounded
                            : Icons.auto_awesome_rounded,
                        size: 14,
                        color: _isPreviewMode ? courseColor : AppColors.mint,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _isPreviewMode ? 'Edit' : 'Done',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: _isPreviewMode ? courseColor : AppColors.mint,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (!isCompactBar) ...[
            // Tidy AI Paste action (only shown when editing detected Markdown)
            if (_hasMarkdown && !_isPreviewMode)
              IconButton(
                tooltip: 'Tidy AI Paste Formatting',
                icon: const Icon(
                  Icons.cleaning_services_rounded,
                  color: AppColors.mint,
                  size: 18,
                ),
                onPressed: _tidyAiPaste,
              ),
            // Manage Courses / Housekeeping
            IconButton(
              tooltip: 'Course & Lecturer Settings',
              icon: const Icon(Icons.school_outlined, color: AppColors.mint),
              onPressed: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const CourseManagementScreen()),
                );
                _loadCoursesAndLecturers();
              },
            ),
            // Manual Save Button
            IconButton(
              tooltip: 'Save Note to ~/Zwanane/notes/',
              icon: const Icon(Icons.save_outlined, color: AppColors.okumPurpleLight),
              onPressed: () => _saveNote(showFeedback: true),
            ),
            // Print-Ready PDF Export / Share Button
            IconButton(
              tooltip: 'Share / Print PDF',
              icon: const Icon(Icons.picture_as_pdf_rounded, color: AppColors.amber),
              onPressed: _exportNotePdf,
            ),
            // Smart Notebook Ruled Lines Toggle
            IconButton(
              tooltip: _showRuledLines ? 'Hide Notebook Lines' : 'Show Notebook Lines',
              icon: Icon(
                _showRuledLines
                    ? Icons.format_align_justify_rounded
                    : Icons.crop_portrait_rounded,
                color: _showRuledLines ? AppColors.cyan : AppColors.textMuted,
                size: 19,
              ),
              onPressed: () => setState(() => _showRuledLines = !_showRuledLines),
            ),
            // Delete button
            if (!_isNewNote)
              IconButton(
                tooltip: 'Delete Note',
                icon: const Icon(Icons.delete_outline, color: AppColors.error),
                onPressed: _deleteNote,
              ),
          ] else ...[
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Save Note',
              icon: const Icon(Icons.save_outlined, color: AppColors.okumPurpleLight, size: 20),
              onPressed: () => _saveNote(showFeedback: true),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Share / Print PDF',
              icon: const Icon(Icons.picture_as_pdf_rounded, color: AppColors.amber, size: 20),
              onPressed: _exportNotePdf,
            ),
            PopupMenuButton<String>(
              icon: Icon(Icons.more_vert_rounded, color: AppColors.textSecondary, size: 20),
              color: AppColors.surface,
              onSelected: (choice) async {
                if (choice == 'lines') {
                  setState(() => _showRuledLines = !_showRuledLines);
                } else if (choice == 'tidy') {
                  _tidyAiPaste();
                } else if (choice == 'courses') {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const CourseManagementScreen()),
                  );
                  _loadCoursesAndLecturers();
                } else if (choice == 'delete') {
                  _deleteNote();
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'lines',
                  child: Row(
                    children: [
                      Icon(
                        _showRuledLines
                            ? Icons.crop_portrait_rounded
                            : Icons.format_align_justify_rounded,
                        size: 17,
                        color: AppColors.cyan,
                      ),
                      const SizedBox(width: 8),
                      Text(_showRuledLines ? 'Hide Notebook Lines' : 'Show Notebook Lines'),
                    ],
                  ),
                ),
                if (_hasMarkdown && !_isPreviewMode)
                  const PopupMenuItem(
                    value: 'tidy',
                    child: Row(
                      children: [
                        Icon(Icons.cleaning_services_rounded, size: 17, color: AppColors.mint),
                        SizedBox(width: 8),
                        Text('Tidy AI Paste Formatting'),
                      ],
                    ),
                  ),
                const PopupMenuItem(
                  value: 'courses',
                  child: Row(
                    children: [
                      Icon(Icons.school_outlined, size: 17, color: AppColors.mint),
                      SizedBox(width: 8),
                      Text('Course & Lecturer Settings'),
                    ],
                  ),
                ),
                if (!_isNewNote)
                  const PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(Icons.delete_outline, size: 17, color: AppColors.error),
                        SizedBox(width: 8),
                        Text('Delete Note', style: TextStyle(color: AppColors.error)),
                      ],
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          // Metadata bar with Course & Lecturer dropdown pickers
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.surface,
              border: Border(bottom: BorderSide(color: AppColors.border)),
            ),
            child: Column(
              children: [
                // Row 1: Course Dropdown + Topic input
                Row(
                  children: [
                    // Course Dropdown Selector
                    Expanded(
                      flex: 5,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: _selectedCourseCode != null ? courseColor.withValues(alpha: 0.5) : AppColors.border,
                          ),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: (_selectedCourseCode != null &&
                                    (_courses.any((c) => c.code.toUpperCase() == _selectedCourseCode!.toUpperCase()) ||
                                     _selectedCourseCode!.isNotEmpty))
                                ? _selectedCourseCode
                                : null,
                            hint: Row(
                              children: [
                                Icon(Icons.school, size: 16, color: AppColors.textMuted),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'Select Course...',
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                                  ),
                                ),
                              ],
                            ),
                            isExpanded: true,
                            dropdownColor: AppColors.surface,
                            icon: Icon(Icons.keyboard_arrow_down, size: 18, color: AppColors.textSecondary),
                            onChanged: (val) {
                              if (val == '__ADD_NEW__') {
                                _quickAddCourse();
                              } else {
                                setState(() {
                                  _selectedCourseCode = val;
                                  // Reset lecturer if current lecturer doesn't belong to the newly selected course
                                  if (_selectedLecturer != null) {
                                    final currentCourseId = _courses.firstWhere((c) => c.code == val, orElse: () => _courses.first).id;
                                    final belongs = _allLecturers.any((l) => l.courseId == currentCourseId && l.name == _selectedLecturer);
                                    if (!belongs) {
                                      _selectedLecturer = null;
                                    }
                                  }
                                });
                                _onTextChanged();
                              }
                            },
                            items: [
                              ..._courses.map((c) {
                                final cCol = Color(c.colorValue);
                                return DropdownMenuItem<String>(
                                  value: c.code,
                                  child: Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: cCol.withValues(alpha: 0.15),
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          c.code,
                                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: cCol),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          c.name,
                                          style: TextStyle(fontSize: 12, color: AppColors.textPrimary),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }),
                              // Fallback for custom legacy course
                              if (_selectedCourseCode != null &&
                                  !_courses.any((c) => c.code.toUpperCase() == _selectedCourseCode!.toUpperCase()))
                                DropdownMenuItem<String>(
                                  value: _selectedCourseCode,
                                  child: Text(
                                    '${_selectedCourseCode!} (Custom)',
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.secondary),
                                  ),
                                ),
                              const DropdownMenuItem<String>(
                                value: '__ADD_NEW__',
                                child: Row(
                                  children: [
                                    Icon(Icons.add_circle_outline, size: 16, color: AppColors.mint),
                                    SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        '+ Add New Course...',
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.mint),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    // Venue Input
                    Expanded(
                      flex: 5,
                      child: TextField(
                        controller: _topicController,
                        style: const TextStyle(fontSize: 13),
                        decoration: InputDecoration(
                          hintText: 'Venue (e.g. Lab 4 / LH 2)',
                          prefixIcon: Icon(Icons.location_on_outlined, size: 15, color: AppColors.textMuted),
                          prefixIconConstraints: BoxConstraints(minWidth: 30, minHeight: 0),
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Row 2: Lecturer Dropdown + LTrack Title input
                Row(
                  children: [
                    // Lecturer Dropdown Selector
                    Expanded(
                      flex: 5,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: (_selectedLecturer != null &&
                                    (availableLecturers.any((l) => l.name == _selectedLecturer) ||
                                     _selectedLecturer!.isNotEmpty))
                                ? _selectedLecturer
                                : null,
                            hint: Row(
                              children: [
                                Icon(Icons.person_outline, size: 16, color: AppColors.textMuted),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'Select Lecturer...',
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                                  ),
                                ),
                              ],
                            ),
                            isExpanded: true,
                            dropdownColor: AppColors.surface,
                            icon: Icon(Icons.keyboard_arrow_down, size: 18, color: AppColors.textSecondary),
                            onChanged: (val) {
                              if (val == '__ADD_NEW_LEC__') {
                                _quickAddLecturer();
                              } else if (val == '__CLEAR_LEC__') {
                                setState(() => _selectedLecturer = null);
                                _onTextChanged();
                              } else {
                                setState(() => _selectedLecturer = val);
                                _onTextChanged();
                              }
                            },
                            items: [
                              if (_selectedLecturer != null)
                                DropdownMenuItem<String>(
                                  value: '__CLEAR_LEC__',
                                  child: Row(
                                    children: [
                                      Icon(Icons.close, size: 14, color: AppColors.textMuted),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          '(No Lecturer)',
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ...availableLecturers.map((l) {
                                return DropdownMenuItem<String>(
                                  value: l.name,
                                  child: Row(
                                    children: [
                                      const Icon(Icons.person, size: 14, color: AppColors.secondary),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          l.name,
                                          style: TextStyle(fontSize: 12, color: AppColors.textPrimary),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }),
                              // Legacy or custom lecturer
                              if (_selectedLecturer != null &&
                                  !availableLecturers.any((l) => l.name == _selectedLecturer))
                                DropdownMenuItem<String>(
                                  value: _selectedLecturer,
                                  child: Text(
                                    '${_selectedLecturer!} (Custom)',
                                    style: TextStyle(fontSize: 12, color: AppColors.textPrimary),
                                  ),
                                ),
                              DropdownMenuItem<String>(
                                value: '__ADD_NEW_LEC__',
                                child: Row(
                                  children: [
                                    const Icon(Icons.person_add_alt_1_outlined, size: 15, color: AppColors.mint),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        currentCourse != null ? '+ Add Lecturer for ${currentCourse.code}...' : '+ Add Lecturer...',
                                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.mint),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    // LTrack Title Input (Auto-saves lecture entry to LTrack)
                    Expanded(
                      flex: 5,
                      child: TextField(
                        controller: _tagsController,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                        decoration: const InputDecoration(
                          hintText: 'LTrack Title (e.g. Divide & Conquer Lec 4)',
                          prefixIcon: Icon(Icons.history_edu_rounded, size: 16, color: AppColors.mint),
                          prefixIconConstraints: BoxConstraints(minWidth: 30, minHeight: 0),
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Title input
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: TextField(
              controller: _titleController,
              style: TextStyle(
                fontFamily: 'PatrickHand',
                fontSize: 24,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
              decoration: InputDecoration(
                hintText: 'Note Title...',
                hintStyle: TextStyle(
                  fontFamily: 'PatrickHand',
                  fontSize: 22,
                  color: AppColors.textMuted,
                ),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                contentPadding: EdgeInsets.symmetric(vertical: 6),
              ),
            ),
          ),

          Divider(height: 1, color: AppColors.border),

          // Non-intrusive live AI-Markdown detection banner when pasting into a handwritten note
          if (_showAiPasteBanner && !_isPreviewMode)
            Container(
              key: const Key('notak_ai_paste_banner'),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: courseColor.withValues(alpha: 0.12),
                border: Border(
                  bottom: BorderSide(color: courseColor.withValues(alpha: 0.28)),
                ),
              ),
              child: Row(
                children: [
                  Icon(Icons.auto_awesome_rounded, size: 15, color: courseColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'AI Markdown detected — render clean without raw hashes & broken tables?',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    style: TextButton.styleFrom(
                      backgroundColor: courseColor.withValues(alpha: 0.2),
                      foregroundColor: courseColor,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: _enterCleanView,
                    child: const Text(
                      'Render Clean',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    icon: Icon(Icons.close_rounded, size: 15, color: AppColors.textMuted),
                    onPressed: () => setState(() => _showAiPasteBanner = false),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                  ),
                ],
              ),
            ),

          // Content editor / Smart Notak Paper Renderer on scroll-synced Ruled Diary Paper
          Expanded(
            child: DiaryPaperBackground(
              lineHeight: 28.0,
              leftMarginOffset: 44.0,
              topOffset: 4.0,
              showRuledLines: _showRuledLines,
              scrollController: _isPreviewMode
                  ? _previewScrollController
                  : _bodyScrollController,
              child: (_isPreviewMode && _hasMarkdown)
                  ? ZwananeMarkdownView(
                      key: const Key('notak_markdown_clean_view'),
                      data: _contentController.text,
                      variant: ZwananeMarkdownVariant.notakPaper,
                      accentColor: courseColor,
                      scrollable: true,
                      scrollController: _previewScrollController,
                      padding: const EdgeInsets.fromLTRB(52, 8, 18, 36),
                      onToggleCheckbox: _toggleChecklistLine,
                      onRequestEdit: () => _enterEditMode(moveCursorToEnd: true),
                      showContinueWritingHint: true,
                    )
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(52, 4, 16, 16),
                      child: TextField(
                        key: const Key('notak_editor_diary_field'),
                        controller: _contentController,
                        focusNode: _contentFocusNode,
                        scrollController: _bodyScrollController,
                        maxLines: null,
                        expands: true,
                        textAlignVertical: TextAlignVertical.top,
                        strutStyle: const StrutStyle(
                          fontFamily: 'PatrickHand',
                          fontSize: 18,
                          height: 28.0 / 18.0,
                          forceStrutHeight: true,
                        ),
                        style: TextStyle(
                          fontFamily: 'PatrickHand',
                          fontSize: 18,
                          color: AppColors.textPrimary,
                          height: 28.0 / 18.0,
                          letterSpacing: 0.2,
                        ),
                        decoration: InputDecoration(
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                          hintText: 'Start writing lecture notes...',
                          hintStyle: TextStyle(
                            fontFamily: 'PatrickHand',
                            fontSize: 17,
                            color: AppColors.textMuted,
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                        ),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
