import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/models/course_model.dart';
import '../../../core/models/document_model.dart';
import '../../../core/storage/thumbnail_service.dart';
import '../../../core/theme/theme.dart';
import '../../focus_room/focus_room_models.dart';

/// Mini Ulwazi bookshelf embedded on the Zwanane Landing Dashboard (`OkumScreen`).
/// Strictly scoped to documents belonging to Active Focus Room courses (`is_active == 1`),
/// styled 1:1 after the Main Ulwazi Library's compact portrait book-cover grid
/// (`maxCrossAxisExtent: 132`, `childAspectRatio: 0.62`) with zero wasted card space.
class DashboardUlwaziFocusView extends StatefulWidget {
  final List<FocusCourseBundle> activeBundles;
  final bool isLoading;
  final String searchQuery;
  final void Function(
    DocumentModel doc,
    CourseModel course,
    List<CourseModel> activeCourses,
  ) onOpenBook;
  final void Function(CourseModel course, List<CourseModel> activeCourses)
      onOpenCourse;

  const DashboardUlwaziFocusView({
    super.key,
    required this.activeBundles,
    required this.onOpenBook,
    required this.onOpenCourse,
    this.isLoading = false,
    this.searchQuery = '',
  });

  @override
  State<DashboardUlwaziFocusView> createState() =>
      _DashboardUlwaziFocusViewState();
}

class _DashboardUlwaziFocusViewState extends State<DashboardUlwaziFocusView> {
  String _selectedCourseCode = 'ALL';

