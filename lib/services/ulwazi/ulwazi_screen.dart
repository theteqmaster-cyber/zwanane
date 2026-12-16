import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:mime/mime.dart';
import 'package:uuid/uuid.dart';

import 'package:path/path.dart' as p;

import '../../core/database/database_helper.dart';
import '../../core/models/course_model.dart';
import '../../core/models/document_model.dart';
import '../../core/navigation/document_launcher.dart';
import '../../core/p2p/background_service.dart';
import '../../core/p2p/device_identity.dart';
import '../../core/p2p/discovery_service.dart';
import '../../core/p2p/p2p_client.dart';
import '../../core/p2p/sync_engine.dart';
import '../../core/storage/blob_storage.dart';
import '../../core/storage/thumbnail_service.dart';
import '../../core/theme/theme.dart';
import '../focusy/focusy_screen.dart';
import '../notak/course_management_screen.dart';
import 'academic_tracker/academic_tracker_screen.dart';
import 'academic_tracker/widgets/study_graph_painter.dart';

class UlwaziScreen extends StatefulWidget {
  const UlwaziScreen({super.key});

  /// Notifies UlwaziScreen to open the Categorize dialog for a newly shared file from Android Share Sheet
  static final ValueNotifier<String?> pendingSharedDocId =
      ValueNotifier<String?>(null);

  /// Imports external file paths (e.g. from Android System Share Sheet) into Ulwazi Local Library
  static Future<List<DocumentModel>> importExternalFiles(
      List<String> filePaths) async {
    final imported = <DocumentModel>[];
    final courses = await DatabaseHelper.instance.getAllCourses();
    courses.sort((a, b) {
      if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
      return a.code.compareTo(b.code);
    });
    final deviceId = DeviceIdentity.instance.deviceId;

    for (final path in filePaths) {
      final file = File(path);
      if (!await file.exists()) continue;

      final rawName = p.basename(path);
      final mimeType = lookupMimeType(path) ?? 'application/octet-stream';
      final ext = rawName.split('.').last.toLowerCase();

      String detectedCourse = 'GENERAL';
      final normalizedName =
          rawName.replaceAll(RegExp(r'[\s_\-]'), '').toUpperCase();
      for (final c in courses) {
        final codeNorm = c.code.replaceAll(' ', '').toUpperCase();
        if (codeNorm.isNotEmpty &&
            codeNorm != 'GENERAL' &&
            normalizedName.contains(codeNorm)) {
          detectedCourse = c.code;
          break;
        }
      }

      String detectedCategory = 'Books';
      final lowerName = rawName.toLowerCase();
      if (ext == 'ppt' ||
          ext == 'pptx' ||
          lowerName.contains('slide') ||
          lowerName.contains('lec')) {
        detectedCategory = 'Slides';
      } else if (lowerName.contains('exam') ||
          lowerName.contains('test') ||
          lowerName.contains('past') ||
          lowerName.contains('paper')) {
        detectedCategory = 'Papers';
      } else if ([
            'jpg',
            'jpeg',
            'png',
            'webp',
            'mp4',
            'mp3',
            'gif',
          ].contains(ext) ||
          mimeType.startsWith('image/') ||
          mimeType.startsWith('video/')) {
        detectedCategory = 'Media';
      }

      String cleanTitle = rawName;
      if (cleanTitle.contains('.')) {
        cleanTitle = cleanTitle.substring(0, cleanTitle.lastIndexOf('.'));
      }
      cleanTitle = cleanTitle.replaceAll('_', ' ').replaceAll('-', ' ').trim();

      final blobResult = await BlobStorage.instance.storeFile(file);
      final doc = DocumentModel(
        id: const Uuid().v4(),
        title: cleanTitle.isNotEmpty ? cleanTitle : rawName,
        fileName: rawName,
        fileSize: blobResult.size,
        mimeType: mimeType,
        fileHash: blobResult.hash,
        courseCode: detectedCourse,
        topic: '',
        category: detectedCategory,
        isDownloaded: true,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      await DatabaseHelper.instance.upsertDocument(doc, deviceId);
      ThumbnailService.instance.getThumbnail(doc);
      imported.add(doc);
    }

    if (imported.isNotEmpty) {
      pendingSharedDocId.value = imported.first.id;
    }
    return imported;
  }

  @override
  State<UlwaziScreen> createState() => _UlwaziScreenState();
}

class _UlwaziScreenState extends State<UlwaziScreen> {
  List<DocumentModel> _documents = [];
  List<DocumentModel> _previousReadingDocs = [];
  Map<String, int> _docOpenCounts = {};
  Map<String, dynamic> _studyAnalytics = {};
  String _selectedGraphTimeframe = 'daily'; // 'daily', 'weekly', 'monthly'

  String _searchQuery = '';
  String _selectedCategory = 'Library';
  String _selectedSubjectFilter = 'All';
  final Set<String> _downloadingDocIds = {};
  bool _isImporting = false;
  late final TextEditingController _searchController;

  final List<String> _categories = [
    'Library',
    'Books',
    'Slides',
    'Papers',
    'Media',
  ];

  List<CourseModel> _dbCourses = [];

