import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/models/course_model.dart';
import '../../../core/models/document_model.dart';
import '../../../core/models/note_model.dart';
import '../../../core/models/task_model.dart';
import '../../../core/navigation/document_launcher.dart';
import '../../../core/p2p/device_identity.dart';
import '../../../core/p2p/sync_engine.dart';
import '../../../core/storage/thumbnail_service.dart';
import '../../../core/theme/theme.dart';
import '../../okum/okum_detail_screen.dart';
import '../../timio/analytics/timio_analytics_service.dart';
import '../focus_room_models.dart';

/// Vertical slim rail shown on Desktop when Left (Notes) or Right (Docs) panel is collapsed.
class _CollapsedSideRail extends StatelessWidget {
  final String label;
  final int count;
  final IconData icon;
  final Color accent;
  final bool isLeft;
  final VoidCallback onExpand;

  const _CollapsedSideRail({
    required this.label,
    required this.count,
    required this.icon,
    required this.accent,
    required this.isLeft,
    required this.onExpand,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface.withValues(alpha: 0.92),
      child: InkWell(
        onTap: onExpand,
        child: Container(
          width: 42,
          decoration: BoxDecoration(
            border: Border(
              right: isLeft ? BorderSide(color: AppColors.borderSubtle) : BorderSide.none,
              left: !isLeft ? BorderSide(color: AppColors.borderSubtle) : BorderSide.none,
            ),
          ),
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            children: [
              Icon(
                isLeft ? Icons.chevron_right_rounded : Icons.chevron_left_rounded,
                size: 18,
                color: AppColors.textMuted,
              ),
              const SizedBox(height: 10),
              Icon(icon, size: 17, color: accent),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: accent,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: Center(
                  child: RotatedBox(
                    quarterTurns: isLeft ? 3 : 1,
                    child: Text(
                      label.toUpperCase(),
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// LEFT EXPANDABLE PANEL: NOTAK NOTES FOR COURSE
// ============================================================================

class FocusLeftNotesPanel extends StatelessWidget {
  final CourseModel course;
  final List<NoteModel> notes;
  final bool isExpanded;
  final bool splitMode;
  final FocusPaneItem? leftItem;
  final FocusPaneItem? rightItem;
  final VoidCallback onToggleExpand;
  final void Function(NoteModel note, {FocusPaneSlot? targetSlot}) onOpenNote;
  final VoidCallback onCreateNote;

  const FocusLeftNotesPanel({
    super.key,
    required this.course,
    required this.notes,
    required this.isExpanded,
    required this.splitMode,
    required this.leftItem,
    required this.rightItem,
    required this.onToggleExpand,
    required this.onOpenNote,
    required this.onCreateNote,
  });

  @override
  Widget build(BuildContext context) {
    final accent = Color(course.colorValue);
    if (!isExpanded) {
      return _CollapsedSideRail(
        label: 'Notak Notes',
        count: notes.length,
        icon: Icons.edit_note_rounded,
        accent: accent,
        isLeft: true,
        onExpand: onToggleExpand,
      );
    }

    return Container(
      width: 262,
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.94),
        border: Border(right: BorderSide(color: AppColors.borderSubtle)),
      ),
      child: Column(
        children: [
          // Header
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.borderSubtle)),
            ),
            child: Row(
              children: [
                Icon(Icons.edit_note_rounded, size: 17, color: accent),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Notak Notes',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${notes.length}',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: accent,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Tooltip(
                  message: 'New Note for ${course.code}',
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                    icon: Icon(Icons.add_rounded, size: 18, color: accent),
                    onPressed: onCreateNote,
                  ),
                ),
                Tooltip(
                  message: 'Collapse Notes Panel',
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                    icon: Icon(Icons.chevron_left_rounded, size: 18, color: AppColors.textMuted),
                    onPressed: onToggleExpand,
                  ),
                ),
              ],
            ),
          ),

          Expanded(
            child: FocusNotesListBody(
              course: course,
              notes: notes,
              splitMode: splitMode,
              leftItem: leftItem,
              rightItem: rightItem,
              onOpenNote: onOpenNote,
              onCreateNote: onCreateNote,
            ),
          ),
        ],
      ),
    );
  }
}

class FocusNotesListBody extends StatefulWidget {
  final CourseModel course;
  final List<NoteModel> notes;
  final bool splitMode;
  final FocusPaneItem? leftItem;
  final FocusPaneItem? rightItem;
  final void Function(NoteModel note, {FocusPaneSlot? targetSlot}) onOpenNote;
  final VoidCallback onCreateNote;

