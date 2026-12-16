import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/models/course_model.dart';
import '../../../core/models/lecture_log_model.dart';
import '../../../core/models/study_log_model.dart';
import '../../../core/p2p/sync_engine.dart';
import '../../../core/theme/theme.dart';
import '../../notak/course_management_screen.dart';
import 'widgets/study_graph_painter.dart';

class AcademicTrackerScreen extends StatefulWidget {
  final String? initialCourseCode;
  final int initialTab;

  const AcademicTrackerScreen({
    super.key,
    this.initialCourseCode,
    this.initialTab = 0,
  });

  @override
  State<AcademicTrackerScreen> createState() => _AcademicTrackerScreenState();
}

class _AcademicTrackerScreenState extends State<AcademicTrackerScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  bool _isLoading = true;

  // LTrack Data
  List<CourseModel> _allCourses = [];
  List<LectureLog> _lectureLogs = [];
  String _selectedLTrackCourse = 'All';

  // STrack Data
  Map<String, dynamic> _studyAnalytics = {};
  String _selectedSTrackTimeframe = 'daily'; // 'daily', 'weekly', 'monthly'

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 1),
    );
    if (widget.initialCourseCode != null && widget.initialCourseCode!.isNotEmpty) {
      _selectedLTrackCourse = widget.initialCourseCode!;
    }
    _loadAllData();
    SyncEngine.instance.addListener(_onSyncUpdate);
  }

  @override
  void dispose() {
    SyncEngine.instance.removeListener(_onSyncUpdate);
    _tabController.dispose();
    super.dispose();
  }

  void _onSyncUpdate() {
    if (mounted) {
      _loadAllDataSilently();
    }
  }

  Future<void> _loadAllDataSilently() async {
    final courses = await DatabaseHelper.instance.getAllCourses();
    final lectures = await DatabaseHelper.instance.getAllLectureLogs(
      courseCode: _selectedLTrackCourse != 'All' ? _selectedLTrackCourse : null,
    );
    final study = await DatabaseHelper.instance.getStudyAnalytics();

    if (mounted) {
      setState(() {
        _allCourses = courses;
        _lectureLogs = lectures;
        _studyAnalytics = study;
      });
    }
  }

  Future<void> _loadAllData() async {
    setState(() => _isLoading = true);
    final courses = await DatabaseHelper.instance.getAllCourses();
    final lectures = await DatabaseHelper.instance.getAllLectureLogs(
      courseCode: _selectedLTrackCourse != 'All' ? _selectedLTrackCourse : null,
    );
    final study = await DatabaseHelper.instance.getStudyAnalytics();

    if (mounted) {
      setState(() {
        _allCourses = courses;
        _lectureLogs = lectures;
        _studyAnalytics = study;
        _isLoading = false;
      });
    }
  }

  // =================== LTRACK: LOG LECTURE MODAL ===================
  void _showLogLectureDialog({LectureLog? existingLog}) {
    final isEditing = existingLog != null;
    final topicController = TextEditingController(text: existingLog?.topic ?? '');
    final descController = TextEditingController(text: existingLog?.description ?? '');
    final venueController = TextEditingController(text: existingLog?.venue ?? '');
    final lecturerController = TextEditingController(text: existingLog?.lecturerName ?? '');

    final activeCourses = _allCourses.where((c) => c.isActive).toList();
    String selectedCourse = existingLog != null
        ? existingLog.courseCode
        : (_selectedLTrackCourse != 'All' && activeCourses.any((c) => c.code == _selectedLTrackCourse)
            ? _selectedLTrackCourse
            : (activeCourses.isNotEmpty ? activeCourses.first.code : 'SCS 2212'));

    DateTime selectedDateTime = existingLog?.lectureDate ?? DateTime.now();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: AppColors.surfaceElevated,
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.mint.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.school_rounded, color: AppColors.mint, size: 20),
              ),
              const SizedBox(width: 10),
              Text(
                isEditing ? 'Edit Lecture Entry' : 'Log New Lecture',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: AppColors.textPrimary),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Course Dropdown
                Text('Course Code', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textMuted)),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: activeCourses.any((c) => c.code == selectedCourse) ? selectedCourse : (activeCourses.isNotEmpty ? activeCourses.first.code : null),
                      isExpanded: true,
                      dropdownColor: AppColors.surfaceElevated,
                      items: activeCourses.map((c) {
                        return DropdownMenuItem(
                          value: c.code,
                          child: Text('${c.code} • ${c.name}', style: TextStyle(fontSize: 13, color: AppColors.textPrimary)),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setDlgState(() => selectedCourse = val);
                        }
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // Topic
                TextField(
                  controller: topicController,
                  decoration: const InputDecoration(
                    labelText: 'Lecture Topic / Unit *',
                    hintText: 'e.g. Master Theorem & Recurrence Relations',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),

                // Date & Time Picker Row
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: selectedDateTime,
                            firstDate: DateTime(2024),
                            lastDate: DateTime(2030),
                          );
                          if (picked != null) {
                            setDlgState(() {
                              selectedDateTime = DateTime(
                                picked.year,
                                picked.month,
                                picked.day,
                                selectedDateTime.hour,
                                selectedDateTime.minute,
                              );
                            });
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.calendar_today, size: 16, color: AppColors.mint),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  DateFormat('MMM d, yyyy').format(selectedDateTime),
                                  style: TextStyle(fontSize: 12.5, color: AppColors.textPrimary),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: InkWell(
                        onTap: () async {
                          final picked = await showTimePicker(
                            context: context,
                            initialTime: TimeOfDay.fromDateTime(selectedDateTime),
                          );
                          if (picked != null) {
                            setDlgState(() {
                              selectedDateTime = DateTime(
                                selectedDateTime.year,
                                selectedDateTime.month,
                                selectedDateTime.day,
                                picked.hour,
                                picked.minute,
                              );
                            });
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.access_time, size: 16, color: AppColors.cyan),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  DateFormat('h:mm a').format(selectedDateTime),
                                  style: TextStyle(fontSize: 12.5, color: AppColors.textPrimary),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Venue & Lecturer
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: venueController,
                        decoration: const InputDecoration(
                          labelText: 'Venue',
                          hintText: 'e.g. Lab 4 / LH 2',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: lecturerController,
                        decoration: const InputDecoration(
                          labelText: 'Lecturer',
                          hintText: 'e.g. Dr. Nyathi',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Description / Key Takeaways
                TextField(
                  controller: descController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Summary & Key Takeaways',
                    hintText: 'Formulas derived, case studies covered, upcoming coursework assignments...',
                    border: OutlineInputBorder(),
                  ),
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
                final topic = topicController.text.trim();
                if (topic.isEmpty) return;

                Navigator.pop(ctx);

                if (isEditing) {
                  final updated = existingLog.copyWith(
                    courseCode: selectedCourse,
                    topic: topic,
                    description: descController.text.trim(),
                    venue: venueController.text.trim(),
                    lecturerName: lecturerController.text.trim(),
                    lectureDate: selectedDateTime,
                  );
                  await DatabaseHelper.instance.updateLectureLog(updated);
                } else {
                  final newLog = LectureLog(
                    id: const Uuid().v4(),
                    courseCode: selectedCourse,
                    topic: topic,
                    description: descController.text.trim(),
                    venue: venueController.text.trim(),
                    lecturerName: lecturerController.text.trim(),
                    lectureDate: selectedDateTime,
                    createdAt: DateTime.now(),
                    updatedAt: DateTime.now(),
                  );
                  await DatabaseHelper.instance.insertLectureLog(newLog);
                }

                _loadAllData();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.mint,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: Text(isEditing ? 'Save Changes' : 'Log Lecture'),
            ),
          ],
        ),
      ),
    );
  }

  // =================== ACTIVE COURSES MANAGER MODAL ===================
  void _showActiveCoursesSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surfaceElevated,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Active Semester Courses',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const CourseManagementScreen()),
                      );
                      _loadAllData();
                    },
                    icon: const Icon(Icons.tune, size: 16, color: AppColors.mint),
                    label: const Text('Manage', style: TextStyle(color: AppColors.mint, fontSize: 13)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Toggle which courses are actively in progress this semester. Ended courses will be archived from current lecture logging.',
                style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 16),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _allCourses.length,
                  separatorBuilder: (context, index) => Divider(height: 1, color: AppColors.border),
                  itemBuilder: (context, idx) {
                    final course = _allCourses[idx];
                    return SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      activeTrackColor: AppColors.mint.withValues(alpha: 0.5),
                      activeThumbColor: AppColors.mint,
                      title: Text(
                        '${course.code} • ${course.name}',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: course.isActive ? AppColors.textPrimary : AppColors.textMuted,
                        ),
                      ),
                      subtitle: Text(
                        course.isActive ? 'Active Semester' : 'Ended / Completed',
                        style: TextStyle(fontSize: 11.5, color: course.isActive ? AppColors.mint : AppColors.textMuted),
                      ),
                      value: course.isActive,
                      onChanged: (val) async {
                        await DatabaseHelper.instance.setCourseActiveStatus(course.id, val);
                        setSheetState(() {
                          _allCourses[idx] = course.copyWith(isActive: val);
                        });
                        _loadAllDataSilently();
                      },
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: AppColors.mint.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.analytics_outlined, color: AppColors.mint, size: 20),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Academic Tracker',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                ),
                Text(
                  'LTrack (Lectures) & STrack (Study Sessions)',
                  style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                ),
              ],
            ),
          ],
        ),
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: AppColors.mint,
          labelColor: AppColors.mint,
          unselectedLabelColor: AppColors.textSecondary,
          labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
          tabs: const [
            Tab(icon: Icon(Icons.history_edu_rounded, size: 18), text: 'LTrack • Lectures'),
            Tab(icon: Icon(Icons.trending_up_rounded, size: 18), text: 'STrack • Study Sessions'),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabController,
              children: [
                _buildLTrackTab(),
                _buildSTrackTab(),
              ],
            ),
    );
  }

  // =================== TAB 1: LTRACK (LECTURES) ===================
  Widget _buildLTrackTab() {
    final activeCourses = _allCourses.where((c) => c.isActive).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Stats
          Row(
            children: [
              _buildStatCard('Total Lectures', '${_lectureLogs.length}', Icons.menu_book_rounded, AppColors.mint),
              const SizedBox(width: 10),
              _buildStatCard('Active Courses', '${activeCourses.length}', Icons.class_outlined, AppColors.cyan),
              const SizedBox(width: 10),
              _buildStatCard('Study Prep', 'Distinction', Icons.workspace_premium_outlined, VaultTheme.gold),
            ],
          ),
          const SizedBox(height: 16),

          // Course Filter Chips & Manage Action
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ChoiceChip(
                        label: const Text('All Courses'),
                        selected: _selectedLTrackCourse == 'All',
                        selectedColor: AppColors.mint.withValues(alpha: 0.2),
                        onSelected: (val) {
                          setState(() => _selectedLTrackCourse = 'All');
                          _loadAllData();
                        },
                      ),
                      const SizedBox(width: 8),
                      ...activeCourses.map((c) {
                        return Padding(
                          padding: const EdgeInsets.only(right: 8.0),
                          child: ChoiceChip(
                            label: Text(c.code),
                            selected: _selectedLTrackCourse == c.code,
                            selectedColor: Color(c.colorValue).withValues(alpha: 0.25),
                            onSelected: (val) {
                              setState(() => _selectedLTrackCourse = val ? c.code : 'All');
                              _loadAllData();
                            },
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.tune_rounded, size: 20, color: AppColors.mint),
                tooltip: 'Active Courses',
                onPressed: _showActiveCoursesSheet,
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Action Bar: Log Lecture
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () => _showLogLectureDialog(),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Log Lecture Attended'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.mint,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
          const SizedBox(height: 20),

          // Syllabus Timeline / Topic Progression
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.timeline_rounded, size: 18, color: AppColors.mint),
                    SizedBox(width: 8),
                    Text(
                      'Syllabus Timeline & Topic Progression',
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Chronological syllabus roadmap so you know exactly what was taught and when before study breaks or exams.',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 16),
                if (_lectureLogs.isEmpty)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24.0),
                      child: Column(
                        children: [
                          Icon(Icons.history_edu_outlined, size: 40, color: AppColors.textMuted.withValues(alpha: 0.5)),
                          const SizedBox(height: 10),
                          Text('No lectures logged for this course yet.', style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
                        ],
                      ),
                    ),
                  )
                else
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _lectureLogs.length,
                    separatorBuilder: (context, index) => const SizedBox(height: 12),
                    itemBuilder: (context, idx) => _buildLectureCard(_lectureLogs[idx]),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLectureCard(LectureLog log) {
    final course = _allCourses.firstWhere(
      (c) => c.code.toUpperCase() == log.courseCode.toUpperCase(),
      orElse: () => CourseModel(id: '', code: log.courseCode, name: '', createdAt: DateTime.now(), updatedAt: DateTime.now()),
    );
    final courseColor = Color(course.colorValue);

    return Container(
      padding: const EdgeInsets.all(14),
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
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: courseColor.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  log.courseCode,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: courseColor),
                ),
              ),
              const Spacer(),
              Text(
                DateFormat('EEE, MMM d • h:mm a').format(log.lectureDate),
                style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
              ),
              PopupMenuButton<String>(
                icon: Icon(Icons.more_vert, size: 16, color: AppColors.textMuted),
                padding: EdgeInsets.zero,
                onSelected: (val) async {
                  if (val == 'edit') {
                    _showLogLectureDialog(existingLog: log);
                  } else if (val == 'delete') {
                    await DatabaseHelper.instance.deleteLectureLog(log.id);
                    _loadAllData();
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('Edit')),
                  const PopupMenuItem(value: 'delete', child: Text('Delete', style: TextStyle(color: AppColors.error))),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            log.topic,
            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
          ),
          if (log.venue.isNotEmpty || log.lecturerName.isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                if (log.venue.isNotEmpty) ...[
                  Icon(Icons.location_on_outlined, size: 13, color: AppColors.textSecondary),
                  const SizedBox(width: 4),
                  Text(log.venue, style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
                  const SizedBox(width: 12),
                ],
                if (log.lecturerName.isNotEmpty) ...[
                  Icon(Icons.person_outline, size: 13, color: AppColors.textSecondary),
                  const SizedBox(width: 4),
                  Text(log.lecturerName, style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
                ],
              ],
            ),
          ],
          if (log.description.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              log.description,
              style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary, height: 1.35),
            ),
          ],
        ],
      ),
    );
  }

  // =================== TAB 2: STRACK (STUDY SESSIONS) ===================
  Widget _buildSTrackTab() {
    final totalOpens = _studyAnalytics['totalOpens'] as int? ?? 0;
    final dayOpens = _studyAnalytics['dayOpens'] as int? ?? 0;
    final nightOpens = _studyAnalytics['nightOpens'] as int? ?? 0;
    final focusRoomOpens = _studyAnalytics['focusRoomOpens'] as int? ?? 0;
    final dayPercent = _studyAnalytics['dayPercent'] as int? ?? 0;
    final nightPercent = _studyAnalytics['nightPercent'] as int? ?? 0;
    final topMaterials = (_studyAnalytics['topMaterials'] as List?) ?? [];
    final recentLogs = (_studyAnalytics['recentLogs'] as List<StudyLog>?) ?? [];

    List<Map<String, dynamic>> chartData = [];
    if (_selectedSTrackTimeframe == 'daily') {
      chartData = List<Map<String, dynamic>>.from(_studyAnalytics['daily'] ?? []);
    } else if (_selectedSTrackTimeframe == 'weekly') {
      chartData = List<Map<String, dynamic>>.from(_studyAnalytics['weekly'] ?? []);
    } else {
      chartData = List<Map<String, dynamic>>.from(_studyAnalytics['monthly'] ?? []);
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Stat Cards
          Row(
            children: [
              _buildStatCard('Doc Opens', '$totalOpens', Icons.auto_stories_rounded, AppColors.okumPurpleLight),
              const SizedBox(width: 8),
              _buildStatCard('Day', '$dayOpens ($dayPercent%)', Icons.wb_sunny_rounded, const Color(0xFFF59E0B)),
              const SizedBox(width: 8),
              _buildStatCard('Night', '$nightOpens ($nightPercent%)', Icons.nightlight_round, const Color(0xFF06B6D4)),
              const SizedBox(width: 8),
              _buildStatCard('Focus Room', '$focusRoomOpens', Icons.spa_rounded, const Color(0xFF10B981)),
            ],
          ),
          const SizedBox(height: 16),

          // STrack Graph Container
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Study Session Activity',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Automatic doc study & Focus Room entry tracker',
                          style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                    // Timeframe Switcher
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        children: [
                          _buildTimeframeBtn('daily', '7D'),
                          _buildTimeframeBtn('weekly', '6W'),
                          _buildTimeframeBtn('monthly', '6M'),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Legend
                Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  children: [
                    _buildLegendDot(const Color(0xFFF59E0B), 'Day Study (06:00 - 18:00)'),
                    _buildLegendDot(const Color(0xFF06B6D4), 'Night Study (18:00 - 06:00)'),
                    _buildLegendDot(const Color(0xFF10B981), 'Focus Room Opens'),
                  ],
                ),
                const SizedBox(height: 20),

                // Dual-Line Chart
                SizedBox(
                  height: 190,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: StudyGraphPainter(
                      data: chartData,
                      isDark: Theme.of(context).brightness == Brightness.dark,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Learning by Repetition Insight & Top Revisited Materials
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.psychology_rounded, size: 20, color: VaultTheme.gold),
                    SizedBox(width: 8),
                    Text(
                      'Repetition Analytics • Most Reviewed Materials',
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'We learn by repeating small chunks. The more often you open and review a document, the deeper it anchors into long-term memory.',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 14),
                if (topMaterials.isEmpty)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 16.0),
                    child: Center(
                      child: Text('Open documents in Ulwazi library to see your repetition stats here.', style: TextStyle(color: AppColors.textMuted, fontSize: 12.5)),
                    ),
                  )
                else
                  ...topMaterials.map((m) {
                    final count = m['count'] as int? ?? 1;
                    final title = m['title'] as String? ?? 'Untitled';
                    final course = m['course'] as String? ?? 'GENERAL';
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10.0),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceElevated,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Text(course, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppColors.mint)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.mint.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '$count opens',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.mint),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Recent Study Stream
          if (recentLogs.isNotEmpty) ...[
            Text(
              'Recent Study Activity',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
            ),
            const SizedBox(height: 10),
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: recentLogs.length.clamp(0, 10),
              separatorBuilder: (context, index) => const SizedBox(height: 8),
              itemBuilder: (context, idx) {
                final log = recentLogs[idx];
                final isFocus = log.isFocusRoomOpen;
                final isDay = log.isDayStudy;
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isFocus
                          ? const Color(0xFF10B981).withValues(alpha: 0.35)
                          : AppColors.border,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isFocus
                            ? Icons.spa_rounded
                            : (isDay ? Icons.wb_sunny_rounded : Icons.nightlight_round),
                        size: 16,
                        color: isFocus
                            ? const Color(0xFF10B981)
                            : (isDay ? const Color(0xFFF59E0B) : const Color(0xFF06B6D4)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          log.docTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: AppColors.textPrimary),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        DateFormat('h:mm a • MMM d').format(log.timestamp),
                        style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTimeframeBtn(String mode, String label) {
    final isSelected = _selectedSTrackTimeframe == mode;
    return InkWell(
      onTap: () => setState(() => _selectedSTrackTimeframe = mode),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.mint : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: isSelected ? Colors.white : AppColors.textMuted,
          ),
        ),
      ),
    );
  }

  Widget _buildLegendDot(Color color, String label) {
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
          style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
        ),
      ],
    );
  }

  Widget _buildStatCard(String label, String value, IconData icon, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 14, color: color),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppColors.textMuted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: color),
            ),
          ],
        ),
      ),
    );
  }
}
