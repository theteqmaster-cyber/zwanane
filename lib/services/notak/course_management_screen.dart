import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/database_helper.dart';
import '../../core/models/course_model.dart';
import '../../core/models/lecturer_model.dart';
import '../../core/p2p/sync_engine.dart';
import '../../core/theme/theme.dart';

class CourseManagementScreen extends StatefulWidget {
  final int initialTab;
  const CourseManagementScreen({super.key, this.initialTab = 0});

  @override
  State<CourseManagementScreen> createState() => _CourseManagementScreenState();
}

class _CourseManagementScreenState extends State<CourseManagementScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  List<CourseModel> _courses = [];
  List<LecturerModel> _lecturers = [];
  bool _isLoading = true;
  String _searchQuery = '';
  final Set<String> _expandedCourseIds = {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this, initialIndex: widget.initialTab);
    _loadData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    final courses = await DatabaseHelper.instance.getAllCourses();
    final lecturers = await DatabaseHelper.instance.getAllLecturers();
    if (mounted) {
      setState(() {
        _courses = courses;
        _lecturers = lecturers;
        _isLoading = false;
      });
    }
  }

  List<CourseModel> get _filteredCourses {
    final q = _searchQuery.trim().toLowerCase();
    final filtered = q.isEmpty
        ? List<CourseModel>.from(_courses)
        : _courses.where((c) {
            return c.code.toLowerCase().contains(q) || c.name.toLowerCase().contains(q);
          }).toList();
    // Active courses appear first in priority, followed by inactive courses
    filtered.sort((a, b) {
      if (a.isActive != b.isActive) {
        return a.isActive ? -1 : 1;
      }
      return a.code.compareTo(b.code);
    });
    return filtered;
  }

  List<LecturerModel> get _filteredLecturers {
    final q = _searchQuery.toLowerCase();
    return _lecturers.where((l) {
      final course = _courses.firstWhere(
        (c) => c.id == l.courseId,
        orElse: () => CourseModel(id: '', code: 'Unknown', name: '', createdAt: DateTime.now(), updatedAt: DateTime.now()),
      );
      if (q.isEmpty) return true;
      return l.name.toLowerCase().contains(q) ||
          course.code.toLowerCase().contains(q) ||
          course.name.toLowerCase().contains(q);
    }).toList();
  }

  List<LecturerModel> _getLecturersFor(String courseId) {
    return _lecturers.where((l) => l.courseId == courseId).toList();
  }

  Future<void> _onAddCourse() async {
    final created = await CourseDialogHelper.showAddCourseDialog(context);
    if (created != null && mounted) {
      _loadData();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Course "${created.code}" added successfully!'),
          backgroundColor: AppColors.mint,
        ),
      );
    }
  }

  Future<void> _onEditCourse(CourseModel course) async {
    final updated = await CourseDialogHelper.showAddCourseDialog(context, existingCourse: course);
    if (updated != null && mounted) {
      _loadData();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Course "${updated.code}" updated!'),
          backgroundColor: AppColors.primary,
        ),
      );
    }
  }

  Future<void> _onDeleteCourse(CourseModel course) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: AppColors.error, size: 24),
            const SizedBox(width: 8),
            Text('Delete ${course.code}?'),
          ],
        ),
        content: Text(
          'Are you sure you want to delete course "${course.code} - ${course.name}"? Associated lecturers will also be removed from selection.',
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error, foregroundColor: Colors.white),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await DatabaseHelper.instance.deleteCourse(course.id);
      _loadData();
    }
  }

  Future<void> _onAddLecturer([String? preselectedCourseId]) async {
    final created = await CourseDialogHelper.showAddLecturerDialog(
      context,
      preselectedCourseId: preselectedCourseId,
    );
    if (created != null && mounted) {
      _loadData();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Lecturer "${created.name}" added!'),
          backgroundColor: AppColors.mint,
        ),
      );
    }
  }

  Future<void> _onEditLecturer(LecturerModel lecturer) async {
    final updated = await CourseDialogHelper.showAddLecturerDialog(
      context,
      existingLecturer: lecturer,
    );
    if (updated != null && mounted) {
      _loadData();
    }
  }

  Future<void> _onDeleteLecturer(LecturerModel lecturer) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Delete Lecturer'),
        content: Text('Are you sure you want to remove "${lecturer.name}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error, foregroundColor: Colors.white),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await DatabaseHelper.instance.deleteLecturer(lecturer.id);
      _loadData();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Course & Lecturer Settings', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            Text('Housekeeping to prevent typo duplications', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
          ],
        ),
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppColors.mint,
          unselectedLabelColor: AppColors.textSecondary,
          indicatorColor: AppColors.mint,
          indicatorWeight: 3,
          tabs: [
            Tab(
              icon: const Icon(Icons.school_outlined, size: 20),
              child: Text('Courses (${_courses.length})', style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            Tab(
              icon: const Icon(Icons.people_outline, size: 20),
              child: Text('Lecturers (${_lecturers.length})', style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          // Search Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              decoration: InputDecoration(
                hintText: 'Search courses or lecturers...',
                prefixIcon: Icon(Icons.search, size: 20, color: AppColors.textMuted),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () => setState(() => _searchQuery = ''),
                      )
                    : null,
                isDense: true,
                filled: true,
                fillColor: AppColors.surface,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: AppColors.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: AppColors.border),
                ),
              ),
              onChanged: (val) => setState(() => _searchQuery = val),
            ),
          ),

          // Content
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: AppColors.mint))
                : TabBarView(
                    controller: _tabController,
                    children: [
                      _buildCoursesTab(),
                      _buildLecturersTab(),
                    ],
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.mint,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: AnimatedBuilder(
          animation: _tabController,
          builder: (_, _) => Text(_tabController.index == 0 ? 'New Course' : 'New Lecturer'),
        ),
        onPressed: () {
          if (_tabController.index == 0) {
            _onAddCourse();
          } else {
            _onAddLecturer();
          }
        },
      ),
    );
  }

  Widget _buildCoursesTab() {
    final list = _filteredCourses;
    if (list.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.school_outlined, size: 54, color: AppColors.textMuted),
            const SizedBox(height: 12),
            Text(
              _searchQuery.isNotEmpty ? 'No courses match "$_searchQuery"' : 'No registered courses yet',
              style: TextStyle(fontSize: 15, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 8),
            ElevatedButton.icon(
              onPressed: _onAddCourse,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add First Course'),
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.mint, foregroundColor: Colors.white),
            ),
          ],
        ),
      );
    }

    final activeCount = _courses.where((c) => c.isActive).length;

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: list.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, rawIdx) {
        if (rawIdx == 0) {
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.mint.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.mint.withValues(alpha: 0.28)),
            ),
            child: Row(
              children: [
                const Icon(Icons.spa_rounded, size: 17, color: AppColors.mint),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    '$activeCount active ${activeCount == 1 ? 'module' : 'modules'} shown in Focus Room · Tap any badge below to toggle',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          );
        }
        final idx = rawIdx - 1;
        final course = list[idx];
        final courseLecs = _getLecturersFor(course.id);
        final isExpanded = _expandedCourseIds.contains(course.id);
        final color = Color(course.colorValue);

        return Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            children: [
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                leading: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: color.withValues(alpha: 0.4)),
                  ),
                  child: Text(
                    course.code,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                  ),
                ),
                title: Row(
                  children: [
                    Flexible(
                      child: Text(
                        course.name,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: course.isActive ? AppColors.textPrimary : AppColors.textSecondary,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () async {
                        final nextState = !course.isActive;
                        await DatabaseHelper.instance.setCourseActiveStatus(course.id, nextState);
                        SyncEngine.instance.notifyLocalMutation();
                        SyncEngine.instance.triggerQuickSync();
                        _loadData();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: course.isActive
                              ? AppColors.mint.withValues(alpha: 0.16)
                              : AppColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: course.isActive
                                ? AppColors.mint.withValues(alpha: 0.5)
                                : AppColors.border,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: course.isActive ? AppColors.mint : AppColors.textMuted,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              course.isActive ? 'ACTIVE' : 'INACTIVE',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.bold,
                                color: course.isActive ? AppColors.mint : AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                subtitle: Text(
                  '${courseLecs.length} lecturer${courseLecs.length == 1 ? '' : 's'} assigned • Tap badge to show/hide in Focus Room',
                  style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.person_add_alt_1_outlined, size: 20, color: AppColors.secondary),
                      tooltip: 'Assign Lecturer to ${course.code}',
                      onPressed: () => _onAddLecturer(course.id),
                    ),
                    IconButton(
                      icon: Icon(Icons.edit_outlined, size: 19, color: AppColors.textSecondary),
                      tooltip: 'Edit Course',
                      onPressed: () => _onEditCourse(course),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 19, color: AppColors.error),
                      tooltip: 'Delete Course',
                      onPressed: () => _onDeleteCourse(course),
                    ),
                    IconButton(
                      icon: Icon(
                        isExpanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                        color: AppColors.textMuted,
                      ),
                      onPressed: () {
                        setState(() {
                          if (isExpanded) {
                            _expandedCourseIds.remove(course.id);
                          } else {
                            _expandedCourseIds.add(course.id);
                          }
                        });
                      },
                    ),
                  ],
                ),
              ),

              // Expanded Lecturers List
              if (isExpanded) ...[
                Divider(height: 1, color: AppColors.border),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  color: AppColors.surfaceElevated.withValues(alpha: 0.5),
                  child: courseLecs.isEmpty
                      ? Row(
                          children: [
                            Text(
                              'No lecturers assigned to this course yet.',
                              style: TextStyle(fontSize: 12, color: AppColors.textMuted, fontStyle: FontStyle.italic),
                            ),
                            const Spacer(),
                            TextButton.icon(
                              onPressed: () => _onAddLecturer(course.id),
                              icon: const Icon(Icons.add, size: 16, color: AppColors.mint),
                              label: const Text('Add Lecturer', style: TextStyle(fontSize: 12, color: AppColors.mint)),
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  'ASSIGNED LECTURERS',
                                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textMuted),
                                ),
                                const Spacer(),
                                InkWell(
                                  onTap: () => _onAddLecturer(course.id),
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 2, horizontal: 4),
                                    child: Row(
                                      children: [
                                        Icon(Icons.add, size: 14, color: AppColors.mint),
                                        SizedBox(width: 4),
                                        Text('Add Lecturer', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.mint)),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: courseLecs.map((lec) {
                                return Chip(
                                  backgroundColor: AppColors.surface,
                                  side: BorderSide(color: AppColors.border),
                                  avatar: const Icon(Icons.person, size: 14, color: AppColors.secondary),
                                  label: Text(lec.name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
                                  deleteIcon: Icon(Icons.close, size: 14, color: AppColors.textMuted),
                                  onDeleted: () => _onDeleteLecturer(lec),
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildLecturersTab() {
    final list = _filteredLecturers;
    if (list.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.people_outline, size: 54, color: AppColors.textMuted),
            const SizedBox(height: 12),
            Text(
              _searchQuery.isNotEmpty ? 'No lecturers match "$_searchQuery"' : 'No lecturers registered yet',
              style: TextStyle(fontSize: 15, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 8),
            ElevatedButton.icon(
              onPressed: () => _onAddLecturer(),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add First Lecturer'),
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.mint, foregroundColor: Colors.white),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: list.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, idx) {
        final lec = list[idx];
        final course = _courses.firstWhere(
          (c) => c.id == lec.courseId,
          orElse: () => CourseModel(id: '', code: 'General', name: 'General', createdAt: DateTime.now(), updatedAt: DateTime.now()),
        );
        final color = Color(course.colorValue);

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: color.withValues(alpha: 0.15),
                child: Icon(Icons.person, size: 20, color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      lec.name,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            course.code,
                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color),
                          ),
                        ),
                        if (course.name.isNotEmpty && course.name != course.code) ...[
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              course.name,
                              style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (lec.officeOrEmail.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        lec.officeOrEmail,
                        style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                icon: Icon(Icons.edit_outlined, size: 18, color: AppColors.textSecondary),
                onPressed: () => _onEditLecturer(lec),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.error),
                onPressed: () => _onDeleteLecturer(lec),
              ),
            ],
          ),
        );
      },
    );
  }
}