  const FocusNotesListBody({
    super.key,
    required this.course,
    required this.notes,
    required this.splitMode,
    required this.leftItem,
    required this.rightItem,
    required this.onOpenNote,
    required this.onCreateNote,
  });

  @override
  State<FocusNotesListBody> createState() => _FocusNotesListBodyState();
}

class _FocusNotesListBodyState extends State<FocusNotesListBody> {
  String _query = '';

  @override
  void didUpdateWidget(covariant FocusNotesListBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.course.id != widget.course.id) {
      _query = '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = Color(widget.course.colorValue);
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.notes
        : widget.notes.where((n) {
            return n.title.toLowerCase().contains(q) ||
                n.content.toLowerCase().contains(q) ||
                n.topic.toLowerCase().contains(q);
          }).toList();

    return Column(
      children: [
        if (widget.notes.length > 4)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
            child: TextField(
              key: ValueKey('focus_notes_filter_${widget.course.id}'),
              onChanged: (v) => setState(() => _query = v),
              style: TextStyle(fontSize: 12, color: AppColors.textPrimary),
              decoration: InputDecoration(
                hintText: 'Filter notes...',
                hintStyle: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                prefixIcon: Icon(Icons.search, size: 15, color: AppColors.textMuted),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              ),
            ),
          ),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.note_add_outlined,
                          size: 30,
                          color: AppColors.textMuted.withValues(alpha: 0.55),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          widget.notes.isEmpty
                              ? 'No Notak notes for ${widget.course.code} yet'
                              : 'No matching notes',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                        ),
                        if (widget.notes.isEmpty) ...[
                          const SizedBox(height: 10),
                          TextButton.icon(
                            onPressed: widget.onCreateNote,
                            icon: Icon(Icons.add_rounded, size: 15, color: accent),
                            label: Text(
                              'New Note',
                              style: TextStyle(fontSize: 12, color: accent),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(8),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 5),
                  itemBuilder: (context, index) {
                    final note = filtered[index];
                    final inLeft =
                        widget.leftItem?.matches(FocusPaneKind.note, note.id) ?? false;
                    final inRight =
                        widget.rightItem?.matches(FocusPaneKind.note, note.id) ?? false;
                    final isOpen = inLeft || inRight;

                    return Material(
                      color: isOpen
                          ? accent.withValues(alpha: 0.11)
                          : AppColors.surfaceElevated.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        onTap: () => widget.onOpenNote(note),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(10, 9, 6, 9),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isOpen
                                  ? accent.withValues(alpha: 0.45)
                                  : AppColors.borderSubtle,
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        if (inLeft) _slotMiniTag('L', accent),
                                        if (inRight) _slotMiniTag('R', AppColors.cyan),
                                        Expanded(
                                          child: Text(
                                            note.title.trim().isEmpty
                                                ? 'Untitled Note'
                                                : note.title.trim(),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: isOpen
                                                  ? FontWeight.w700
                                                  : FontWeight.w600,
                                              color: AppColors.textPrimary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      DateFormat('MMM d · HH:mm').format(note.updatedAt),
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: AppColors.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (widget.splitMode)
                                Tooltip(
                                  message: 'Open in RightV',
                                  child: InkWell(
                                    onTap: () => widget.onOpenNote(
                                      note,
                                      targetSlot: FocusPaneSlot.right,
                                    ),
                                    borderRadius: BorderRadius.circular(6),
                                    child: Padding(
                                      padding: const EdgeInsets.all(5),
                                      child: Icon(
                                        Icons.vertical_split_rounded,
                                        size: 14,
                                        color: AppColors.textMuted,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _slotMiniTag(String letter, Color color) {
    return Container(
      margin: const EdgeInsets.only(right: 5),
      padding: const EdgeInsets.symmetric(horizontal: 4.5, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        letter,
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w900,
          color: color,
        ),
      ),
    );
  }
}

// ============================================================================
// RIGHT EXPANDABLE PANEL: ULWAZI DOCS FOR COURSE
// ============================================================================

class FocusRightDocsPanel extends StatelessWidget {
  final CourseModel course;
  final List<DocumentModel> documents;
  final bool isExpanded;
  final bool splitMode;
  final FocusPaneItem? leftItem;
  final FocusPaneItem? rightItem;
  final VoidCallback onToggleExpand;
  final void Function(DocumentModel doc, {FocusPaneSlot? targetSlot}) onOpenDocument;

  const FocusRightDocsPanel({
    super.key,
    required this.course,
    required this.documents,
    required this.isExpanded,
    required this.splitMode,
    required this.leftItem,
    required this.rightItem,
    required this.onToggleExpand,
    required this.onOpenDocument,
  });

  @override
  Widget build(BuildContext context) {
    if (!isExpanded) {
      return _CollapsedSideRail(
        label: 'Ulwazi Docs',
        count: documents.length,
        icon: Icons.local_library_rounded,
        accent: AppColors.cyan,
        isLeft: false,
        onExpand: onToggleExpand,
      );
    }

    return Container(
      width: 274,
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.94),
        border: Border(left: BorderSide(color: AppColors.borderSubtle)),
      ),
      child: Column(
        children: [
          // Header
          Container(
            padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.borderSubtle)),
            ),
            child: Row(
              children: [
                Tooltip(
                  message: 'Collapse Docs Panel',
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                    icon: Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.textMuted),
                    onPressed: onToggleExpand,
                  ),
                ),
                const SizedBox(width: 2),
                const Icon(Icons.local_library_rounded, size: 16, color: AppColors.cyan),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Ulwazi Docs',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: AppColors.cyan.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${documents.length}',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.cyan,
                    ),
                  ),
                ),
              ],
            ),
          ),

          Expanded(
            child: FocusDocsListBody(
              course: course,
              documents: documents,
              splitMode: splitMode,
              leftItem: leftItem,
              rightItem: rightItem,
              onOpenDocument: onOpenDocument,
            ),
          ),
        ],
      ),
    );
  }
}

class FocusDocsListBody extends StatefulWidget {
  final CourseModel course;
  final List<DocumentModel> documents;
  final bool splitMode;
  final FocusPaneItem? leftItem;
  final FocusPaneItem? rightItem;
  final void Function(DocumentModel doc, {FocusPaneSlot? targetSlot}) onOpenDocument;

