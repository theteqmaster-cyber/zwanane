import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/database/database_helper.dart';
import '../../core/export/zwanane_pdf_generator.dart';
import '../../core/markdown/zwanane_markdown_helper.dart';
import '../../core/markdown/zwanane_markdown_view.dart';
import '../../core/models/course_model.dart';
import '../../core/models/note_model.dart';
import '../../core/theme/theme.dart';
import 'course_management_screen.dart';
import 'note_editor_screen.dart';

class NotakScreen extends StatefulWidget {
  const NotakScreen({super.key});

  @override
  State<NotakScreen> createState() => _NotakScreenState();
}

class _NotakScreenState extends State<NotakScreen> {
  List<NoteModel> _notes = [];
  List<CourseModel> _registeredCourses = [];
  bool _isLoading = true;
  String _searchQuery = '';
  String _selectedCourse = 'All';

  @override
  void initState() {
    super.initState();
    _loadNotes();
  }

  Future<void> _loadNotes() async {
    final notes = await DatabaseHelper.instance.getAllNotes();
    final courses = await DatabaseHelper.instance.getAllCourses();
    if (mounted) {
      setState(() {
        _notes = notes;
        _registeredCourses = courses;
        _isLoading = false;
      });
    }
  }

  List<String> get _courses {
    final set = <String>{'All'};
    for (final c in _registeredCourses) {
      if (c.code.isNotEmpty) set.add(c.code);
    }
    for (final n in _notes) {
      if (n.courseCode.isNotEmpty) set.add(n.courseCode);
    }
    final list = set.toList();
    list.sort((a, b) {
      if (a == 'All') return -1;
      if (b == 'All') return 1;
      return a.compareTo(b);
    });
    return list;
  }

  List<NoteModel> get _filteredNotes {
    return _notes.where((note) {
      final matchesCourse = _selectedCourse == 'All' || note.courseCode == _selectedCourse;
      final query = _searchQuery.toLowerCase();
      final matchesQuery = query.isEmpty ||
          note.title.toLowerCase().contains(query) ||
          note.content.toLowerCase().contains(query) ||
          note.topic.toLowerCase().contains(query) ||
          note.courseCode.toLowerCase().contains(query) ||
          note.lecturer.toLowerCase().contains(query);
      return matchesCourse && matchesQuery;
    }).toList();
  }