class CourseDialogHelper {
  static const List<int> palette = [
    0xFF6366F1, // Indigo
    0xFF00B786, // Mint
    0xFF06B6D4, // Cyan
    0xFFF59E0B, // Amber
    0xFFEC4899, // Pink
    0xFFA855F7, // Purple
    0xFF3B82F6, // Blue
    0xFF10B981, // Emerald
  ];

  static Future<CourseModel?> showAddCourseDialog(
    BuildContext context, {
    CourseModel? existingCourse,
    String? initialCode,
  }) async {
    final codeCtrl = TextEditingController(text: existingCourse?.code ?? initialCode ?? '');
    final nameCtrl = TextEditingController(text: existingCourse?.name ?? '');
    int selectedColor = existingCourse?.colorValue ?? palette[0];
    bool isActive = existingCourse?.isActive ?? true;
    String? errorText;

    return showDialog<CourseModel>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: AppColors.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              const Icon(Icons.school, color: AppColors.mint, size: 22),
              const SizedBox(width: 8),
              Text(existingCourse == null ? 'Add New Course' : 'Edit Course', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('COURSE CODE', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textMuted)),
                const SizedBox(height: 6),
                TextField(
                  controller: codeCtrl,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    hintText: 'e.g. TEXPO 26 or SCS 2203',
                    isDense: true,
                    errorText: errorText,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onChanged: (_) {
                    if (errorText != null) setDlgState(() => errorText = null);
                  },
                ),
                const SizedBox(height: 12),
                Text('COURSE TITLE / DESCRIPTION', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textMuted)),
                const SizedBox(height: 6),
                TextField(
                  controller: nameCtrl,
                  decoration: InputDecoration(
                    hintText: 'e.g. Textile Technology',
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
                const SizedBox(height: 14),
                Text('ACCENT COLOR', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textMuted)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: palette.map((colVal) {
                    final isSel = selectedColor == colVal;
                    return GestureDetector(
                      onTap: () => setDlgState(() => selectedColor = colVal),
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: Color(colVal),
                          shape: BoxShape.circle,
                          border: isSel ? Border.all(color: Colors.white, width: 3) : null,
                          boxShadow: isSel ? [const BoxShadow(color: Colors.black26, blurRadius: 4)] : null,
                        ),
                        child: isSel ? const Icon(Icons.check, size: 18, color: Colors.white) : null,
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  activeTrackColor: AppColors.mint.withValues(alpha: 0.45),
                  activeThumbColor: AppColors.mint,
                  title: Text(
                    'Active Semester Course',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                  ),
                  subtitle: Text(
                    'Show in Focus Room & prioritize at the top of Ulwazi & LTrack',
                    style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                  ),
                  value: isActive,
                  onChanged: (val) => setDlgState(() => isActive = val),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final code = codeCtrl.text.trim().toUpperCase();
                if (code.isEmpty) {
                  setDlgState(() => errorText = 'Please enter a course code');
                  return;
                }
                final name = nameCtrl.text.trim().isNotEmpty ? nameCtrl.text.trim() : code;

                final now = DateTime.now();
                final model = existingCourse != null
                    ? existingCourse.copyWith(code: code, name: name, colorValue: selectedColor, isActive: isActive, updatedAt: now)
                    : CourseModel(
                        id: 'c_${const Uuid().v4().substring(0, 8)}',
                        code: code,
                        name: name,
                        colorValue: selectedColor,
                        isActive: isActive,
                        createdAt: now,
                        updatedAt: now,
                      );

                if (existingCourse != null) {
                  await DatabaseHelper.instance.updateCourse(model);
                } else {
                  await DatabaseHelper.instance.insertCourse(model);
                }

                if (ctx.mounted) Navigator.pop(ctx, model);
              },
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.mint, foregroundColor: Colors.white),
              child: Text(existingCourse == null ? 'Save Course' : 'Update Course'),
            ),
          ],
        ),
      ),
    );
  }

  static Future<LecturerModel?> showAddLecturerDialog(
    BuildContext context, {
    String? preselectedCourseId,
    LecturerModel? existingLecturer,
  }) async {
    final courses = await DatabaseHelper.instance.getAllCourses();
    if (courses.isEmpty) {
      if (!context.mounted) return null;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please add at least one course before assigning lecturers.')),
      );
      return null;
    }

    String chosenCourseId = preselectedCourseId ?? existingLecturer?.courseId ?? courses.first.id;
    if (!courses.any((c) => c.id == chosenCourseId)) {
      chosenCourseId = courses.first.id;
    }

    final nameCtrl = TextEditingController(text: existingLecturer?.name ?? '');
    final officeCtrl = TextEditingController(text: existingLecturer?.officeOrEmail ?? '');
    String? errorText;

    if (!context.mounted) return null;

    return showDialog<LecturerModel>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: AppColors.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              const Icon(Icons.person_add, color: AppColors.mint, size: 22),
              const SizedBox(width: 8),
              Text(existingLecturer == null ? 'Add Lecturer' : 'Edit Lecturer', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('ASSIGN TO COURSE', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textMuted)),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: chosenCourseId,
                      isExpanded: true,
                      items: courses.map((c) {
                        return DropdownMenuItem(
                          value: c.id,
                          child: Text('${c.code}  •  ${c.name}', style: const TextStyle(fontSize: 13)),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) setDlgState(() => chosenCourseId = val);
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text('LECTURER NAME', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textMuted)),
                const SizedBox(height: 6),
                TextField(
                  controller: nameCtrl,
                  decoration: InputDecoration(
                    hintText: 'e.g. Dr. Moyo or Prof. Smith',
                    isDense: true,
                    errorText: errorText,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onChanged: (_) {
                    if (errorText != null) setDlgState(() => errorText = null);
                  },
                ),
                const SizedBox(height: 12),
                Text('OFFICE / CONTACT (OPTIONAL)', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textMuted)),
                const SizedBox(height: 6),
                TextField(
                  controller: officeCtrl,
                  decoration: InputDecoration(
                    hintText: 'e.g. Room 402 or ext 224',
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) {
                  setDlgState(() => errorText = 'Please enter a lecturer name');
                  return;
                }

                final now = DateTime.now();
                final model = existingLecturer != null
                    ? existingLecturer.copyWith(courseId: chosenCourseId, name: name, officeOrEmail: officeCtrl.text.trim(), updatedAt: now)
                    : LecturerModel(
                        id: 'l_${const Uuid().v4().substring(0, 8)}',
                        courseId: chosenCourseId,
                        name: name,
                        officeOrEmail: officeCtrl.text.trim(),
                        createdAt: now,
                        updatedAt: now,
                      );

                if (existingLecturer != null) {
                  await DatabaseHelper.instance.updateLecturer(model);
                } else {
                  await DatabaseHelper.instance.insertLecturer(model);
                }

                if (ctx.mounted) Navigator.pop(ctx, model);
              },
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.mint, foregroundColor: Colors.white),
              child: Text(existingLecturer == null ? 'Save Lecturer' : 'Update Lecturer'),
            ),
          ],
        ),
      ),
    );
  }
}