  const FocusDocsListBody({
    super.key,
    required this.course,
    required this.documents,
    required this.splitMode,
    required this.leftItem,
    required this.rightItem,
    required this.onOpenDocument,
  });

  @override
  State<FocusDocsListBody> createState() => _FocusDocsListBodyState();
}

/// Live thumbnail cover preview for an Ulwazi [DocumentModel] inside Focus Room.
/// Pulls cached or newly rendered PDF/Office/image thumbnails from [ThumbnailService]
/// and falls back cleanly to a tinted file-type badge when unavailable.
class FocusDocThumbnail extends StatelessWidget {
  final DocumentModel doc;
  final double? width;
  final double? height;
  final double borderRadius;
  final bool showExtBadge;

  const FocusDocThumbnail({
    super.key,
    required this.doc,
    this.width = 44,
    this.height = 56,
    this.borderRadius = 8,
    this.showExtBadge = true,
  });

  static String _extFor(DocumentModel doc) {
    if (doc.fileName.contains('.')) {
      return doc.fileName.split('.').last.toLowerCase();
    }
    if (doc.mimeType == 'application/pdf') return 'pdf';
    if (doc.mimeType.startsWith('image/')) return 'img';
    return '';
  }

  static IconData iconForDoc(DocumentModel doc) {
    final ext = _extFor(doc);
    if (ext == 'pdf' || doc.mimeType == 'application/pdf') {
      return Icons.picture_as_pdf_rounded;
    }
    if (['jpg', 'jpeg', 'png', 'webp', 'gif', 'img'].contains(ext) ||
        doc.mimeType.startsWith('image/')) {
      return Icons.image_outlined;
    }
    if (['ppt', 'pptx', 'odp'].contains(ext)) {
      return Icons.slideshow_rounded;
    }
    if (['md', 'txt'].contains(ext)) {
      return Icons.article_outlined;
    }
    return Icons.description_outlined;
  }