  List<Map<String, dynamic>> get _subjects {
    final list = <Map<String, dynamic>>[];
    for (final c in _dbCourses) {
      list.add({
        'code': c.code,
        'name': c.name,
        'fullName': c.name,
        'icon': Icons.school,
        'color': Color(c.colorValue),
        'isActive': c.isActive,
      });
    }
    if (!list.any((s) => s['code'] == 'GENERAL')) {
      list.add({
        'code': 'GENERAL',
        'name': 'Reference & Other',
        'fullName': 'General Reference & Other',
        'icon': Icons.auto_stories,
        'color': const Color(0xFF64748B),
        'isActive': false,
      });
    }
    return list;
  }

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _loadDocuments();
    SyncEngine.instance.remoteChangeVersion.addListener(_onSyncUpdate);
    UlwaziScreen.pendingSharedDocId.addListener(_onPendingSharedDoc);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onPendingSharedDoc());
  }

  @override
  void dispose() {
    SyncEngine.instance.remoteChangeVersion.removeListener(_onSyncUpdate);
    UlwaziScreen.pendingSharedDocId.removeListener(_onPendingSharedDoc);
    _searchController.dispose();
    super.dispose();
  }

  void _onPendingSharedDoc() async {
    final docId = UlwaziScreen.pendingSharedDocId.value;
    if (docId == null || !mounted) return;
    UlwaziScreen.pendingSharedDocId.value = null;
    await _loadDocuments();
    if (!mounted) return;
    final match = _documents.where((d) => d.id == docId).firstOrNull;
    if (match != null) {
      _showCategorizeDialog(match);
    }
  }

  void _onSyncUpdate() {
    if (mounted) {
      _loadDocuments(silent: true);
    }
  }

  Future<void> _loadDocuments({bool silent = false}) async {
    final docs = await DatabaseHelper.instance.getAllDocuments();
    final courses = await DatabaseHelper.instance.getAllCourses();
    final studyLogs = await DatabaseHelper.instance.getAllStudyLogs();
    final analytics = await DatabaseHelper.instance.getStudyAnalytics();

    // Sort courses: Active courses first in priority, without hiding others
    courses.sort((a, b) {
      if (a.isActive != b.isActive) {
        return a.isActive ? -1 : 1;
      }
      return a.code.compareTo(b.code);
    });

    // Compute per-document open counts & most-recently-opened ordering
    final counts = <String, int>{};
    final recentDocIds = <String>[];
    final seenDocIds = <String>{};

    for (final log in studyLogs) {
      if (log.isDeleted || log.documentId.isEmpty) continue;
      counts[log.documentId] = (counts[log.documentId] ?? 0) + 1;
      if (seenDocIds.add(log.documentId)) {
        recentDocIds.add(log.documentId);
      }
    }

    final docMap = <String, DocumentModel>{
      for (final d in docs) d.id: d,
    };

    // Build Previous Reading list: recently opened documents first, followed by newest unread docs
    final prevDocs = <DocumentModel>[];
    for (final id in recentDocIds) {
      final d = docMap[id];
      if (d != null) {
        prevDocs.add(d);
      }
    }
    for (final d in docs) {
      if (!seenDocIds.contains(d.id)) {
        prevDocs.add(d);
      }
    }

    if (mounted) {
      setState(() {
        _documents = docs;
        _dbCourses = courses;
        _docOpenCounts = counts;
        _previousReadingDocs = prevDocs;
        _studyAnalytics = analytics;
      });
      // Generate/cache lightweight cover thumbnails in background
      for (final doc in docs) {
        ThumbnailService.instance.getThumbnail(doc);
      }
    }
  }

  List<DocumentModel> get _filteredPreviousReadingDocs {
    if (_selectedSubjectFilter == 'All') {
      return _previousReadingDocs;
    }
    final normFilter = _selectedSubjectFilter.replaceAll(' ', '').toUpperCase();
    return _previousReadingDocs
        .where((d) => d.courseCode.replaceAll(' ', '').toUpperCase() == normFilter)
        .toList();
  }

  List<DocumentModel> get _filteredDocuments {
    return _documents.where((doc) {
      final matchesSubject = _selectedSubjectFilter == 'All' ||
          doc.courseCode.toUpperCase() == _selectedSubjectFilter.toUpperCase() ||
          doc.courseCode.replaceAll(' ', '').toUpperCase() ==
              _selectedSubjectFilter.replaceAll(' ', '').toUpperCase();

      final matchesCategory = _selectedCategory == 'Library' ||
          doc.category.toLowerCase() == _selectedCategory.toLowerCase() ||
          (_selectedCategory == 'Slides' &&
              (doc.category == 'Course Slides' ||
                  doc.category.toLowerCase().contains('slide'))) ||
          (_selectedCategory == 'Papers' &&
              (doc.category == 'Past Exams' ||
                  doc.category.toLowerCase().contains('paper') ||
                  doc.category.toLowerCase().contains('exam')));

      final q = _searchQuery.toLowerCase();
      final matchesQuery = q.isEmpty ||
          doc.title.toLowerCase().contains(q) ||
          doc.fileName.toLowerCase().contains(q) ||
          doc.courseCode.toLowerCase().contains(q) ||
          doc.topic.toLowerCase().contains(q);

      return matchesSubject && matchesCategory && matchesQuery;
    }).toList();
  }

  int _getSubjectCount(String code) {
    if (code == 'GENERAL') {
      return _documents
          .where((d) => d.courseCode.isEmpty || d.courseCode == 'GENERAL')
          .length;
    }
    final normCode = code.replaceAll(' ', '').toUpperCase();
    return _documents
        .where((d) => d.courseCode.replaceAll(' ', '').toUpperCase() == normCode)
        .length;
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  /// Minimal dot-color & open repetition badge (`Unread` dot vs `1x`, `3x`, `4x`...)
  ({Color dotColor, String? label, String tooltip}) _getReadStatusMeta(int openCount) {
    if (openCount <= 0) {
      return (
        dotColor: const Color(0xFFF59E0B), // Subtle amber unread dot
        label: null,
        tooltip: 'Unread',
      );
    } else if (openCount <= 2) {
      return (
        dotColor: const Color(0xFF06B6D4), // Cyan for 1x-2x
        label: '${openCount}x',
        tooltip: 'Opened $openCount time(s)',
      );
    } else if (openCount <= 4) {
      return (
        dotColor: const Color(0xFFA855F7), // Purple for 3x-4x
        label: '${openCount}x',
        tooltip: 'Opened $openCount times',
      );
    } else {
      return (
        dotColor: AppColors.mint, // Mint/Emerald for 5x+ mastery
        label: '${openCount}x',
        tooltip: 'Opened $openCount times',
      );
    }
  }

  // =================== ZERO-FRICTION MULTI-FILE IMPORT ===================
  Future<void> _pickAndImportFiles() async {
    try {
      final pickedFiles = await FilePicker.pickFiles(
        type: FileType.any,
      );

      if (pickedFiles.isEmpty) return;

      setState(() {
        _isImporting = true;
      });

      int importedCount = 0;
      final deviceId = DeviceIdentity.instance.deviceId;

      for (final pickedFile in pickedFiles) {
        if (pickedFile.path == null) continue;
        final file = File(pickedFile.path!);
        if (!await file.exists()) continue;

        final rawName = pickedFile.name;
        final mimeType =
            lookupMimeType(pickedFile.path!) ?? 'application/octet-stream';
        final ext = rawName.split('.').last.toLowerCase();

        // 1. Auto-detect course code from filename (Active courses prioritized in _subjects)
        String detectedCourse =
            _selectedSubjectFilter != 'All' ? _selectedSubjectFilter : 'GENERAL';
        final normalizedName =
            rawName.replaceAll(RegExp(r'[\s_\-]'), '').toUpperCase();
        for (final s in _subjects) {
          final codeNorm =
              (s['code'] as String).replaceAll(' ', '').toUpperCase();
          if (codeNorm != 'GENERAL' && normalizedName.contains(codeNorm)) {
            detectedCourse = s['code'] as String;
            break;
          }
        }

        // 2. Auto-detect category
        String detectedCategory = 'Books';
        final lowerName = rawName.toLowerCase();
        if (ext == 'ppt' ||
            ext == 'pptx' ||
            lowerName.contains('slide') ||
            lowerName.contains('lec')) {
          detectedCategory = 'Slides';
        } else if (lowerName.contains('exam') ||
            lowerName.contains('test') ||
            lowerName.contains('past') ||
            lowerName.contains('paper')) {
          detectedCategory = 'Papers';
        } else if ([
              'jpg',
              'jpeg',
              'png',
              'webp',
              'mp4',
              'mp3',
              'gif',
            ].contains(ext) ||
            mimeType.startsWith('image/') ||
            mimeType.startsWith('video/')) {
          detectedCategory = 'Media';
        } else if (_selectedCategory != 'Library') {
          detectedCategory = _selectedCategory;
        }

        // 3. Clean readable title
        String cleanTitle = rawName;
        if (cleanTitle.contains('.')) {
          cleanTitle = cleanTitle.substring(0, cleanTitle.lastIndexOf('.'));
        }
        cleanTitle =
            cleanTitle.replaceAll('_', ' ').replaceAll('-', ' ').trim();

        // 4. Safely store blob
        final blobResult = await BlobStorage.instance.storeFile(file);

        // 5. Create document model
        final doc = DocumentModel(
          id: const Uuid().v4(),
          title: cleanTitle.isNotEmpty ? cleanTitle : rawName,
          fileName: rawName,
          fileSize: blobResult.size,
          mimeType: mimeType,
          fileHash: blobResult.hash,
          courseCode: detectedCourse,
          topic: '',
          category: detectedCategory,
          isDownloaded: true,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

        // 6. Save in SQLite
        await DatabaseHelper.instance.upsertDocument(doc, deviceId);

        // 7. Trigger lightweight thumbnail generation
        ThumbnailService.instance.getThumbnail(doc);

        importedCount++;
      }

      await _loadDocuments();

      if (mounted) {
        setState(() {
          _isImporting = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                '✓ Safely imported $importedCount material(s) into Ulwazi'),
            backgroundColor: const Color(0xFF064E3B),
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isImporting = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Import error: $e'),
              backgroundColor: AppColors.error),
        );
      }
    }
  }

  // =================== COURSE & CATEGORY FILTER MODAL ===================
  Future<void> _showCourseAndFilterPicker() async {
    await showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.78,
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: AppColors.border,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          const Icon(Icons.apps_rounded,
                              color: AppColors.mint, size: 20),
                          const SizedBox(width: 8),
                          Text(
                            'Filter Courses & Categories',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: () async {
                              Navigator.pop(ctx);
                              await Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      const CourseManagementScreen(),
                                ),
                              );
                              _loadDocuments();
                            },
                            icon: const Icon(Icons.tune_rounded,
                                size: 15, color: AppColors.mint),
                            label: const Text(
                              'Manage',
                              style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.mint,
                                  fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      // Category Filter Chips
                      Text(
                        'MATERIAL TYPE',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textMuted,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _categories.map((cat) {
                          final isSelected = cat == _selectedCategory;
                          return ChoiceChip(
                            label: Text(cat),
                            selected: isSelected,
                            onSelected: (val) {
                              if (val) {
                                setState(() => _selectedCategory = cat);
                                setSheetState(() {});
                              }
                            },
                            selectedColor: AppColors.okumPurple,
                            backgroundColor: AppColors.surfaceElevated,
                            labelStyle: TextStyle(
                              color: isSelected
                                  ? Colors.white
                                  : AppColors.textSecondary,
                              fontSize: 12,
                              fontWeight: isSelected
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                            ),
                            side: BorderSide(
                              color: isSelected
                                  ? AppColors.okumPurpleLight
                                  : AppColors.border,
                            ),
                            visualDensity: VisualDensity.compact,
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Text(
                            'COURSES (ACTIVE PRIORITIZED FIRST)',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textMuted,
                              letterSpacing: 0.8,
                            ),
                          ),
                          const Spacer(),
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                              color: AppColors.mint,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Text(
                            'Active Semester Course',
                            style: TextStyle(
                                fontSize: 10, color: AppColors.mint),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Flexible(
                        child: ListView(
                          shrinkWrap: true,
                          children: [
                            // All Courses option
                            _buildCourseFilterTile(
                              ctx: ctx,
                              code: 'All',
                              title: 'All Courses',
                              color: AppColors.mint,
                              icon: Icons.apps_rounded,
                              count: _documents.length,
                              isActiveCourse: false,
                              isSelected: _selectedSubjectFilter == 'All',
                            ),
                            ..._subjects.map((s) {
                              final code = s['code'] as String;
                              final name = s['name'] as String;
                              final color = s['color'] as Color;
                              final icon = s['icon'] as IconData;
                              final isActive = s['isActive'] as bool? ?? false;
                              final count = _getSubjectCount(code);
                              return _buildCourseFilterTile(
                                ctx: ctx,
                                code: code,
                                title: '$code  •  $name',
                                color: color,
                                icon: icon,
                                count: count,
                                isActiveCourse: isActive,
                                isSelected: _selectedSubjectFilter == code,
                              );
                            }),
                            const SizedBox(height: 6),
                            ListTile(
                              dense: true,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              leading: const Icon(Icons.add_circle_outline,
                                  color: AppColors.mint, size: 18),
                              title: const Text(
                                '+ Add New Course...',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.mint,
                                ),
                              ),
                              onTap: () async {
                                Navigator.pop(ctx);
                                final created = await CourseDialogHelper
                                    .showAddCourseDialog(context);
                                if (created != null) {
                                  await _loadDocuments();
                                  setState(() =>
                                      _selectedSubjectFilter = created.code);
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildCourseFilterTile({
    required BuildContext ctx,
    required String code,
    required String title,
    required Color color,
    required IconData icon,
    required int count,
    required bool isActiveCourse,
    required bool isSelected,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: isSelected
            ? AppColors.okumPurple.withValues(alpha: 0.16)
            : AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isSelected
              ? AppColors.okumPurpleLight
              : (isActiveCourse
                  ? AppColors.mint.withValues(alpha: 0.35)
                  : AppColors.border),
        ),
      ),
      child: ListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        leading: Icon(icon, size: 18, color: color),
        title: Row(
          children: [
            if (isActiveCourse) ...[
              Container(
                width: 7,
                height: 7,
                decoration: const BoxDecoration(
                  color: AppColors.mint,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: isSelected || isActiveCourse
                      ? FontWeight.w600
                      : FontWeight.normal,
                  color: AppColors.textPrimary,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isActiveCourse)
              Container(
                margin: const EdgeInsets.only(right: 6),
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.mint.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text(
                  'ACTIVE',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                    color: AppColors.mint,
                  ),
                ),
              ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                    fontSize: 11, color: color, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        onTap: () {
          setState(() => _selectedSubjectFilter = code);
          Navigator.pop(ctx);
        },
      ),
    );
  }

  // =================== POST-IMPORT CATEGORIZATION MODAL ===================
  Future<void> _showCategorizeDialog(DocumentModel doc) async {
    final titleController = TextEditingController(text: doc.title);
    final topicController = TextEditingController(text: doc.topic);
    String selectedCourse =
        doc.courseCode.isNotEmpty ? doc.courseCode : 'GENERAL';
    String selectedCat = doc.category;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: Row(
            children: [
              const Icon(Icons.auto_stories,
                  color: AppColors.okumPurpleLight, size: 20),
              const SizedBox(width: 8),
              const Text('Categorize Material',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.delete_outline,
                    color: AppColors.error, size: 20),
                tooltip: 'Delete Material',
                onPressed: () async {
                  final confirmed = await showDialog<bool>(
                    context: ctx,
                    builder: (c) => AlertDialog(
                      backgroundColor: AppColors.surfaceElevated,
                      title: const Text('Delete Material?'),
                      content:
                          Text('Remove "${doc.title}" from Ulwazi library?'),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(c, false),
                            child: const Text('Cancel')),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.error),
                          onPressed: () => Navigator.pop(c, true),
                          child: const Text('Delete'),
                        ),
                      ],
                    ),
                  );
                  if (confirmed == true) {
                    final updatedDoc = doc.copyWith(
                        isDeleted: true, updatedAt: DateTime.now());
                    await DatabaseHelper.instance.upsertDocument(
                        updatedDoc, DeviceIdentity.instance.deviceId);
                    if (ctx.mounted) Navigator.pop(ctx);
                    _loadDocuments();
                  }
                },
              ),
            ],
          ),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: titleController,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600),
                    decoration: const InputDecoration(
                      labelText: 'Title / Document Name',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'COURSE / MODULE (ACTIVE FIRST)',
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: AppColors.okumPurpleLight),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ..._subjects.map((s) {
                        final code = s['code'] as String;
                        final isActive = s['isActive'] as bool? ?? false;
                        final isSel = selectedCourse
                                .replaceAll(' ', '')
                                .toUpperCase() ==
                            code.replaceAll(' ', '').toUpperCase();
                        final color = s['color'] as Color;
                        return ChoiceChip(
                          label: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (isActive) ...[
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: const BoxDecoration(
                                    color: AppColors.mint,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 5),
                              ],
                              Text(code),
                            ],
                          ),
                          selected: isSel,
                          selectedColor: color.withValues(alpha: 0.25),
                          side: BorderSide(
                              color: isSel
                                  ? color
                                  : (isActive
                                      ? AppColors.mint.withValues(alpha: 0.4)
                                      : AppColors.border)),
                          labelStyle: TextStyle(
                            fontSize: 11,
                            fontWeight:
                                isSel ? FontWeight.bold : FontWeight.normal,
                            color: isSel ? color : AppColors.textSecondary,
                          ),
                          onSelected: (val) {
                            if (val) setDlgState(() => selectedCourse = code);
                          },
                        );
                      }),
                      ActionChip(
                        avatar: const Icon(Icons.add,
                            size: 14, color: AppColors.mint),
                        label: const Text('+ Add Course',
                            style: TextStyle(
                                fontSize: 11,
                                color: AppColors.mint,
                                fontWeight: FontWeight.bold)),
                        backgroundColor: AppColors.surfaceElevated,
                        side: const BorderSide(color: AppColors.mint),
                        onPressed: () async {
                          final newCourse = await CourseDialogHelper
                              .showAddCourseDialog(ctx);
                          if (newCourse != null) {
                            await _loadDocuments();
                            setDlgState(() => selectedCourse = newCourse.code);
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'CATEGORY',
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: AppColors.mint),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: _categories.skip(1).map((c) {
                      final isSel = selectedCat == c;
                      return ChoiceChip(
                        label: Text(c),
                        selected: isSel,
                        selectedColor: AppColors.okumPurple,
                        side: BorderSide(
                            color: isSel
                                ? AppColors.okumPurpleLight
                                : AppColors.border),
                        labelStyle: TextStyle(
                          fontSize: 11,
                          fontWeight:
                              isSel ? FontWeight.bold : FontWeight.normal,
                          color:
                              isSel ? Colors.white : AppColors.textSecondary,
                        ),
                        onSelected: (val) {
                          if (val) setDlgState(() => selectedCat = c);
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: topicController,
                    style: const TextStyle(fontSize: 12),
                    decoration: const InputDecoration(
                      labelText: 'Topic / Unit (Optional)',
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _saveDocumentToDownloads(doc);
              },
              icon: const Icon(Icons.file_download_outlined,
                  size: 16, color: AppColors.cyan),
              label: const Text('Save to Downloads',
                  style: TextStyle(color: AppColors.cyan, fontSize: 12)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancel',
                  style: TextStyle(color: AppColors.textMuted)),
            ),
            ElevatedButton(
              onPressed: () async {
                final newTitle = titleController.text.trim();
                final updatedDoc = doc.copyWith(
                  title: newTitle.isNotEmpty ? newTitle : doc.title,
                  courseCode: selectedCourse,
                  category: selectedCat,
                  topic: topicController.text.trim(),
                  updatedAt: DateTime.now(),
                );
                await DatabaseHelper.instance.upsertDocument(
                    updatedDoc, DeviceIdentity.instance.deviceId);
                if (ctx.mounted) Navigator.pop(ctx);
                _loadDocuments();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Updated "${updatedDoc.title}"')),
                  );
                }
              },
              style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.okumPurple),
              child: const Text('Save Changes'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openDocument(DocumentModel doc) async {
    await DocumentLauncher.openDocument(
      context,
      doc,
      onMissingBlob: _downloadFromPeers,
      onStudyRecorded: () => _loadDocuments(silent: true),
    );
  }

  Future<void> _saveDocumentToDownloads(DocumentModel doc) async {
    File? blobFile = await BlobStorage.instance.getBlobFile(doc.fileHash);
    if (blobFile == null || !await blobFile.exists()) {
      await _downloadFromPeers(doc);
      blobFile = await BlobStorage.instance.getBlobFile(doc.fileHash);
      if (blobFile == null || !await blobFile.exists()) {
        return;
      }
    }

    final savedPath = await BackgroundService.instance.saveFileToDownloads(
      sourcePath: blobFile.path,
      fileName: doc.fileName,
      mimeType: doc.mimeType,
    );

    if (!mounted) return;
    if (savedPath != null && savedPath.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('✓ Saved "${doc.fileName}" to Downloads ($savedPath)'),
          backgroundColor: const Color(0xFF064E3B),
          duration: const Duration(seconds: 4),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not save "${doc.fileName}" to Downloads'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  Future<void> _downloadFromPeers(DocumentModel doc) async {
    final online = DiscoveryService.instance.onlinePeers;
    if (online.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No mesh peers online to download from.'),
          backgroundColor: AppColors.surfaceElevated,
        ),
      );
      return;
    }

    setState(() {
      _downloadingDocIds.add(doc.id);
    });

    bool success = false;
    for (final peer in online) {
      final successDownload =
          await P2PClient.instance.downloadBlob(peer, doc.fileHash);
      if (successDownload) {
        await DatabaseHelper.instance
            .updateDocumentDownloadedStatus(doc.id, true);
        success = true;
        ThumbnailService.instance.getThumbnail(doc);
        break;
      }
    }

    if (mounted) {
      setState(() {
        _downloadingDocIds.remove(doc.id);
      });
      _loadDocuments();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(success
              ? 'Downloaded "${doc.title}"'
              : 'Download failed from peers'),
          backgroundColor: success ? AppColors.mint : AppColors.error,
        ),
      );
    }
  }

  void _openTracker({required int initialTab}) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AcademicTrackerScreen(
          initialCourseCode: _selectedSubjectFilter != 'All'
              ? _selectedSubjectFilter
              : null,
          initialTab: initialTab,
        ),
      ),
    );
    _loadDocuments();
  }

  @override
  Widget build(BuildContext context) {
    final hasCourseFilter = _selectedSubjectFilter != 'All';
    final hasCategoryFilter = _selectedCategory != 'Library';

    return Scaffold(
      backgroundColor: AppColors.background,
      body: CustomScrollView(
        slivers: [
          // =================== SINGLE COMPACT TOP BAR ===================
          SliverToBoxAdapter(
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
              decoration: BoxDecoration(
                color: AppColors.surface,
                border: Border(bottom: BorderSide(color: AppColors.border)),
              ),
              child: Row(
                children: [
                  // Shortened Search Bar + Active Filter Pills
                  Expanded(
                    child: Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: (hasCourseFilter || hasCategoryFilter)
                              ? AppColors.okumPurpleLight.withValues(alpha: 0.6)
                              : AppColors.border,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.search,
                              size: 17, color: AppColors.textMuted),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _searchController,
                              onChanged: (val) =>
                                  setState(() => _searchQuery = val),
                              style: const TextStyle(fontSize: 13),
                              decoration: const InputDecoration(
                                hintText:
                                    'Search textbooks, slides, papers, topics...',
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                filled: false,
                                isDense: true,
                                contentPadding: EdgeInsets.zero,
                              ),
                            ),
                          ),
                          if (hasCourseFilter) ...[
                            const SizedBox(width: 6),
                            InkWell(
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => FocusyScreen(
                                    initialCourseCode: _selectedSubjectFilter,
                                    startQuickQuiz: true,
                                  ),
                                ),
                              ),
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(
                                  color: AppColors.amber.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                      color:
                                          AppColors.amber.withValues(alpha: 0.45)),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.bolt_rounded,
                                        size: 11, color: AppColors.amber),
                                    SizedBox(width: 3),
                                    Text(
                                      'Quiz',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.amber,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            InkWell(
                              onTap: () =>
                                  setState(() => _selectedSubjectFilter = 'All'),
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(
                                  color: AppColors.mint.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                      color:
                                          AppColors.mint.withValues(alpha: 0.4)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _selectedSubjectFilter,
                                      style: const TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.mint,
                                      ),
                                    ),
                                    const SizedBox(width: 3),
                                    const Icon(Icons.close,
                                        size: 11, color: AppColors.mint),
                                  ],
                                ),
                              ),
                            ),
                          ],
                          if (hasCategoryFilter) ...[
                            const SizedBox(width: 6),
                            InkWell(
                              onTap: () =>
                                  setState(() => _selectedCategory = 'Library'),
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(
                                  color: AppColors.okumPurple
                                      .withValues(alpha: 0.25),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                      color: AppColors.okumPurpleLight
                                          .withValues(alpha: 0.5)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _selectedCategory,
                                      style: const TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.okumPurpleLight,
                                      ),
                                    ),
                                    const SizedBox(width: 3),
                                    const Icon(Icons.close,
                                        size: 11,
                                        color: AppColors.okumPurpleLight),
                                  ],
                                ),
                              ),
                            ),
                          ],
                          if (_searchQuery.isNotEmpty)
                            IconButton(
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                  minWidth: 24, minHeight: 24),
                              icon: Icon(Icons.clear,
                                  size: 15, color: AppColors.textMuted),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Courses Grid Icon Button (Quick Course & Category Filter)
                  Tooltip(
                    message: 'Filter Courses & Categories',
                    child: Material(
                      color: (hasCourseFilter || hasCategoryFilter)
                          ? AppColors.mint.withValues(alpha: 0.16)
                          : AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        onTap: _showCourseAndFilterPicker,
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: (hasCourseFilter || hasCategoryFilter)
                                  ? AppColors.mint.withValues(alpha: 0.5)
                                  : AppColors.border,
                            ),
                          ),
                          child: Icon(
                            Icons.apps_rounded,
                            size: 19,
                            color: (hasCourseFilter || hasCategoryFilter)
                                ? AppColors.mint
                                : AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Button 1: More Options Menu (All Courses, Courses Grid Filter, LTrack, Course Management)
                  PopupMenuButton<String>(
                    tooltip: 'More Options',
                    color: AppColors.surfaceElevated,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: AppColors.border),
                    ),
                    onSelected: (value) async {
                      if (value == 'all_courses') {
                        setState(() {
                          _selectedSubjectFilter = 'All';
                          _selectedCategory = 'Library';
                        });
                      } else if (value == 'pick_course') {
                        _showCourseAndFilterPicker();
                      } else if (value == 'ltrack') {
                        _openTracker(initialTab: 0);
                      } else if (value == 'strack') {
                        _openTracker(initialTab: 1);
                      } else if (value == 'course_mgmt') {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const CourseManagementScreen(),
                          ),
                        );
                        _loadDocuments();
                      } else if (value.startsWith('cat:')) {
                        setState(
                            () => _selectedCategory = value.substring(4));
                      }
                    },
                    itemBuilder: (ctx) => [
                      PopupMenuItem<String>(
                        value: 'all_courses',
                        child: Row(
                          children: [
                            const Icon(Icons.layers_clear_rounded,
                                size: 17, color: AppColors.mint),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text('All Courses & Materials',
                                  style: TextStyle(fontSize: 13)),
                            ),
                            Text(
                              '${_documents.length}',
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textMuted),
                            ),
                          ],
                        ),
                      ),
                      const PopupMenuItem<String>(
                        value: 'pick_course',
                        child: Row(
                          children: [
                            Icon(Icons.apps_rounded,
                                size: 17, color: AppColors.okumPurpleLight),
                            SizedBox(width: 10),
                            Text('Choose / Filter Courses...',
                                style: TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ),
                      const PopupMenuDivider(),
                      const PopupMenuItem<String>(
                        value: 'ltrack',
                        child: Row(
                          children: [
                            Icon(Icons.analytics_outlined,
                                size: 17, color: AppColors.mint),
                            SizedBox(width: 10),
                            Text('LTrack (Lecture Tracker)',
                                style: TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ),
                      const PopupMenuItem<String>(
                        value: 'strack',
                        child: Row(
                          children: [
                            Icon(Icons.insights_rounded,
                                size: 17, color: Color(0xFF06B6D4)),
                            SizedBox(width: 10),
                            Text('STrack (Study Analytics)',
                                style: TextStyle(fontSize: 13)),
                          ],
                        ),
                      ),
                      PopupMenuItem<String>(
                        value: 'course_mgmt',
                        child: Row(
                          children: [
                            Icon(Icons.tune_rounded,
                                size: 17, color: AppColors.textSecondary),
                            SizedBox(width: 10),
                            Text('Course Management',
                                style: TextStyle(fontSize: 13)),
                          ],
                        ),
                      ),
                    ],
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Icon(Icons.more_vert_rounded,
                          size: 19, color: AppColors.textSecondary),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Button 2: Import Material Button (Plus icon only, no text)
                  Tooltip(
                    message: 'Import Material',
                    child: SizedBox(
                      width: 40,
                      height: 40,
                      child: ElevatedButton(
                        onPressed: _isImporting ? null : _pickAndImportFiles,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.okumPurple,
                          padding: EdgeInsets.zero,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: _isImporting
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.add_rounded,
                                size: 22, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // =================== HERO SECTION: STRACK GRAPH + PREVIOUS READING ===================
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isDesktop = constraints.maxWidth >= 760;
                  if (isDesktop) {
                    return SizedBox(
                      height: 238,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            flex: 1,
                            child: _buildSTrackGraphPanel(),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            flex: 1,
                            child: _buildPreviousReadingPanel(),
                          ),
                        ],
                      ),
                    );
                  } else {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          height: 215,
                          child: _buildSTrackGraphPanel(),
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          height: 230,
                          child: _buildPreviousReadingPanel(),
                        ),
                      ],
                    );
                  }
                },
              ),
            ),
          ),

          // =================== MATERIALS VAULT SECTION ===================
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
              child: Row(
                children: [
                  Text(
                    _selectedSubjectFilter == 'All'
                        ? 'Materials Vault'
                        : '$_selectedSubjectFilter Materials',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary),
                  ),
                  const SizedBox(width: 10),
                  // Minimal dot legend
                  _buildLegendDot(const Color(0xFFF59E0B), 'Unread'),
                  const SizedBox(width: 8),
                  _buildLegendDot(const Color(0xFF06B6D4), '1x+'),
                  const SizedBox(width: 8),
                  _buildLegendDot(const Color(0xFFA855F7), '3x+'),
                  const Spacer(),
                  Text(
                    '${_filteredDocuments.length} files',
                    style: TextStyle(
                        fontSize: 12, color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
          ),

          _filteredDocuments.isEmpty
              ? SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(30),
                    child: Center(
                      child: Text(
                        _searchQuery.isNotEmpty
                            ? 'No materials match "$_searchQuery"'
                            : 'No materials in this subject yet',
                        style: TextStyle(
                            color: AppColors.textMuted, fontSize: 13),
                      ),
                    ),
                  ),
                )
              : SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 35),
                  sliver: SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 130,
                      childAspectRatio: 0.62,
                      crossAxisSpacing: 14,
                      mainAxisSpacing: 16,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, idx) {
                        final doc = _filteredDocuments[idx];
                        return _buildBookCoverCard(doc, idx, isGrid: true);
                      },
                      childCount: _filteredDocuments.length,
                    ),
                  ),
                ),
        ],
      ),
    );
  }

  Widget _buildLegendDot(Color color, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 3),
        Text(
          text,
          style: TextStyle(fontSize: 10, color: AppColors.textMuted),
        ),
      ],
    );
  }

  // =================== STRACK STUDY ACTIVITY GRAPH PANEL ===================
  Widget _buildSTrackGraphPanel() {
    final rawSeries = _studyAnalytics[_selectedGraphTimeframe];
    final List<Map<String, dynamic>> seriesData = rawSeries is List
        ? rawSeries.map((e) => Map<String, dynamic>.from(e as Map)).toList()
        : [];
    final totalDay = (_studyAnalytics['dayOpens'] as num?)?.toInt() ?? 0;
    final totalNight = (_studyAnalytics['nightOpens'] as num?)?.toInt() ?? 0;
    final totalFocus = (_studyAnalytics['focusRoomOpens'] as num?)?.toInt() ?? 0;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.insights_rounded,
                  size: 16, color: Color(0xFF06B6D4)),
              const SizedBox(width: 6),
              Text(
                'Study Activity',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(width: 10),
              // Day vs Night summary pills
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: Color(0xFFF59E0B),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Day $totalDay',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFF59E0B),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF06B6D4).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: Color(0xFF06B6D4),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Night $totalNight',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF06B6D4),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: Color(0xFF10B981),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Focus $totalFocus',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF10B981),
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              // Compact 7D / 6W / 6M toggle
              _buildTimeframeChip('7D', 'daily'),
              const SizedBox(width: 4),
              _buildTimeframeChip('6W', 'weekly'),
              const SizedBox(width: 4),
              _buildTimeframeChip('6M', 'monthly'),
              const SizedBox(width: 8),
              // Link to full STrack
              InkWell(
                onTap: () => _openTracker(initialTab: 1),
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.mint.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                        color: AppColors.mint.withValues(alpha: 0.35)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'STrack',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: AppColors.mint,
                        ),
                      ),
                      SizedBox(width: 2),
                      Icon(Icons.arrow_forward_rounded,
                          size: 11, color: AppColors.mint),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: seriesData.isEmpty
                ? Center(
                    child: Text(
                      'Open any textbook or slide to record Day & Night study activity',
                      style:
                          TextStyle(fontSize: 11, color: AppColors.textMuted),
                    ),
                  )
                : CustomPaint(
                    size: Size.infinite,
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

  Widget _buildTimeframeChip(String label, String key) {
    final isSelected = _selectedGraphTimeframe == key;
    return InkWell(
      onTap: () => setState(() => _selectedGraphTimeframe = key),
      borderRadius: BorderRadius.circular(5),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.okumPurple.withValues(alpha: 0.25)
              : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(
            color: isSelected ? AppColors.okumPurpleLight : AppColors.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            color:
                isSelected ? AppColors.okumPurpleLight : AppColors.textMuted,
          ),
        ),
      ),
    );
  }

  // =================== PREVIOUS READING PANEL ===================
  Widget _buildPreviousReadingPanel() {
    final shelfDocs = _filteredPreviousReadingDocs;
    final openedCount = _docOpenCounts.values.where((c) => c > 0).length;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.menu_book_rounded,
                  size: 16, color: AppColors.okumPurpleLight),
              const SizedBox(width: 6),
              Text(
                'Previous Reading',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const Spacer(),
              Text(
                '$openedCount read • ${_documents.length} total',
                style:
                    TextStyle(fontSize: 11, color: AppColors.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: shelfDocs.isEmpty
                ? Center(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.menu_book,
                            color: AppColors.textMuted, size: 22),
                        SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'Import lecture slides & textbooks to populate your shelf',
                            style: TextStyle(
                                color: AppColors.textMuted, fontSize: 12),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: shelfDocs.take(12).length,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (context, idx) {
                      final doc = shelfDocs[idx];
                      return _buildBookCoverCard(doc, idx);
                    },
                  ),
          ),
        ],
      ),
    );
  }

  // =================== BOOK COVER CARD WITH LIGHTWEIGHT THUMBNAIL & READ DOT ===================
  Widget _buildBookCoverCard(DocumentModel doc, int index, {bool isGrid = false}) {
    final gradients = [
      [const Color(0xFFE11D48), const Color(0xFF4C0519)],
      [const Color(0xFF6366F1), const Color(0xFF1E1B4B)],
      [const Color(0xFF00F5A0), const Color(0xFF064E3B)],
      [const Color(0xFFF59E0B), const Color(0xFF451A03)],
      [const Color(0xFF06B6D4), const Color(0xFF083344)],
      [const Color(0xFFA855F7), const Color(0xFF3B0764)],
    ];
    final grad = gradients[index % gradients.length];
    final thumbNotifier = ThumbnailService.instance.getThumbnailNotifier(doc);
    final openCount = _docOpenCounts[doc.id] ?? 0;
    final statusMeta = _getReadStatusMeta(openCount);

    final cardContent = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: ValueListenableBuilder<File?>(
            valueListenable: thumbNotifier,
            builder: (context, thumbFile, _) {
              final hasThumb = thumbFile != null && thumbFile.existsSync();
              return Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  gradient: hasThumb
                      ? null
                      : LinearGradient(
                          colors: grad,
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 6,
                      offset: const Offset(0, 3),
                    ),
                  ],
                  border: Border.all(
                      color: Colors.white.withValues(alpha: 0.15)),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (hasThumb) ...[
                      Image.file(
                        thumbFile,
                        fit: BoxFit.cover,
                        alignment: Alignment.topCenter,
                        cacheWidth: 260,
                        filterQuality: FilterQuality.low,
                      ),
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                Colors.black.withValues(alpha: 0.25),
                                Colors.black.withValues(alpha: 0.2),
                                Colors.black.withValues(alpha: 0.88),
                              ],
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0.0, 0.55, 1.0],
                            ),
                          ),
                        ),
                      ),
                    ],
                    Padding(
                      padding: const EdgeInsets.all(7),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 5, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.black
                                        .withValues(alpha: 0.65),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                        color: Colors.white24, width: 0.5),
                                  ),
                                  child: Text(
                                    doc.courseCode.isNotEmpty
                                        ? doc.courseCode
                                        : 'DOC',
                                    style: const TextStyle(
                                      fontSize: 8,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              // Minimal dot-color + 1x/3x/4x badge
                              Tooltip(
                                message: statusMeta.tooltip,
                                child: Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal:
                                        statusMeta.label != null ? 5 : 4,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black
                                        .withValues(alpha: 0.68),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: statusMeta.dotColor
                                          .withValues(alpha: 0.6),
                                      width: 0.6,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 6,
                                        height: 6,
                                        decoration: BoxDecoration(
                                          color: statusMeta.dotColor,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      if (statusMeta.label != null) ...[
                                        const SizedBox(width: 3),
                                        Text(
                                          statusMeta.label!,
                                          style: TextStyle(
                                            fontSize: 8,
                                            fontWeight: FontWeight.bold,
                                            color: statusMeta.dotColor,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const Spacer(),
                          Text(
                            doc.title,
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                              height: 1.15,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _formatFileSize(doc.fileSize),
                                  style: TextStyle(
                                    fontSize: 8,
                                    color: Colors.white
                                        .withValues(alpha: 0.8),
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              // 1-tap download icon right on the book cover!
                              Tooltip(
                                message: doc.isDownloaded
                                    ? 'Save to Downloads'
                                    : 'Download from mesh',
                                child: GestureDetector(
                                  onTap: () => doc.isDownloaded
                                      ? _saveDocumentToDownloads(doc)
                                      : _downloadFromPeers(doc),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 3),
                                    child: Icon(
                                      doc.isDownloaded
                                          ? Icons.file_download_outlined
                                          : Icons.cloud_download_outlined,
                                      size: 13,
                                      color: doc.isDownloaded
                                          ? AppColors.cyan
                                          : AppColors.okumPurpleLight,
                                    ),
                                  ),
                                ),
                              ),
                              GestureDetector(
                                onTap: () => _showCategorizeDialog(doc),
                                child: const Icon(
                                  Icons.more_horiz,
                                  size: 13,
                                  color: Colors.white70,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 5),
        Text(
          doc.title,
          style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );

    return InkWell(
      onTap: () => _openDocument(doc),
      onLongPress: () => _showCategorizeDialog(doc),
      borderRadius: BorderRadius.circular(12),
      child: isGrid ? cardContent : SizedBox(width: 112, child: cardContent),
    );
  }

}