  @override
  void didUpdateWidget(covariant DashboardUlwaziFocusView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedCourseCode != 'ALL' &&
        !widget.activeBundles.any((b) => b.course.code == _selectedCourseCode)) {
      _selectedCourseCode = 'ALL';
    }
  }

  List<({DocumentModel doc, CourseModel course})> _filteredBooks() {
    final q = widget.searchQuery.trim().toLowerCase();
    final seen = <String>{};
    final items = <({DocumentModel doc, CourseModel course})>[];

    for (final bundle in widget.activeBundles) {
      if (_selectedCourseCode != 'ALL' &&
          bundle.course.code != _selectedCourseCode) {
        continue;
      }
      for (final doc in bundle.documents) {
        if (!seen.add(doc.id)) continue;
        if (q.isNotEmpty) {
          final matches = doc.title.toLowerCase().contains(q) ||
              doc.fileName.toLowerCase().contains(q) ||
              bundle.course.code.toLowerCase().contains(q) ||
              bundle.course.name.toLowerCase().contains(q);
          if (!matches) continue;
        }
        items.add((doc: doc, course: bundle.course));
      }
    }

    items.sort((a, b) => b.doc.updatedAt.compareTo(a.doc.updatedAt));
    return items;
  }

  static String _formatSize(int bytes) {
    if (bytes <= 0) return 'Doc';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  static String _extLabel(DocumentModel doc) {
    if (doc.fileName.contains('.')) {
      final ext = doc.fileName.split('.').last.toUpperCase();
      if (ext.length <= 5) return ext;
    }
    if (doc.mimeType == 'application/pdf') return 'PDF';
    if (doc.mimeType.startsWith('image/')) return 'IMG';
    return 'DOC';
  }

  @override
  Widget build(BuildContext context) {
    final activeCourses = widget.activeBundles.map((b) => b.course).toList();
    final books = _filteredBooks();

    if (widget.isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 42),
        child: Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2.4,
              color: AppColors.cyan,
            ),
          ),
        ),
      );
    }

    if (widget.activeBundles.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: FrostedGlass(
          useBlur: false,
          padding: const EdgeInsets.all(22),
          borderRadius: BorderRadius.circular(18),
          color: AppColors.surfaceElevated.withValues(alpha: 0.65),
          border: Border.all(color: AppColors.border),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.cyan.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.auto_stories_rounded,
                  size: 26,
                  color: AppColors.cyan,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'No Active Focus Room Courses Yet',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                'Activate your current modules in Course Settings and their Ulwazi books will surface right here.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final totalActiveBooks = widget.activeBundles.fold<int>(
      0,
      (sum, b) => sum + b.documents.length,
    );

    return Padding(
      key: const Key('dashboard_ulwazi_focus_view'),
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Active Course Filter Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(
              children: [
                _buildFilterChip(
                  code: 'ALL',
                  label: 'All Active ($totalActiveBooks)',
                  color: AppColors.cyan,
                ),
                for (final bundle in widget.activeBundles)
                  _buildFilterChip(
                    code: bundle.course.code,
                    label: '${bundle.course.code} (${bundle.documents.length})',
                    color: Color(bundle.course.colorValue),
                  ),
              ],
            ),
          ),

          if (books.isEmpty)
            FrostedGlass(
              useBlur: false,
              padding: const EdgeInsets.all(22),
              borderRadius: BorderRadius.circular(18),
              color: AppColors.surfaceElevated.withValues(alpha: 0.62),
              border: Border.all(color: AppColors.border),
              child: Column(
                children: [
                  Icon(
                    Icons.menu_book_rounded,
                    size: 28,
                    color: AppColors.textMuted,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.searchQuery.trim().isNotEmpty
                        ? 'No active-course books match "${widget.searchQuery.trim()}"'
                        : 'No Ulwazi books tagged for this active course yet',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            )
          else
            GridView.builder(
              key: const Key('dashboard_ulwazi_focus_grid'),
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: books.length,
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 132,
                childAspectRatio: 0.62,
                crossAxisSpacing: 14,
                mainAxisSpacing: 16,
              ),
              itemBuilder: (context, index) {
                final entry = books[index];
                return _buildLibraryStyleBookCard(
                  entry.doc,
                  entry.course,
                  activeCourses,
                  index,
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildFilterChip({
    required String code,
    required String label,
    required Color color,
  }) {
    final selected = _selectedCourseCode == code;
    return Padding(
      padding: const EdgeInsets.only(right: 7),
      child: InkWell(
        key: Key('ulwazi_focus_filter_$code'),
        onTap: () => setState(() => _selectedCourseCode = code),
        borderRadius: BorderRadius.circular(18),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? color.withValues(alpha: 0.18)
                : AppColors.surfaceElevated.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? color : AppColors.border,
              width: selected ? 1.25 : 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (code != 'ALL')
                Container(
                  width: 7,
                  height: 7,
                  margin: const EdgeInsets.only(right: 6),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color,
                  ),
                ),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected ? color : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Compact portrait book-cover card matching Main Ulwazi Library (`ulwazi_screen.dart`).
  Widget _buildLibraryStyleBookCard(
    DocumentModel doc,
    CourseModel course,
    List<CourseModel> activeCourses,
    int index,
  ) {
    final courseColor = Color(course.colorValue);
    final hsl = HSLColor.fromColor(courseColor);
    final darkGrad = hsl
        .withLightness((hsl.lightness * 0.28).clamp(0.08, 0.22))
        .toColor();
    final thumbNotifier = ThumbnailService.instance.getThumbnailNotifier(doc);
    final ext = _extLabel(doc);

    return InkWell(
      key: Key('ulwazi_focus_book_${doc.id}'),
      onTap: () => widget.onOpenBook(doc, course, activeCourses),
      borderRadius: BorderRadius.circular(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Full-bleed portrait book cover (no wasted blank footer)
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
                            colors: [courseColor, darkGrad],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.32),
                        blurRadius: 6,
                        offset: const Offset(0, 3),
                      ),
                    ],
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.15),
                    ),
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
                                  Colors.black.withValues(alpha: 0.18),
                                  Colors.black.withValues(alpha: 0.88),
                                ],
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: const [0.0, 0.52, 1.0],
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
                            // Top pill row: Course code + Course color dot
                            Row(
                              children: [
                                Flexible(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.68),
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                        color: Colors.white24,
                                        width: 0.5,
                                      ),
                                    ),
                                    child: Text(
                                      course.code,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 8,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4.5,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.68),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: courseColor.withValues(alpha: 0.65),
                                      width: 0.6,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 5.5,
                                        height: 5.5,
                                        decoration: BoxDecoration(
                                          color: courseColor,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 3),
                                      Text(
                                        ext,
                                        style: TextStyle(
                                          fontSize: 7.5,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white.withValues(alpha: 0.9),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const Spacer(),
                            // Overlaid crisp book title & size
                            Text(
                              doc.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                                height: 1.15,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _formatSize(doc.fileSize),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 8,
                                      color: Colors.white.withValues(alpha: 0.8),
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.open_in_new_rounded,
                                  size: 11,
                                  color: Colors.white.withValues(alpha: 0.85),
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
          // Crisp single-line caption below cover (matching Main Library)
          const SizedBox(height: 5),
          Text(
            doc.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