  void _openEditor([NoteModel? note]) async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => NoteEditorScreen(note: note)),
    );
    if (result == true || mounted) {
      _loadNotes();
    }
  }

  void _openCourseManagement() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const CourseManagementScreen()),
    );
    if (mounted) {
      _loadNotes();
    }
  }

  Color _getColorForCourse(String code) {
    final found = _registeredCourses.where((c) => c.code.toUpperCase() == code.toUpperCase()).firstOrNull;
    if (found != null) {
      return Color(found.colorValue);
    }
    return AppColors.primary;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          // Search & Filters Header
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            color: AppColors.surface,
            child: Column(
              children: [
                // Search Input with Housekeeping button
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        onChanged: (val) => setState(() => _searchQuery = val),
                        style: const TextStyle(fontSize: 14),
                        decoration: InputDecoration(
                          hintText: 'Search lecture notes, lecturers, topics...',
                          prefixIcon: Icon(Icons.search, size: 20, color: AppColors.textMuted),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear, size: 18),
                                  onPressed: () => setState(() => _searchQuery = ''),
                                )
                              : null,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    // Course Housekeeping Button
                    Material(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        onTap: _openCourseManagement,
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.tune_rounded, size: 18, color: AppColors.mint),
                              SizedBox(width: 6),
                              Text(
                                'Housekeeping',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                // Course Code Filter Chips
                SizedBox(
                  height: 32,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _courses.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, idx) {
                      final course = _courses[idx];
                      final isSelected = course == _selectedCourse;
                      final chipColor = course == 'All' ? AppColors.mint : _getColorForCourse(course);

                      return ChoiceChip(
                        label: Text(course),
                        selected: isSelected,
                        onSelected: (val) {
                          if (val) setState(() => _selectedCourse = course);
                        },
                        selectedColor: chipColor,
                        backgroundColor: AppColors.surfaceElevated,
                        labelStyle: TextStyle(
                          color: isSelected ? Colors.white : AppColors.textSecondary,
                          fontSize: 12,
                          fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                        ),
                        side: BorderSide(
                          color: isSelected ? chipColor : AppColors.border,
                        ),
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),

          // Notes List
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
                : _filteredNotes.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.menu_book_outlined, size: 56, color: AppColors.textMuted),
                            const SizedBox(height: 12),
                            Text(
                              _searchQuery.isNotEmpty || _selectedCourse != 'All'
                                  ? 'No matching notes found'
                                  : 'No lecture notes yet',
                              style: TextStyle(color: AppColors.textSecondary, fontSize: 16),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Tap + New Note to take structured lecture notes',
                              style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                            ),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _loadNotes,
                        color: AppColors.primary,
                        child: ListView.separated(
                          padding: const EdgeInsets.all(16),
                          itemCount: _filteredNotes.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (context, idx) {
                            final note = _filteredNotes[idx];
                            return _buildNoteCard(note);
                          },
                        ),
                      ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('New Note'),
        onPressed: () => _openEditor(),
      ),
    );
  }

  Widget _buildNoteCard(NoteModel note) {
    final mdSummary = ZwananeMarkdownHelper.analyze(note.content);
    final preview = ZwananeMarkdownHelper.toCleanPreview(note.content);

    final badgeColor = note.courseCode.isNotEmpty
        ? _getColorForCourse(note.courseCode)
        : AppColors.primaryLight;

    return InkWell(
      onTap: () => _openEditor(note),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top row: Course Code & Topic
            Row(
              children: [
                if (note.courseCode.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: badgeColor.withValues(alpha: 0.4)),
                    ),
                    child: Text(
                      note.courseCode,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: badgeColor,
                      ),
                    ),
                  ),
                if (note.courseCode.isNotEmpty && note.topic.isNotEmpty)
                  const SizedBox(width: 8),
                if (note.topic.isNotEmpty)
                  Expanded(
                    child: Text(
                      note.topic,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.secondary,
                        fontWeight: FontWeight.w500,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                const Spacer(),
                Text(
                  DateFormat('MMM d, HH:mm').format(note.updatedAt),
                  style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                ),
                const SizedBox(width: 6),
                InkWell(
                  onTap: () async {
                    final bytes = ZwananePdfGenerator.generateNotePdf(note);
                    if (!mounted) return;
                    await ZwananePdfGenerator.exportAndPresentSheet(
                      context: context,
                      pdfBytes: bytes,
                      rawTitle: note.title,
                      documentKind: 'Notak Note',
                    );
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: const Tooltip(
                    message: 'Share / Print PDF',
                    child: Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(
                        Icons.picture_as_pdf_rounded,
                        size: 16,
                        color: AppColors.amber,
                      ),
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 8),

            // Title
            Text(
              note.title,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),

            if (preview.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                preview,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
            ],
            if (mdSummary.hasTables ||
                mdSummary.hasCodeBlocks ||
                mdSummary.hasChecklists) ...[
              const SizedBox(height: 8),
              ZwananeMarkdownBadges(
                summary: mdSummary,
                accentColor: badgeColor,
              ),
            ],

            if (note.lecturer.isNotEmpty || note.tags.isNotEmpty) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  if (note.lecturer.isNotEmpty) ...[
                    Icon(Icons.person_outline, size: 14, color: AppColors.textMuted),
                    const SizedBox(width: 4),
                    Text(
                      note.lecturer,
                      style: TextStyle(fontSize: 11, color: AppColors.textMuted, fontWeight: FontWeight.w500),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      children: note.tags.take(3).map((tag) {
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceElevated,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '#$tag',
                            style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