  static Color _accentForExt(String ext) {
    if (ext == 'pdf') return AppColors.rose;
    if (['jpg', 'jpeg', 'png', 'webp', 'gif', 'img'].contains(ext)) {
      return AppColors.cyan;
    }
    if (['ppt', 'pptx', 'odp'].contains(ext)) return AppColors.amber;
    if (['doc', 'docx', 'odt'].contains(ext)) return AppColors.indigo;
    return AppColors.cyan;
  }

  @override
  Widget build(BuildContext context) {
    final ext = _extFor(doc);
    final accent = _accentForExt(ext);
    final thumbNotifier = doc.fileHash.isNotEmpty
        ? ThumbnailService.instance.getThumbnailNotifier(doc)
        : null;

    Widget buildFallback() {
      return Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              accent.withValues(alpha: 0.22),
              AppColors.surfaceElevated.withValues(alpha: 0.9),
            ],
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(iconForDoc(doc), size: (width ?? 48) >= 60 ? 26 : 18, color: accent),
            if (showExtBadge && ext.isNotEmpty && (height ?? 56) >= 48) ...[
              const SizedBox(height: 3),
              Text(
                ext.toUpperCase(),
                style: TextStyle(
                  fontSize: 8.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                  color: accent.withValues(alpha: 0.9),
                ),
              ),
            ],
          ],
        ),
      );
    }

    Widget frame(File? thumbFile) {
      final hasThumb = thumbFile != null && thumbFile.existsSync();
      final finiteWidth = (width != null && width!.isFinite) ? width! : 120.0;
      final cachePx = (finiteWidth * 2.5).round().clamp(96, 320);

      return Container(
        width: width,
        height: height,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(borderRadius),
          border: Border.all(
            color: hasThumb
                ? Colors.white.withValues(alpha: 0.14)
                : accent.withValues(alpha: 0.30),
          ),
          color: AppColors.surfaceElevated,
        ),
        child: hasThumb
            ? Stack(
                fit: StackFit.expand,
                children: [
                  Image.file(
                    thumbFile,
                    fit: BoxFit.cover,
                    alignment: Alignment.topCenter,
                    cacheWidth: cachePx,
                    filterQuality: FilterQuality.low,
                    errorBuilder: (_, _, _) => buildFallback(),
                  ),
                  if (showExtBadge && ext.isNotEmpty && (width ?? 48) >= 44)
                    Positioned(
                      right: 3,
                      bottom: 3,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.70),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          ext.toUpperCase(),
                          style: const TextStyle(
                            fontSize: 7.5,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              )
            : buildFallback(),
      );
    }

    if (thumbNotifier == null) return frame(null);

    return ValueListenableBuilder<File?>(
      valueListenable: thumbNotifier,
      builder: (_, thumbFile, _) => frame(thumbFile),
    );
  }
}

class _FocusDocsListBodyState extends State<FocusDocsListBody> {
  String _selectedCategory = 'All';
  bool _gridView = false;

  @override
  void didUpdateWidget(covariant FocusDocsListBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.course.id != widget.course.id) {
      _selectedCategory = 'All';
    }
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final categories = <String>{'All'};
    for (final d in widget.documents) {
      if (d.category.trim().isNotEmpty) {
        categories.add(d.category.trim());
      }
    }

    final filtered = _selectedCategory == 'All'
        ? widget.documents
        : widget.documents
            .where((d) => d.category.trim() == _selectedCategory)
            .toList();

    return Column(
      children: [
        // Compact Category Chips + Visual Cover Grid / List Toggle
        if (widget.documents.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: categories.length > 2
                      ? SizedBox(
                          height: 30,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: [
                              for (final cat in categories)
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: ChoiceChip(
                                    label: Text(cat),
                                    selected: _selectedCategory == cat,
                                    onSelected: (_) =>
                                        setState(() => _selectedCategory = cat),
                                    selectedColor:
                                        AppColors.cyan.withValues(alpha: 0.2),
                                    backgroundColor: AppColors.surfaceElevated
                                        .withValues(alpha: 0.6),
                                    labelStyle: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: _selectedCategory == cat
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: _selectedCategory == cat
                                          ? AppColors.cyan
                                          : AppColors.textSecondary,
                                    ),
                                    side: BorderSide(
                                      color: _selectedCategory == cat
                                          ? AppColors.cyan.withValues(alpha: 0.5)
                                          : AppColors.borderSubtle,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                    padding:
                                        const EdgeInsets.symmetric(horizontal: 4),
                                  ),
                                ),
                            ],
                          ),
                        )
                      : Text(
                          '${filtered.length} ${filtered.length == 1 ? "file" : "files"}',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textMuted,
                          ),
                        ),
                ),
                const SizedBox(width: 6),
                Tooltip(
                  message: _gridView ? 'List View with Thumbnails' : 'Visual Cover Grid',
                  child: InkWell(
                    key: const Key('focus_docs_view_toggle'),
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(() => _gridView = !_gridView),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                      decoration: BoxDecoration(
                        color: _gridView
                            ? AppColors.cyan.withValues(alpha: 0.16)
                            : AppColors.surfaceElevated.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: _gridView
                              ? AppColors.cyan.withValues(alpha: 0.45)
                              : AppColors.borderSubtle,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _gridView
                                ? Icons.view_list_rounded
                                : Icons.grid_view_rounded,
                            size: 13.5,
                            color: _gridView ? AppColors.cyan : AppColors.textSecondary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _gridView ? 'List' : 'Grid',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color:
                                  _gridView ? AppColors.cyan : AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.folder_open_rounded,
                          size: 30,
                          color: AppColors.textMuted.withValues(alpha: 0.55),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'No Ulwazi docs tagged for ${widget.course.code} yet.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Tag files in Ulwazi Library with ${widget.course.code} to see them here.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                )
              : _gridView
                  ? GridView.builder(
                      padding: const EdgeInsets.all(8),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                        childAspectRatio: 0.74,
                      ),
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final doc = filtered[index];
                        final inLeft = widget.leftItem
                                ?.matches(FocusPaneKind.document, doc.id) ??
                            false;
                        final inRight = widget.rightItem
                                ?.matches(FocusPaneKind.document, doc.id) ??
                            false;
                        final isOpen = inLeft || inRight;

                        return Material(
                          color: Colors.transparent,
                          borderRadius: BorderRadius.circular(11),
                          child: InkWell(
                            onTap: () => widget.onOpenDocument(doc),
                            borderRadius: BorderRadius.circular(11),
                            child: Container(
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(11),
                                border: Border.all(
                                  color: isOpen
                                      ? AppColors.cyan
                                      : AppColors.borderSubtle,
                                  width: isOpen ? 1.5 : 1.0,
                                ),
                              ),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  FocusDocThumbnail(
                                    doc: doc,
                                    width: double.infinity,
                                    height: double.infinity,
                                    borderRadius: 10,
                                    showExtBadge: false,
                                  ),
                                  Positioned.fill(
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                          colors: [
                                            Colors.transparent,
                                            Colors.black.withValues(alpha: 0.15),
                                            Colors.black.withValues(alpha: 0.86),
                                          ],
                                          stops: const [0.0, 0.45, 1.0],
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (inLeft || inRight)
                                    Positioned(
                                      top: 5,
                                      left: 5,
                                      child: Row(
                                        children: [
                                          if (inLeft)
                                            _miniSlot(
                                                'L', Color(widget.course.colorValue)),
                                          if (inRight) _miniSlot('R', AppColors.cyan),
                                        ],
                                      ),
                                    ),
                                  Positioned(
                                    left: 7,
                                    right: 7,
                                    bottom: 6,
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          doc.title.isNotEmpty
                                              ? doc.title
                                              : doc.fileName,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 10.5,
                                            height: 1.2,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          _formatSize(doc.fileSize),
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            color: Colors.white.withValues(alpha: 0.72),
                                          ),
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
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(8),
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (context, index) {
                        final doc = filtered[index];
                        final inLeft = widget.leftItem
                                ?.matches(FocusPaneKind.document, doc.id) ??
                            false;
                        final inRight = widget.rightItem
                                ?.matches(FocusPaneKind.document, doc.id) ??
                            false;
                        final isOpen = inLeft || inRight;

                        return Material(
                          color: isOpen
                              ? AppColors.cyan.withValues(alpha: 0.11)
                              : AppColors.surfaceElevated.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(11),
                          child: InkWell(
                            onTap: () => widget.onOpenDocument(doc),
                            borderRadius: BorderRadius.circular(11),
                            child: Container(
                              padding: const EdgeInsets.fromLTRB(8, 8, 6, 8),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(11),
                                border: Border.all(
                                  color: isOpen
                                      ? AppColors.cyan.withValues(alpha: 0.45)
                                      : AppColors.borderSubtle,
                                ),
                              ),
                              child: Row(
                                children: [
                                  FocusDocThumbnail(
                                    doc: doc,
                                    width: 44,
                                    height: 56,
                                    borderRadius: 8,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            if (inLeft)
                                              _miniSlot('L',
                                                  Color(widget.course.colorValue)),
                                            if (inRight)
                                              _miniSlot('R', AppColors.cyan),
                                            Expanded(
                                              child: Text(
                                                doc.title.isNotEmpty
                                                    ? doc.title
                                                    : doc.fileName,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  height: 1.25,
                                                  fontWeight: isOpen
                                                      ? FontWeight.w700
                                                      : FontWeight.w600,
                                                  color: AppColors.textPrimary,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                '${doc.category} · ${_formatSize(doc.fileSize)}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  color: AppColors.textMuted,
                                                ),
                                              ),
                                            ),
                                            if (!doc.isDownloaded) ...[
                                              const SizedBox(width: 5),
                                              const Icon(
                                                Icons.cloud_outlined,
                                                size: 11,
                                                color: AppColors.amber,
                                              ),
                                            ],
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (widget.splitMode)
                                    Tooltip(
                                      message: 'Open in LeftV',
                                      child: InkWell(
                                        onTap: () => widget.onOpenDocument(
                                          doc,
                                          targetSlot: FocusPaneSlot.left,
                                        ),
                                        borderRadius: BorderRadius.circular(6),
                                        child: Padding(
                                          padding: const EdgeInsets.all(4),
                                          child: Icon(
                                            Icons.vertical_split_rounded,
                                            size: 14,
                                            color: AppColors.textMuted,
                                          ),
                                        ),
                                      ),
                                    ),
                                  Tooltip(
                                    message: 'Open External',
                                    child: InkWell(
                                      onTap: () =>
                                          DocumentLauncher.openDocument(context, doc),
                                      borderRadius: BorderRadius.circular(6),
                                      child: Padding(
                                        padding: const EdgeInsets.all(4),
                                        child: Icon(
                                          Icons.open_in_new_rounded,
                                          size: 13.5,
                                          color: AppColors.textMuted,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }

  Widget _miniSlot(String letter, Color color) {
    return Container(
      margin: const EdgeInsets.only(right: 5),
      padding: const EdgeInsets.symmetric(horizontal: 4.5, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        letter,
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w900,
          color: color,
        ),
      ),
    );
  }
}

// ============================================================================
// BOTTOM EXPANDABLE PANEL: OKUM TASKS FOR COURSE (#coursecode)
// ============================================================================

class FocusBottomTasksPanel extends StatelessWidget {
  final CourseModel course;
  final List<TaskModel> tasks;
  final bool isExpanded;
  final double height;
  final VoidCallback onToggleExpand;
  final ValueChanged<double> onResizeDelta;
  final VoidCallback onResizeEnd;
  final VoidCallback onTasksMutated;

  const FocusBottomTasksPanel({
    super.key,
    required this.course,
    required this.tasks,
    required this.isExpanded,
    required this.height,
    required this.onToggleExpand,
    required this.onResizeDelta,
    required this.onResizeEnd,
    required this.onTasksMutated,
  });

  @override
  Widget build(BuildContext context) {
    final openTasks = tasks.where((t) => !t.isCompleted).toList();
    final tagLabel = FocusCourseMatcher.displayHashtag(course.code);

    if (!isExpanded) {
      final previewTask = openTasks.isNotEmpty
          ? FocusCourseMatcher.stripCourseHashtagForDisplay(
              openTasks.first.title,
              course.code,
            )
          : null;

      return Material(
        color: AppColors.surface.withValues(alpha: 0.94),
        child: InkWell(
          onTap: onToggleExpand,
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.borderSubtle)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.keyboard_arrow_up_rounded,
                  size: 18,
                  color: AppColors.okumPurple,
                ),
                const SizedBox(width: 6),
                const Icon(
                  Icons.checklist_rounded,
                  size: 15,
                  color: AppColors.okumPurple,
                ),
                const SizedBox(width: 7),
                Text(
                  'Okum Tasks',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: AppColors.okumPurple.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${openTasks.length} open',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.okumPurple,
                    ),
                  ),
                ),
                if (tagLabel.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Text(
                    tagLabel,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
                if (previewTask != null) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Next: $previewTask',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ] else
                  const Spacer(),
                Text(
                  'Expand',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      height: height,
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.96),
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        children: [
          // Draggable vertical resize bar
          MouseRegion(
            cursor: SystemMouseCursors.resizeRow,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onVerticalDragUpdate: (d) => onResizeDelta(-d.delta.dy),
              onVerticalDragEnd: (_) => onResizeEnd(),
              child: Container(
                height: 8,
                alignment: Alignment.center,
                child: Container(
                  width: 38,
                  height: 3,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: FocusTasksDrawerBody(
              course: course,
              tasks: tasks,
              onCollapse: onToggleExpand,
              onTasksMutated: onTasksMutated,
            ),
          ),
        ],
      ),
    );
  }
}

/// Reusable Okum Tasks drawer body for both the Desktop bottom panel and Mobile bottom sheet.
class FocusTasksDrawerBody extends StatefulWidget {
  final CourseModel course;
  final List<TaskModel> tasks;
  final VoidCallback? onCollapse;
  final VoidCallback onTasksMutated;

  const FocusTasksDrawerBody({
    super.key,
    required this.course,
    required this.tasks,
    this.onCollapse,
    required this.onTasksMutated,
  });

  @override
  State<FocusTasksDrawerBody> createState() => _FocusTasksDrawerBodyState();
}

class _FocusTasksDrawerBodyState extends State<FocusTasksDrawerBody> {
  final TextEditingController _addController = TextEditingController();
  String _filter = 'Open'; // 'Open', 'Done', 'All'
  String _priority = 'medium';
  bool _isAdding = false;

  @override
  void dispose() {
    _addController.dispose();
    super.dispose();
  }

  Future<void> _quickAddTask() async {
    final raw = _addController.text.trim();
    if (raw.isEmpty || _isAdding) return;

    setState(() => _isAdding = true);
    final taggedTitle = FocusCourseMatcher.appendCourseHashtag(
      raw,
      widget.course.code,
    );
    final now = DateTime.now();
    final task = TaskModel(
      id: const Uuid().v4(),
      title: taggedTitle,
      priority: _priority,
      createdAt: now,
      updatedAt: now,
    );

    await DatabaseHelper.instance.upsertTask(
      task,
      DeviceIdentity.instance.deviceId,
    );
    TimioAnalyticsService.instance.logAppActivity(
      tool: 'okum',
      action: 'focus_task_add',
      courseCode: widget.course.code,
      targetId: task.id,
      targetTitle: raw,
    );
    SyncEngine.instance.notifyLocalMutation();
    SyncEngine.instance.triggerQuickSync();

    _addController.clear();
    if (mounted) {
      setState(() => _isAdding = false);
    }
    widget.onTasksMutated();
  }

  Future<void> _toggleComplete(TaskModel task) async {
    final updated = task.copyWith(
      isCompleted: !task.isCompleted,
      updatedAt: DateTime.now(),
    );
    await DatabaseHelper.instance.upsertTask(
      updated,
      DeviceIdentity.instance.deviceId,
    );
    TimioAnalyticsService.instance.logAppActivity(
      tool: 'okum',
      action: updated.isCompleted ? 'focus_task_done' : 'focus_task_reopen',
      courseCode: widget.course.code,
      targetId: updated.id,
      targetTitle: updated.title,
    );
    SyncEngine.instance.notifyLocalMutation();
    SyncEngine.instance.triggerQuickSync();
    widget.onTasksMutated();
  }

  Color _priorityColor(String priority) {
    switch (priority.toLowerCase()) {
      case 'high':
        return AppColors.rose;
      case 'low':
        return AppColors.cyan;
      default:
        return AppColors.amber;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tagLabel = FocusCourseMatcher.displayHashtag(widget.course.code);
    final openCount = widget.tasks.where((t) => !t.isCompleted).length;
    final doneCount = widget.tasks.where((t) => t.isCompleted).length;

    final visible = widget.tasks.where((t) {
      if (_filter == 'Open') return !t.isCompleted;
      if (_filter == 'Done') return t.isCompleted;
      return true;
    }).toList();

    return Column(
      children: [
        // Header + filters + quick-add bar
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 10, 8),
          child: Row(
            children: [
              const Icon(Icons.checklist_rounded, size: 16, color: AppColors.okumPurple),
              const SizedBox(width: 7),
              Text(
                'Okum Tasks',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              if (tagLabel.isNotEmpty) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.okumPurple.withValues(alpha: 0.13),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    tagLabel,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.okumPurple,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 10),
              _filterPill('Open ($openCount)', 'Open'),
              const SizedBox(width: 4),
              _filterPill('Done ($doneCount)', 'Done'),
              const SizedBox(width: 4),
              _filterPill('All', 'All'),
              const Spacer(),
              if (widget.onCollapse != null)
                Tooltip(
                  message: 'Collapse Tasks Panel',
                  child: IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 19,
                      color: AppColors.textMuted,
                    ),
                    onPressed: widget.onCollapse,
                  ),
                ),
            ],
          ),
        ),

        // Inline Quick-Add Row
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _addController,
                  onSubmitted: (_) => _quickAddTask(),
                  style: TextStyle(fontSize: 12.5, color: AppColors.textPrimary),
                  decoration: InputDecoration(
                    hintText: 'Quick add task for ${widget.course.code} (auto-tagged $tagLabel)...',
                    hintStyle: TextStyle(fontSize: 12, color: AppColors.textMuted),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // Priority cycle pill
              Tooltip(
                message: 'Priority: ${_priority.toUpperCase()} (tap to cycle)',
                child: InkWell(
                  onTap: () {
                    setState(() {
                      _priority = _priority == 'medium'
                          ? 'high'
                          : (_priority == 'high' ? 'low' : 'medium');
                    });
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                    decoration: BoxDecoration(
                      color: _priorityColor(_priority).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: _priorityColor(_priority).withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: _priorityColor(_priority),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          _priority[0].toUpperCase() + _priority.substring(1),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: _priorityColor(_priority),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              ElevatedButton(
                onPressed: _isAdding ? null : _quickAddTask,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.okumPurple,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  minimumSize: const Size(0, 34),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text('Add', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ),

        // Task list
        Expanded(
          child: visible.isEmpty
              ? Center(
                  child: Text(
                    widget.tasks.isEmpty
                        ? 'No Okum tasks tagged $tagLabel yet — add one above.'
                        : 'No $_filter tasks for ${widget.course.code}.',
                    style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                  itemCount: visible.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 5),
                  itemBuilder: (context, index) {
                    final task = visible[index];
                    final displayTitle = FocusCourseMatcher.stripCourseHashtagForDisplay(
                      task.title,
                      widget.course.code,
                    );
                    final pColor = _priorityColor(task.priority);

                    return InkWell(
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => OkumDetailScreen(taskId: task.id),
                          ),
                        ).then((_) => widget.onTasksMutated());
                      },
                      borderRadius: BorderRadius.circular(9),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceElevated.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: AppColors.borderSubtle),
                        ),
                        child: Row(
                          children: [
                            InkWell(
                              onTap: () => _toggleComplete(task),
                              borderRadius: BorderRadius.circular(6),
                              child: Icon(
                                task.isCompleted
                                    ? Icons.check_circle_rounded
                                    : Icons.radio_button_unchecked_rounded,
                                size: 18,
                                color: task.isCompleted ? AppColors.mint : pColor,
                              ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                displayTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  decoration: task.isCompleted
                                      ? TextDecoration.lineThrough
                                      : null,
                                  color: task.isCompleted
                                      ? AppColors.textMuted
                                      : AppColors.textPrimary,
                                ),
                              ),
                            ),
                            if (task.isList && task.checklistItems.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppColors.mint.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '${task.completedChecklistCount}/${task.checklistItems.length}',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.mint,
                                  ),
                                ),
                              ),
                            ],
                            if (task.dueDate != null) ...[
                              const SizedBox(width: 8),
                              Text(
                                DateFormat('MMM d').format(task.dueDate!),
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ],
                            const SizedBox(width: 4),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 15,
                              color: AppColors.textMuted,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _filterPill(String label, String key) {
    final active = _filter == key;
    return InkWell(
      onTap: () => setState(() => _filter = key),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: active
              ? AppColors.okumPurple.withValues(alpha: 0.18)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active
                ? AppColors.okumPurple.withValues(alpha: 0.45)
                : AppColors.borderSubtle,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? AppColors.okumPurple : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

