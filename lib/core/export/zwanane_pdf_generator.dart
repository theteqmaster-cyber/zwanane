import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../constants/constants.dart';
import '../markdown/zwanane_markdown_helper.dart';
import '../models/note_model.dart';
import '../models/task_model.dart';
import '../models/timio_model.dart';
import '../p2p/background_service.dart';
import '../theme/theme.dart';

/// Pure-Dart, zero-dependency A4 print-ready PDF 1.4 generator for Zwanane.
/// Produces clean white-background documents with accent colors, metadata headers,
/// smooth multi-page breaks, `Page X of Y` footers, and the signature Zwanane /
/// mphatic — The Teqmaster closing card on the final page.
class ZwananePdfGenerator {
  static const double pageWidth = 595.28; // A4 width in pt
  static const double pageHeight = 841.89; // A4 height in pt
  static const double marginLeft = 46.0;
  static const double marginRight = 46.0;
  static const double marginTop = 44.0;
  static const double footerReserve = 64.0;
  static const double contentWidth = pageWidth - marginLeft - marginRight;

  static const String colophonQuote =
      'It is foolish to fear what we have yet to see and feel.';

  /// Generates a clean, print-ready multi-page PDF for a Notak lecture note.
  static Uint8List generateNotePdf(NoteModel note) {
    final doc = _PdfDocumentBuilder(
      docTypeLabel: 'NOTAK LECTURE NOTE',
      title: note.title.trim().isEmpty ? 'Untitled Lecture Note' : note.title.trim(),
      accent: const _PdfRgb(0.42, 0.22, 0.85), // Rich Royal Purple
      accentSoft: const _PdfRgb(0.96, 0.94, 1.00), // Whisper Lavender
      accentSecondary: const _PdfRgb(0.05, 0.59, 0.42), // Emerald Mint
      metadata: [
        if (note.courseCode.trim().isNotEmpty)
          ('Course', note.courseCode.trim().toUpperCase()),
        if (note.lecturer.trim().isNotEmpty) ('Lecturer', note.lecturer.trim()),
        if (note.topic.trim().isNotEmpty) ('Venue / Topic', note.topic.trim()),
        ('Last Updated', DateFormat('EEE, MMM d, yyyy • HH:mm').format(note.updatedAt)),
        ('Created', DateFormat('MMM d, yyyy').format(note.createdAt)),
        if (note.tags.isNotEmpty)
          ('Tags', note.tags.map((t) => '#$t').join('  ')),
      ],
    );

    final body = note.content.trim();
    if (body.isEmpty) {
      doc.addMutedNotice('No body content recorded in this note yet.');
    } else {
      doc.addMarkdownContent(body);
    }

    doc.addFinalColophon();
    return doc.build();
  }

  /// Generates a clean, print-ready multi-page PDF for an Okum Task, Shopping List, or Quick Note.
  static Uint8List generateTaskOrListPdf(TaskModel task) {
    final isList = task.isList;
    final isNote = task.isQuickNote;
    final listData = task.shoppingListData;
    final checklist = listData.items;

    final String typeLabel;
    final _PdfRgb accent;
    final _PdfRgb accentSoft;
    if (isList) {
      typeLabel = 'OKUM SHOPPING LIST';
      accent = const _PdfRgb(0.04, 0.54, 0.39); // Crisp Emerald
      accentSoft = const _PdfRgb(0.93, 0.99, 0.96); // Whisper Mint
    } else if (isNote) {
      typeLabel = 'OKUM QUICK NOTE';
      accent = const _PdfRgb(0.01, 0.46, 0.72); // Ocean Cyan
      accentSoft = const _PdfRgb(0.93, 0.97, 1.00); // Whisper Sky
    } else {
      typeLabel = 'OKUM ACTION TASK';
      accent = const _PdfRgb(0.45, 0.24, 0.88); // Royal Violet
      accentSoft = const _PdfRgb(0.96, 0.94, 1.00);
    }

    final metadata = <(String, String)>[
      (
        'Status',
        isList
            ? (task.isListClosed ? 'Closed' : 'Active / Open')
            : (task.isCompleted ? 'Completed' : 'Active / In Progress'),
      ),
      if (!isList) ('Priority', task.priority.toUpperCase()),
      if (isList)
        (
          'Items Progress',
          '${listData.doneCount} found of ${checklist.length}'
              '${listData.unavailableCount > 0 ? " (${listData.unavailableCount} out of stock)" : ""}',
        ),
      if (isList && listData.hasAnyPrice)
        (
          'Totals (${listData.currency.label})',
          'Found ${listData.currency.format(listData.foundTotal)} / Est. Total ${listData.currency.format(listData.activeTotal)}',
        ),
      if (isList && listData.hasLinkedReceipt)
        ('Receipt', listData.receiptTitle ?? 'Attached'),
      if (task.dueDate != null)
        ('Due Date', DateFormat('EEE, MMM d, yyyy • HH:mm').format(task.dueDate!)),
      ('Created', DateFormat('EEE, MMM d, yyyy • HH:mm').format(task.createdAt)),
      ('Last Modified', DateFormat('EEE, MMM d, yyyy • HH:mm').format(task.updatedAt)),
    ];

    final doc = _PdfDocumentBuilder(
      docTypeLabel: typeLabel,
      title: task.title.trim().isEmpty ? 'Untitled Okum Item' : task.title.trim(),
      accent: accent,
      accentSoft: accentSoft,
      accentSecondary: const _PdfRgb(0.45, 0.24, 0.88),
      metadata: metadata,
    );

    if (task.description.trim().isNotEmpty) {
      doc.addSectionLabel(isNote ? 'Note Body' : 'Notes & Details');
      doc.addMarkdownContent(task.description.trim());
    }

    if (isList) {
      doc.addSectionLabel('Checklist Items');
      if (checklist.isEmpty) {
        doc.addMutedNotice('No checklist items added yet.');
      } else {
        final total = checklist.length;
        final done = listData.doneCount;
        final currency = listData.currency;
        doc.addProgressBar(
          done: done,
          total: total,
          label: '$done of $total found (${((done / total) * 100).round()}%)'
              '${listData.unavailableCount > 0 ? " • ${listData.unavailableCount} out of stock" : ""}',
        );
        for (int i = 0; i < checklist.length; i++) {
          final item = checklist[i];
          final priceSuffix = item.hasPrice ? '  [${currency.format(item.price!)}]' : '';
          final oosSuffix = item.isUnavailable ? '  [X OUT OF STOCK]' : '';
          doc.addChecklistRow(
            index: i + 1,
            title: '${item.title}$priceSuffix$oosSuffix',
            isDone: item.isDone,
            shaded: i.isOdd,
          );
        }
      }
    } else if (!task.docContent.trim().startsWith(TaskModel.checklistPrefix) &&
        !task.docContent.trim().startsWith(TaskModel.gnrePicsPrefix) &&
        task.docContent.trim().isNotEmpty) {
      doc.addSectionLabel('Workspace Document');
      doc.addMarkdownContent(task.docContent.trim());
    }

    doc.addFinalColophon();
    return doc.build();
  }

  /// Generates a clean, print-ready multi-page PDF for Timio's 48-hour timeline.
  static Uint8List generateTimioTimelinePdf(
    List<TimioBlock> blocks, {
    int horizonHours = 48,
  }) {
    final now = DateTime.now();
    final activeCount = blocks.where((b) => b.isActiveAt(now)).length;
    final upcomingCount = blocks.where((b) => b.isUpcomingAt(now)).length;
    final doneCount = blocks.where((b) => b.isDone).length;

    final doc = _PdfDocumentBuilder(
      docTypeLabel: 'TIMIO ${horizonHours}H TIMELINE',
      title: 'Timio Schedule — Next $horizonHours Hours',
      accent: const _PdfRgb(0.76, 0.41, 0.03), // Print-safe Deep Amber
      accentSoft: const _PdfRgb(1.00, 0.98, 0.92), // Warm Cream
      accentSecondary: const _PdfRgb(0.45, 0.24, 0.88),
      metadata: [
        ('Generated', DateFormat('EEE, MMM d, yyyy • HH:mm').format(now)),
        ('Horizon Cap', '$horizonHours Hours (Max 48h)'),
        ('Blocks Listed', '${blocks.length} total ($activeCount live, $upcomingCount upcoming, $doneCount done)'),
      ],
    );

    if (blocks.isEmpty) {
      doc.addMutedNotice('No timeline blocks scheduled inside this 48-hour window.');
    } else {
      final sorted = List<TimioBlock>.from(blocks)
        ..sort((a, b) => a.startTime.compareTo(b.startTime));
      final dayFmt = DateFormat('EEEE, MMM d, yyyy');
      final timeFmt = DateFormat('HH:mm');
      String? lastDay;

      for (final b in sorted) {
        final dayKey = dayFmt.format(b.startTime);
        if (dayKey != lastDay) {
          lastDay = dayKey;
          doc.addSectionLabel(dayKey.toUpperCase());
        }
        final mins = b.duration.inMinutes.clamp(1, 2880);
        final durLabel =
            mins >= 60 ? '${mins ~/ 60}h ${mins % 60}m' : '${mins}m';
        final cat = TimioBlock.categoryMeta(b.category);
        final statusText = b.isActiveAt(now)
            ? 'LIVE'
            : (b.isDone
                ? 'DONE'
                : (b.isSkipped ? 'SKIPPED' : 'SCHEDULED'));
        doc.addTimelineRow(
          timeRange: '${timeFmt.format(b.startTime)} - ${timeFmt.format(b.endTime)}',
          duration: durLabel,
          title: b.title,
          category: cat.label,
          status: statusText,
          notes: b.notes,
          isDone: b.isDone,
        );
      }
    }

    doc.addFinalColophon();
    return doc.build();
  }

  /// Writes [pdfBytes] to a clean temporary `.pdf` file and opens a sleek modal
  /// offering Share, Print, Save to Downloads, and Preview.
  static Future<void> exportAndPresentSheet({
    required BuildContext context,
    required Uint8List pdfBytes,
    required String rawTitle,
    required String documentKind,
  }) async {
    final safeBase = rawTitle
        .replaceAll(RegExp(r'[^a-zA-Z0-9_\-\s]'), '')
        .trim()
        .replaceAll(RegExp(r'\s+'), '_');
    final stamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
    final fileName =
        '${safeBase.isEmpty ? "Zwanane_Document" : safeBase.substring(0, math.min(safeBase.length, 42))}_$stamp.pdf';

    final tmpDir = await getTemporaryDirectory();
    final exportDir = Directory(p.join(tmpDir.path, 'zwanane_pdfs'));
    if (!await exportDir.exists()) {
      await exportDir.create(recursive: true);
    }
    final pdfFile = File(p.join(exportDir.path, fileName));
    await pdfFile.writeAsBytes(pdfBytes, flush: true);

    if (!context.mounted) return;
    final sizeKb = (pdfBytes.length / 1024).toStringAsFixed(1);

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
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
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.okumPurple.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.picture_as_pdf_rounded,
                        color: AppColors.okumPurple,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Print-Ready PDF Generated',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$documentKind • $fileName ($sizeKb KB)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          final ok = await BackgroundService.instance.shareFile(
                            sourcePath: pdfFile.path,
                            mimeType: 'application/pdf',
                            subject: rawTitle.isEmpty ? 'Zwanane PDF' : rawTitle,
                          );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  Platform.isAndroid
                                      ? (ok
                                          ? 'Opened system share sheet for $fileName'
                                          : 'Could not launch share sheet.')
                                      : (ok
                                          ? 'Saved PDF to Downloads/$fileName for easy sharing!'
                                          : 'Failed to export PDF.'),
                                ),
                                backgroundColor:
                                    ok ? const Color(0xFF064E3B) : AppColors.rose,
                              ),
                            );
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.okumPurple,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                        ),
                        icon: const Icon(Icons.share_rounded, size: 18),
                        label: const Text('Share PDF'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await BackgroundService.instance.printFile(
                            sourcePath: pdfFile.path,
                            title: rawTitle.isEmpty ? 'Zwanane Document' : rawTitle,
                            mimeType: 'application/pdf',
                          );
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.mint,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                        ),
                        icon: const Icon(Icons.print_rounded, size: 18),
                        label: const Text('Print PDF'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          final saved =
                              await BackgroundService.instance.saveFileToDownloads(
                            sourcePath: pdfFile.path,
                            fileName: fileName,
                            mimeType: 'application/pdf',
                          );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  saved != null
                                      ? 'Saved to $saved'
                                      : 'Could not save PDF to Downloads.',
                                ),
                                backgroundColor: saved != null
                                    ? const Color(0xFF064E3B)
                                    : AppColors.rose,
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.download_rounded, size: 17),
                        label: const Text('Save to Downloads'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await OpenFilex.open(pdfFile.path);
                        },
                        icon: const Icon(Icons.open_in_new_rounded, size: 17),
                        label: const Text('Preview PDF'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PdfRgb {
  final double r;
  final double g;
  final double b;
  const _PdfRgb(this.r, this.g, this.b);

  String get fill => '${r.toStringAsFixed(3)} ${g.toStringAsFixed(3)} ${b.toStringAsFixed(3)} rg';
  String get stroke => '${r.toStringAsFixed(3)} ${g.toStringAsFixed(3)} ${b.toStringAsFixed(3)} RG';
}

/// Low-level multi-page A4 PDF 1.4 layout engine using standard Type1 Helvetica & Courier fonts.
class _PdfDocumentBuilder {
  final String docTypeLabel;
  final String title;
  final _PdfRgb accent;
  final _PdfRgb accentSoft;
  final _PdfRgb accentSecondary;
  final List<(String, String)> metadata;

  static const _PdfRgb _white = _PdfRgb(1.0, 1.0, 1.0);
  static const _PdfRgb _inkPrimary = _PdfRgb(0.06, 0.09, 0.16); // #0F172A
  static const _PdfRgb _inkSecondary = _PdfRgb(0.28, 0.33, 0.41); // #475569
  static const _PdfRgb _inkMuted = _PdfRgb(0.42, 0.47, 0.55); // #64748B
  static const _PdfRgb _borderColor = _PdfRgb(0.84, 0.87, 0.91); // #D6DEE8
  static const _PdfRgb _surfaceTint = _PdfRgb(0.97, 0.98, 0.99); // #F8FAFC
  static const _PdfRgb _emerald = _PdfRgb(0.04, 0.58, 0.41);

  final List<StringBuffer> _pages = [];
  late StringBuffer _cur;
  double _cursorY = 0;

  _PdfDocumentBuilder({
    required this.docTypeLabel,
    required this.title,
    required this.accent,
    required this.accentSoft,
    required this.accentSecondary,
    required this.metadata,
  }) {
    _startNewPage(isFirstPage: true);
  }

  double get _bottomLimit => ZwananePdfGenerator.footerReserve + 12.0;

  void _startNewPage({required bool isFirstPage}) {
    _cur = StringBuffer();
    _pages.add(_cur);

    // Pure white print-ready page canvas
    _drawRect(
      0,
      0,
      ZwananePdfGenerator.pageWidth,
      ZwananePdfGenerator.pageHeight,
      fill: _white,
    );

    if (isFirstPage) {
      _renderFirstPageHeader();
    } else {
      _renderContinuationHeader();
    }
  }

  void _ensureSpace(double neededHeight) {
    if (_cursorY - neededHeight < _bottomLimit) {
      _startNewPage(isFirstPage: false);
    }
  }

  void _renderFirstPageHeader() {
    final w = ZwananePdfGenerator.pageWidth;
    final h = ZwananePdfGenerator.pageHeight;
    final ml = ZwananePdfGenerator.marginLeft;
    final mr = ZwananePdfGenerator.marginRight;

    // 1. Vibrant dual-segment top accent stripe (6pt)
    _drawRect(0, h - 6, w * 0.72, 6, fill: accent);
    _drawRect(w * 0.72, h - 6, w * 0.28, 6, fill: accentSecondary);

    // 2. Top brand row: Z emblem + ZWANANE wordmark on left, Type pill on right
    final brandY = h - 42;
    _drawZwananeEmblem(ml, brandY - 2, 22);
    _drawText(
      'ZWANANE',
      x: ml + 30,
      y: brandY + 8,
      font: 'F2',
      size: 13.5,
      color: _inkPrimary,
    );
    _drawText(
      'DECENTRALIZED PERSONAL OS  |  PRINT EDITION',
      x: ml + 30,
      y: brandY - 2.5,
      font: 'F1',
      size: 7.2,
      color: _inkMuted,
    );

    // Right document type pill
    final pillText = _sanitize(docTypeLabel).toUpperCase();
    final pillTextW = _measureText(pillText, size: 8.2, bold: true);
    final pillW = pillTextW + 20;
    final pillX = w - mr - pillW;
    _drawRoundedRect(pillX, brandY + 1, pillW, 18, 5, fill: accentSoft, stroke: accent, lineWidth: 0.8);
    _drawText(
      pillText,
      x: pillX + 10,
      y: brandY + 7,
      font: 'F2',
      size: 8.2,
      color: accent,
    );

    // Thin accent divider below brand bar
    _drawLine(ml, brandY - 12, w - mr, brandY - 12, color: _borderColor, width: 0.7);

    // 3. Large Document Title
    double y = brandY - 34;
    final titleLines = _wrapText(title, maxWidth: ZwananePdfGenerator.contentWidth, size: 19, bold: true);
    for (final line in titleLines) {
      _drawText(line, x: ml, y: y, font: 'F2', size: 19, color: _inkPrimary);
      y -= 23.5;
    }
    y += 4;

    // 4. Structured Metadata Card
    if (metadata.isNotEmpty) {
      final rows = (metadata.length / 2).ceil();
      final cardHeight = 16.0 + rows * 24.0;
      final cardBottom = y - cardHeight;

      _drawRoundedRect(
        ml,
        cardBottom,
        ZwananePdfGenerator.contentWidth,
        cardHeight,
        6,
        fill: accentSoft,
        stroke: _borderColor,
        lineWidth: 0.7,
      );
      // Left bold color ribbon
      _drawRect(ml, cardBottom, 4.0, cardHeight, fill: accent);

      final colW = (ZwananePdfGenerator.contentWidth - 28) / 2;
      for (int i = 0; i < metadata.length; i++) {
        final col = i % 2;
        final row = i ~/ 2;
        final cellX = ml + 14 + col * colW;
        final cellTopY = y - 13 - row * 24;
        final label = metadata[i].$1.toUpperCase();
        final value = _truncateToWidth(metadata[i].$2, maxWidth: colW - 10, size: 9.2, bold: true);

        _drawText(label, x: cellX, y: cellTopY, font: 'F2', size: 6.8, color: _inkMuted);
        _drawText(value, x: cellX, y: cellTopY - 10.5, font: 'F2', size: 9.2, color: _inkPrimary);
      }

      y = cardBottom - 18;
    } else {
      y -= 10;
    }

    _cursorY = y;
  }

  void _renderContinuationHeader() {
    final w = ZwananePdfGenerator.pageWidth;
    final h = ZwananePdfGenerator.pageHeight;
    final ml = ZwananePdfGenerator.marginLeft;
    final mr = ZwananePdfGenerator.marginRight;

    _drawRect(0, h - 4, w * 0.72, 4, fill: accent);
    _drawRect(w * 0.72, h - 4, w * 0.28, 4, fill: accentSecondary);

    final headerY = h - 30;
    _drawZwananeEmblem(ml, headerY - 3, 13);
    final shortTitle = _truncateToWidth(title, maxWidth: 290, size: 9.2, bold: true);
    _drawText(
      'ZWANANE  |  $shortTitle',
      x: ml + 19,
      y: headerY,
      font: 'F2',
      size: 9.2,
      color: _inkSecondary,
    );

    final badge = _sanitize(docTypeLabel).toUpperCase();
    final bw = _measureText(badge, size: 7.5, bold: true);
    _drawText(badge, x: w - mr - bw, y: headerY, font: 'F2', size: 7.5, color: accent);

    _drawLine(ml, headerY - 9, w - mr, headerY - 9, color: _borderColor, width: 0.6);
    _cursorY = headerY - 26;
  }

  void addSectionLabel(String label) {
    _ensureSpace(34);
    final ml = ZwananePdfGenerator.marginLeft;
    _cursorY -= 4;
    _drawRect(ml, _cursorY - 2, 3, 11, fill: accent);
    _drawText(
      label.toUpperCase(),
      x: ml + 9,
      y: _cursorY,
      font: 'F2',
      size: 9.5,
      color: accent,
    );
    _drawLine(
      ml,
      _cursorY - 6,
      ZwananePdfGenerator.pageWidth - ZwananePdfGenerator.marginRight,
      _cursorY - 6,
      color: _borderColor,
      width: 0.5,
    );
    _cursorY -= 18;
  }

  void addMutedNotice(String text) {
    _ensureSpace(24);
    _drawText(
      text,
      x: ZwananePdfGenerator.marginLeft,
      y: _cursorY,
      font: 'F3',
      size: 10,
      color: _inkMuted,
    );
    _cursorY -= 18;
  }

  void addProgressBar({
    required int done,
    required int total,
    required String label,
  }) {
    _ensureSpace(34);
    final ml = ZwananePdfGenerator.marginLeft;
    final cw = ZwananePdfGenerator.contentWidth;
    final ratio = total <= 0 ? 0.0 : (done / total).clamp(0.0, 1.0);

    _drawText(label, x: ml, y: _cursorY, font: 'F2', size: 9.2, color: _inkSecondary);
    _cursorY -= 12;

    // Track
    _drawRoundedRect(ml, _cursorY, cw, 7.5, 3.5, fill: _surfaceTint, stroke: _borderColor, lineWidth: 0.6);
    if (ratio > 0.01) {
      _drawRoundedRect(
        ml,
        _cursorY,
        math.max(8.0, cw * ratio),
        7.5,
        3.5,
        fill: accent,
      );
    }
    _cursorY -= 16;
  }

  void addChecklistRow({
    required int index,
    required String title,
    required bool isDone,
    required bool shaded,
  }) {
    final ml = ZwananePdfGenerator.marginLeft;
    final cw = ZwananePdfGenerator.contentWidth;
    final textMaxW = cw - 54;
    final lines = _wrapText(title, maxWidth: textMaxW, size: 10.5);
    final rowH = math.max(24.0, lines.length * 14.5 + 10.0);

    _ensureSpace(rowH + 3);
    final rowBottom = _cursorY - rowH;

    if (shaded) {
      _drawRoundedRect(ml, rowBottom, cw, rowH, 4, fill: _surfaceTint);
    }
    _drawLine(ml, rowBottom, ml + cw, rowBottom, color: _borderColor, width: 0.35);

    // Drawn crisp print-friendly checkbox
    final boxX = ml + 10;
    final boxY = _cursorY - 17;
    if (isDone) {
      _drawRoundedRect(boxX, boxY, 11.5, 11.5, 2.5, fill: _emerald);
      // White checkmark inside box
      _cur.writeln('q ${_white.stroke} 1.5 w 1 J 1 j');
      _cur.writeln('${_f(boxX + 2.6)} ${_f(boxY + 5.8)} m ${_f(boxX + 4.9)} ${_f(boxY + 3.2)} l ${_f(boxX + 9.0)} ${_f(boxY + 8.6)} l S Q');
    } else {
      _drawRoundedRect(boxX, boxY, 11.5, 11.5, 2.5, fill: _white, stroke: _inkSecondary, lineWidth: 1.0);
    }

    // Item number
    _drawText(
      '$index.',
      x: ml + 28,
      y: _cursorY - 15,
      font: 'F2',
      size: 9,
      color: _inkMuted,
    );

    // Item title lines
    double ly = _cursorY - 15;
    for (final line in lines) {
      _drawText(
        line,
        x: ml + 46,
        y: ly,
        font: isDone ? 'F3' : 'F1',
        size: 10.5,
        color: isDone ? _inkMuted : _inkPrimary,
      );
      if (isDone) {
        final lineW = _measureText(line, size: 10.5);
        _drawLine(ml + 46, ly + 3.2, ml + 46 + lineW, ly + 3.2, color: _inkMuted, width: 0.6);
      }
      ly -= 14.5;
    }

    _cursorY = rowBottom - 2;
  }

  void addTimelineRow({
    required String timeRange,
    required String duration,
    required String title,
    required String category,
    required String status,
    required String notes,
    required bool isDone,
  }) {
    final ml = ZwananePdfGenerator.marginLeft;
    final cw = ZwananePdfGenerator.contentWidth;
    final bodyX = ml + 108;
    final bodyW = cw - 116;

    final titleLines = _wrapText(title, maxWidth: bodyW - 65, size: 10.8, bold: true);
    final noteLines = notes.trim().isEmpty
        ? <String>[]
        : _wrapText(notes.trim(), maxWidth: bodyW, size: 9.2);

    final rowH = math.max(
      36.0,
      14.0 + titleLines.length * 14.0 + 13.0 + (noteLines.isEmpty ? 0 : noteLines.length * 12.5 + 4),
    );
    _ensureSpace(rowH + 6);

    final bottom = _cursorY - rowH;
    _drawRoundedRect(ml, bottom, cw, rowH, 5, fill: _surfaceTint, stroke: _borderColor, lineWidth: 0.6);
    _drawRect(ml, bottom, 3.5, rowH, fill: isDone ? _emerald : accent);

    // Left time block
    _drawText(timeRange, x: ml + 10, y: _cursorY - 16, font: 'F2', size: 9.5, color: _inkPrimary);
    _drawText(duration, x: ml + 10, y: _cursorY - 28, font: 'F1', size: 8.5, color: _inkMuted);

    // Status pill at top-right
    final stW = _measureText(status, size: 7.5, bold: true) + 12;
    final stX = ml + cw - stW - 8;
    _drawRoundedRect(
      stX,
      _cursorY - 19,
      stW,
      13,
      3.5,
      fill: isDone ? const _PdfRgb(0.91, 0.98, 0.95) : accentSoft,
      stroke: isDone ? _emerald : accent,
      lineWidth: 0.6,
    );
    _drawText(
      status,
      x: stX + 6,
      y: _cursorY - 15,
      font: 'F2',
      size: 7.5,
      color: isDone ? _emerald : accent,
    );

    // Title + category + notes
    double ty = _cursorY - 16;
    for (final tl in titleLines) {
      _drawText(tl, x: bodyX, y: ty, font: 'F2', size: 10.8, color: isDone ? _inkMuted : _inkPrimary);
      ty -= 14.0;
    }
    _drawText(category, x: bodyX, y: ty, font: 'F2', size: 8.2, color: accent);
    ty -= 13.0;
    for (final nl in noteLines) {
      _drawText(nl, x: bodyX, y: ty, font: 'F1', size: 9.2, color: _inkSecondary);
      ty -= 12.5;
    }

    _cursorY = bottom - 7;
  }

  /// Parses structured Markdown / plain text with headings, tables, bullets, checklists,
  /// blockquotes, horizontal rules, and code blocks with smooth pagination.
  void addMarkdownContent(String raw) {
    final cleaned = ZwananeMarkdownHelper.cleanLinePreserving(raw);
    final lines = cleaned.split('\n');
    bool inCodeBlock = false;
    final codeBuffer = <String>[];

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];
      final trimmed = line.trim();

      if (trimmed.startsWith('```')) {
        if (inCodeBlock) {
          _renderCodeBlock(codeBuffer);
          codeBuffer.clear();
          inCodeBlock = false;
        } else {
          inCodeBlock = true;
        }
        continue;
      }

      if (inCodeBlock) {
        codeBuffer.add(line);
        continue;
      }

      // GFM Pipe Table block
      if (i + 1 < lines.length &&
          ZwananeMarkdownHelper.isTableHeaderPair(line, lines[i + 1])) {
        final tableLines = <String>[line, lines[i + 1]];
        int j = i + 2;
        while (j < lines.length &&
            lines[j].trim().isNotEmpty &&
            lines[j].contains('|') &&
            !lines[j].trim().startsWith('```') &&
            !lines[j].trim().startsWith('#')) {
          tableLines.add(lines[j]);
          j++;
        }
        final parsed = ZwananeMarkdownHelper.parseBlocks(tableLines.join('\n'));
        for (final b in parsed) {
          if (b is ZwananeMdTableBlock) {
            _renderMarkdownTable(b);
          }
        }
        i = j - 1;
        continue;
      }

      if (trimmed.isEmpty) {
        _cursorY -= 7.0;
        if (_cursorY < _bottomLimit) {
          _startNewPage(isFirstPage: false);
        }
        continue;
      }

      // Horizontal rule
      if (RegExp(r'^(-{3,}|\*{3,}|_{3,})$').hasMatch(trimmed)) {
        _ensureSpace(14);
        _drawLine(
          ZwananePdfGenerator.marginLeft,
          _cursorY - 4,
          ZwananePdfGenerator.pageWidth - ZwananePdfGenerator.marginRight,
          _cursorY - 4,
          color: _borderColor,
          width: 0.7,
        );
        _cursorY -= 12;
        continue;
      }

      // Headings (# / ## / ### / ####)
      final headingMatch = RegExp(r'^(#{1,6})\s+(.+)$').firstMatch(trimmed);
      if (headingMatch != null) {
        final lvl = headingMatch.group(1)!.length.clamp(1, 3);
        _renderHeading(headingMatch.group(2)!.trim(), level: lvl);
        continue;
      }

      // Markdown checklist items
      final checkMatch = RegExp(r'^[-*+]\s+\[([ xX])\]\s+(.+)$').firstMatch(trimmed);
      if (checkMatch != null) {
        final checked = checkMatch.group(1)!.toLowerCase() == 'x';
        final text = _stripInlineMarkdown(checkMatch.group(2)!);
        _renderBulletOrCheck(text, isCheck: true, checked: checked);
        continue;
      }

      // Unordered bullet
      final bulletMatch = RegExp(r'^[-*+•]\s+(.+)$').firstMatch(trimmed);
      if (bulletMatch != null) {
        final text = _stripInlineMarkdown(bulletMatch.group(1)!);
        _renderBulletOrCheck(text, isCheck: false, checked: false);
        continue;
      }

      // Numbered list
      final numMatch = RegExp(r'^(\d+[.)])\s+(.+)$').firstMatch(trimmed);
      if (numMatch != null) {
        _renderNumberedLine(numMatch.group(1)!, _stripInlineMarkdown(numMatch.group(2)!));
        continue;
      }

      // Blockquote
      if (trimmed.startsWith('> ')) {
        _renderBlockquote(_stripInlineMarkdown(trimmed.substring(2).trim()));
        continue;
      }

      // Regular paragraph
      _renderParagraph(_stripInlineMarkdown(trimmed));
    }

    if (inCodeBlock && codeBuffer.isNotEmpty) {
      _renderCodeBlock(codeBuffer);
    }
  }

  void _renderHeading(String text, {required int level}) {
    final size = level == 1 ? 14.5 : (level == 2 ? 12.5 : 11.2);
    final leading = size * 1.35;
    final clean = _stripInlineMarkdown(text);
    final wrapped = _wrapText(clean, maxWidth: ZwananePdfGenerator.contentWidth, size: size, bold: true);
    // Keep heading together with at least 2 lines of following body text
    _ensureSpace(wrapped.length * leading + 36);
    _cursorY -= level == 1 ? 8 : 5;

    final color = level == 2 ? _inkPrimary : accent;
    for (final l in wrapped) {
      _drawText(l, x: ZwananePdfGenerator.marginLeft, y: _cursorY, font: 'F2', size: size, color: color);
      _cursorY -= leading;
    }
    if (level == 1) {
      _drawLine(
        ZwananePdfGenerator.marginLeft,
        _cursorY + 4,
        ZwananePdfGenerator.pageWidth - ZwananePdfGenerator.marginRight,
        _cursorY + 4,
        color: _borderColor,
        width: 0.7,
      );
      _cursorY -= 5;
    } else {
      _cursorY -= 2;
    }
  }

  void _renderParagraph(String text) {
    final wrapped = _wrapText(text, maxWidth: ZwananePdfGenerator.contentWidth, size: 10.4);
    for (final line in wrapped) {
      _ensureSpace(15.5);
      _drawText(
        line,
        x: ZwananePdfGenerator.marginLeft,
        y: _cursorY,
        font: 'F1',
        size: 10.4,
        color: _inkPrimary,
      );
      _cursorY -= 15.2;
    }
    _cursorY -= 3.0;
  }

  void _renderBulletOrCheck(String text, {required bool isCheck, required bool checked}) {
    final ml = ZwananePdfGenerator.marginLeft;
    final indent = isCheck ? 22.0 : 16.0;
    final wrapped = _wrapText(text, maxWidth: ZwananePdfGenerator.contentWidth - indent, size: 10.3);
    for (int i = 0; i < wrapped.length; i++) {
      _ensureSpace(15.5);
      if (i == 0) {
        if (isCheck) {
          final bx = ml + 4;
          final by = _cursorY - 1.5;
          if (checked) {
            _drawRoundedRect(bx, by, 9.5, 9.5, 2, fill: _emerald);
            _cur.writeln('q ${_white.stroke} 1.3 w 1 J 1 j');
            _cur.writeln('${_f(bx + 2.0)} ${_f(by + 4.8)} m ${_f(bx + 4.0)} ${_f(by + 2.6)} l ${_f(bx + 7.5)} ${_f(by + 7.2)} l S Q');
          } else {
            _drawRoundedRect(bx, by, 9.5, 9.5, 2, fill: _white, stroke: _inkSecondary, lineWidth: 0.9);
          }
        } else {
          // Crisp colored circular bullet dot
          _drawCircle(ml + 6.5, _cursorY + 3.2, 2.2, fill: accent);
        }
      }
      _drawText(
        wrapped[i],
        x: ml + indent,
        y: _cursorY,
        font: checked ? 'F3' : 'F1',
        size: 10.3,
        color: checked ? _inkMuted : _inkPrimary,
      );
      _cursorY -= 15.0;
    }
    _cursorY -= 2.0;
  }

  void _renderNumberedLine(String number, String text) {
    final ml = ZwananePdfGenerator.marginLeft;
    const indent = 22.0;
    final wrapped = _wrapText(text, maxWidth: ZwananePdfGenerator.contentWidth - indent, size: 10.3);
    for (int i = 0; i < wrapped.length; i++) {
      _ensureSpace(15.5);
      if (i == 0) {
        _drawText(number, x: ml + 2, y: _cursorY, font: 'F2', size: 9.8, color: accent);
      }
      _drawText(wrapped[i], x: ml + indent, y: _cursorY, font: 'F1', size: 10.3, color: _inkPrimary);
      _cursorY -= 15.0;
    }
    _cursorY -= 2.0;
  }

  void _renderBlockquote(String text) {
    final ml = ZwananePdfGenerator.marginLeft;
    final wrapped = _wrapText(text, maxWidth: ZwananePdfGenerator.contentWidth - 26, size: 10.0);
    final boxH = wrapped.length * 14.5 + 12.0;
    _ensureSpace(boxH + 6);
    final bottom = _cursorY - boxH + 8;
    _drawRoundedRect(ml, bottom, ZwananePdfGenerator.contentWidth, boxH, 4, fill: accentSoft);
    _drawRect(ml, bottom, 3.2, boxH, fill: accent);

    double ty = _cursorY - 5;
    for (final line in wrapped) {
      _drawText(line, x: ml + 14, y: ty, font: 'F3', size: 10.0, color: _inkSecondary);
      ty -= 14.5;
    }
    _cursorY = bottom - 10;
  }

  void _renderCodeBlock(List<String> rawLines) {
    if (rawLines.isEmpty) return;
    final ml = ZwananePdfGenerator.marginLeft;
    final cw = ZwananePdfGenerator.contentWidth;
    final wrapped = <String>[];
    for (final raw in rawLines) {
      if (raw.isEmpty) {
        wrapped.add('');
      } else {
        wrapped.addAll(_wrapMonospace(raw, maxChars: 80));
      }
    }

    // Chunk across pages cleanly if a code block is tall
    int idx = 0;
    while (idx < wrapped.length) {
      final availLines = ((_cursorY - _bottomLimit - 20) / 12.2).floor();
      if (availLines < 2) {
        _startNewPage(isFirstPage: false);
        continue;
      }
      final take = math.min(availLines, wrapped.length - idx);
      final chunk = wrapped.sublist(idx, idx + take);
      final boxH = chunk.length * 12.2 + 14.0;
      final bottom = _cursorY - boxH + 6;
      _drawRoundedRect(ml, bottom, cw, boxH, 4, fill: _surfaceTint, stroke: _borderColor, lineWidth: 0.6);

      double ty = _cursorY - 8;
      for (final cl in chunk) {
        _drawText(cl, x: ml + 10, y: ty, font: 'F4', size: 8.8, color: _inkPrimary);
        ty -= 12.2;
      }
      _cursorY = bottom - 10;
      idx += take;
    }
  }

  /// Renders a bordered, zebra-striped GFM Markdown table with multi-line cell
  /// wrapping and clean header repetition across PDF page breaks.
  void _renderMarkdownTable(ZwananeMdTableBlock table) {
    final colCount = table.headers.length;
    if (colCount == 0) return;

    final ml = ZwananePdfGenerator.marginLeft;
    final cw = ZwananePdfGenerator.contentWidth;
    const cellPadX = 6.0;
    const cellPadY = 5.0;
    const fontSize = 8.6;
    const lineLeading = 11.4;

    // Proportional column widths based on max text length per column
    final weights = <double>[];
    for (int c = 0; c < colCount; c++) {
      int maxLen = _stripInlineMarkdown(table.headers[c]).length;
      for (final row in table.rows) {
        if (c < row.length) {
          final clean = _stripInlineMarkdown(row[c]);
          for (final seg in clean.split('\n')) {
            if (seg.length > maxLen) maxLen = seg.length;
          }
        }
      }
      weights.add(maxLen.clamp(6, 36).toDouble());
    }
    final totalWeight = weights.fold<double>(0, (a, b) => a + b);
    final colWidths = weights.map((w) => (w / totalWeight) * cw).toList();

    List<List<String>> wrapRow(List<String> cells, {required bool bold}) {
      return List.generate(colCount, (c) {
        final rawCell = c < cells.length ? cells[c] : '';
        final clean = _stripInlineMarkdown(rawCell);
        final out = <String>[];
        for (final para in clean.split('\n')) {
          final t = para.trim();
          if (t.isEmpty) {
            if (out.isEmpty) out.add('');
          } else {
            out.addAll(
              _wrapText(
                t,
                maxWidth: math.max(24.0, colWidths[c] - cellPadX * 2),
                size: fontSize,
                bold: bold,
              ),
            );
          }
        }
        return out.isEmpty ? [''] : out;
      });
    }

    double measureRowHeight(List<List<String>> wrappedCells) {
      int maxLines = 1;
      for (final lines in wrappedCells) {
        if (lines.length > maxLines) maxLines = lines.length;
      }
      return maxLines * lineLeading + cellPadY * 2;
    }

    void drawRow(
      List<List<String>> wrappedCells,
      double rowH, {
      required bool isHeader,
      required bool zebra,
    }) {
      final bottom = _cursorY - rowH;
      final fillColor = isHeader
          ? accentSoft
          : (zebra ? _surfaceTint : _white);
      _drawRect(
        ml,
        bottom,
        cw,
        rowH,
        fill: fillColor,
      );
      _drawLine(ml, _cursorY, ml + cw, _cursorY, color: _borderColor, width: 0.6);
      _drawLine(ml, bottom, ml + cw, bottom, color: _borderColor, width: 0.6);
      _drawLine(ml, bottom, ml, _cursorY, color: _borderColor, width: 0.6);
      _drawLine(ml + cw, bottom, ml + cw, _cursorY, color: _borderColor, width: 0.6);
      double x = ml;
      for (int c = 0; c < colCount; c++) {
        if (c > 0) {
          _drawLine(x, bottom, x, _cursorY, color: _borderColor, width: 0.5);
        }
        double ty = _cursorY - cellPadY - fontSize;
        for (final line in wrappedCells[c]) {
          _drawText(
            line,
            x: x + cellPadX,
            y: ty,
            font: isHeader ? 'F2' : 'F1',
            size: fontSize,
            color: _inkPrimary,
          );
          ty -= lineLeading;
        }
        x += colWidths[c];
      }
      _cursorY = bottom;
    }

    final headerWrapped = wrapRow(table.headers, bold: true);
    final headerH = measureRowHeight(headerWrapped);
    _cursorY -= 4.0;
    _ensureSpace(headerH + 22.0);
    drawRow(headerWrapped, headerH, isHeader: true, zebra: false);

    for (int r = 0; r < table.rows.length; r++) {
      final rowWrapped = wrapRow(table.rows[r], bold: false);
      final rowH = measureRowHeight(rowWrapped);
      if (_cursorY - rowH < _bottomLimit) {
        _startNewPage(isFirstPage: false);
        drawRow(headerWrapped, headerH, isHeader: true, zebra: false);
      }
      drawRow(rowWrapped, rowH, isHeader: false, zebra: r.isOdd);
    }

    _cursorY -= 10.0;
  }

  /// Renders the signature Zwanane closing card on the final page (advancing to
  /// a fresh page cleanly if remaining room is tight).
  void addFinalColophon() {
    const cardHeight = 96.0;
    _ensureSpace(cardHeight + 18.0);
    _cursorY -= 12.0;

    final ml = ZwananePdfGenerator.marginLeft;
    final cw = ZwananePdfGenerator.contentWidth;
    final bottom = _cursorY - cardHeight;

    // Clean print-friendly tinted signature card
    _drawRoundedRect(ml, bottom, cw, cardHeight, 8, fill: accentSoft, stroke: accent, lineWidth: 0.9);
    // Dual-tone top ribbon inside card
    _drawRect(ml, bottom + cardHeight - 4, cw * 0.68, 4, fill: accent);
    _drawRect(ml + cw * 0.68, bottom + cardHeight - 4, cw * 0.32, 4, fill: accentSecondary);

    // Small Zwanane emblem + generated-by attribution
    _drawZwananeEmblem(ml + 14, bottom + cardHeight - 36, 20);
    _drawText(
      'Document generated by Zwanane Ecosystem (v${AppConstants.appVersion}+${AppConstants.appBuildNumber})',
      x: ml + 42,
      y: bottom + cardHeight - 23,
      font: 'F2',
      size: 9.8,
      color: _inkPrimary,
    );
    _drawText(
      'Crafted by mphatic  --  The Teqmaster   |   100% Offline Decentralized Personal OS',
      x: ml + 42,
      y: bottom + cardHeight - 35.5,
      font: 'F1',
      size: 8.4,
      color: _inkSecondary,
    );

    // Subtle divider inside colophon card
    _drawLine(ml + 14, bottom + 42, ml + cw - 14, bottom + 42, color: _borderColor, width: 0.6);

    // Signature quote centered in rich accent italic
    final quoteText = '"${ZwananePdfGenerator.colophonQuote}"';
    final quoteW = _measureText(quoteText, size: 10.6);
    final quoteX = ml + math.max(14.0, (cw - quoteW) / 2);
    _drawText(
      quoteText,
      x: quoteX,
      y: bottom + 21,
      font: 'F3',
      size: 10.6,
      color: accent,
    );

    _cursorY = bottom - 8;
  }

  /// Appends crisp footers with `Page X of Y` & Zwanane branding to every page,
  /// then serializes all PDF 1.4 objects + exact byte-offset xref table.
  Uint8List build() {
    final totalPages = _pages.length;
    final ml = ZwananePdfGenerator.marginLeft;
    final mr = ZwananePdfGenerator.marginRight;
    final w = ZwananePdfGenerator.pageWidth;

    for (int i = 0; i < totalPages; i++) {
      final buf = _pages[i];
      // Footer divider line
      buf.writeln('q ${_borderColor.stroke} 0.6 w ${_f(ml)} 46.0 m ${_f(w - mr)} 46.0 l S Q');
      // Accent mini dot
      _appendCircle(buf, ml + 3, 33.2, 2.2, accent);
      // Left branding
      _appendText(
        buf,
        'Zwanane Ecosystem  |  mphatic -- The Teqmaster',
        x: ml + 10,
        y: 30.2,
        font: 'F1',
        size: 8.0,
        color: _inkMuted,
      );
      // Right `Page X of Y`
      final pageStr = 'Page ${i + 1} of $totalPages';
      final pw = _measureText(pageStr, size: 8.4, bold: true);
      _appendText(
        buf,
        pageStr,
        x: w - mr - pw,
        y: 30.2,
        font: 'F2',
        size: 8.4,
        color: _inkSecondary,
      );
    }

    return _assemblePdfBytes();
  }

  Uint8List _assemblePdfBytes() {
    // Object numbering:
    // 1: Catalog
    // 2: Pages
    // 3: Font F1 (Helvetica)
    // 4: Font F2 (Helvetica-Bold)
    // 5: Font F3 (Helvetica-Oblique)
    // 6: Font F4 (Courier)
    // For each page p (0..N-1):
    //   contentObj = 7 + p*2
    //   pageObj    = 8 + p*2
    final nPages = _pages.length;
    final totalObjects = 6 + nPages * 2;
    final pageObjIds = List.generate(nPages, (i) => 8 + i * 2);

    final out = BytesBuilder(copy: false);
    final offsets = List<int>.filled(totalObjects + 1, 0);

    void writeAscii(String s) {
      out.add(latin1.encode(s));
    }

    void writeObj(int id, String body) {
      offsets[id] = out.length;
      writeAscii('$id 0 obj\n$body\nendobj\n');
    }

    writeAscii('%PDF-1.4\n%\xE2\xE3\xCF\xD3\n');

    writeObj(1, '<< /Type /Catalog /Pages 2 0 R >>');
    writeObj(
      2,
      '<< /Type /Pages /Kids [${pageObjIds.map((id) => '$id 0 R').join(' ')}] /Count $nPages >>',
    );
    writeObj(3, '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>');
    writeObj(4, '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>');
    writeObj(5, '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Oblique /Encoding /WinAnsiEncoding >>');
    writeObj(6, '<< /Type /Font /Subtype /Type1 /BaseFont /Courier /Encoding /WinAnsiEncoding >>');

    for (int i = 0; i < nPages; i++) {
      final contentId = 7 + i * 2;
      final pageId = 8 + i * 2;
      final streamBytes = latin1.encode(_pages[i].toString());
      offsets[contentId] = out.length;
      writeAscii('$contentId 0 obj\n<< /Length ${streamBytes.length} >>\nstream\n');
      out.add(streamBytes);
      writeAscii('\nendstream\nendobj\n');

      writeObj(
        pageId,
        '<< /Type /Page /Parent 2 0 R '
        '/MediaBox [0 0 ${ZwananePdfGenerator.pageWidth.toStringAsFixed(2)} ${ZwananePdfGenerator.pageHeight.toStringAsFixed(2)}] '
        '/Resources << /Font << /F1 3 0 R /F2 4 0 R /F3 5 0 R /F4 6 0 R >> >> '
        '/Contents $contentId 0 R >>',
      );
    }

    final xrefOffset = out.length;
    writeAscii('xref\n0 ${totalObjects + 1}\n');
    writeAscii('0000000000 65535 f \n');
    for (int id = 1; id <= totalObjects; id++) {
      final offStr = offsets[id].toString().padLeft(10, '0');
      writeAscii('$offStr 00000 n \n');
    }

    writeAscii(
      'trailer\n<< /Size ${totalObjects + 1} /Root 1 0 R >>\n'
      'startxref\n$xrefOffset\n%%EOF\n',
    );

    return out.takeBytes();
  }

  // =================== PRIMITIVE VECTOR DRAWING HELPERS ===================

  void _drawZwananeEmblem(double x, double y, double size) {
    _drawRoundedRect(x, y, size, size, size * 0.22, fill: accent);
    final pad = size * 0.24;
    final sw = math.max(1.4, size * 0.13);
    _cur.writeln('q ${_white.stroke} ${_f(sw)} w 1 J 1 j');
    _cur.writeln(
      '${_f(x + pad)} ${_f(y + size - pad)} m '
      '${_f(x + size - pad)} ${_f(y + size - pad)} l '
      '${_f(x + pad)} ${_f(y + pad)} l '
      '${_f(x + size - pad)} ${_f(y + pad)} l S Q',
    );
  }

  void _drawRect(double x, double y, double w, double h, {_PdfRgb? fill}) {
    if (fill == null) return;
    _cur.writeln('q ${fill.fill} ${_f(x)} ${_f(y)} ${_f(w)} ${_f(h)} re f Q');
  }

  void _drawRoundedRect(
    double x,
    double y,
    double w,
    double h,
    double r, {
    _PdfRgb? fill,
    _PdfRgb? stroke,
    double lineWidth = 1.0,
  }) {
    final radius = math.min(r, math.min(w / 2, h / 2));
    final k = radius * 0.55228475;
    _cur.writeln('q');
    if (fill != null) _cur.writeln(fill.fill);
    if (stroke != null) {
      _cur.writeln('${stroke.stroke} ${_f(lineWidth)} w');
    }

    _cur.writeln('${_f(x + radius)} ${_f(y)} m');
    _cur.writeln('${_f(x + w - radius)} ${_f(y)} l');
    _cur.writeln('${_f(x + w - radius + k)} ${_f(y)} ${_f(x + w)} ${_f(y + radius - k)} ${_f(x + w)} ${_f(y + radius)} c');
    _cur.writeln('${_f(x + w)} ${_f(y + h - radius)} l');
    _cur.writeln('${_f(x + w)} ${_f(y + h - radius + k)} ${_f(x + w - radius + k)} ${_f(y + h)} ${_f(x + w - radius)} ${_f(y + h)} c');
    _cur.writeln('${_f(x + radius)} ${_f(y + h)} l');
    _cur.writeln('${_f(x + radius - k)} ${_f(y + h)} ${_f(x)} ${_f(y + h - radius + k)} ${_f(x)} ${_f(y + h - radius)} c');
    _cur.writeln('${_f(x)} ${_f(y + radius)} l');
    _cur.writeln('${_f(x)} ${_f(y + radius - k)} ${_f(x + radius - k)} ${_f(y)} ${_f(x + radius)} ${_f(y)} c');
    _cur.writeln('h');

    if (fill != null && stroke != null) {
      _cur.writeln('B');
    } else if (fill != null) {
      _cur.writeln('f');
    } else if (stroke != null) {
      _cur.writeln('S');
    }
    _cur.writeln('Q');
  }

  void _drawLine(
    double x1,
    double y1,
    double x2,
    double y2, {
    required _PdfRgb color,
    double width = 0.8,
  }) {
    _cur.writeln('q ${color.stroke} ${_f(width)} w ${_f(x1)} ${_f(y1)} m ${_f(x2)} ${_f(y2)} l S Q');
  }

  void _drawCircle(double cx, double cy, double r, {required _PdfRgb fill}) {
    _appendCircle(_cur, cx, cy, r, fill);
  }

  void _appendCircle(StringBuffer buf, double cx, double cy, double r, _PdfRgb fill) {
    final k = r * 0.55228475;
    buf.writeln('q ${fill.fill}');
    buf.writeln('${_f(cx + r)} ${_f(cy)} m');
    buf.writeln('${_f(cx + r)} ${_f(cy + k)} ${_f(cx + k)} ${_f(cy + r)} ${_f(cx)} ${_f(cy + r)} c');
    buf.writeln('${_f(cx - k)} ${_f(cy + r)} ${_f(cx - r)} ${_f(cy + k)} ${_f(cx - r)} ${_f(cy)} c');
    buf.writeln('${_f(cx - r)} ${_f(cy - k)} ${_f(cx - k)} ${_f(cy - r)} ${_f(cx)} ${_f(cy - r)} c');
    buf.writeln('${_f(cx + k)} ${_f(cy - r)} ${_f(cx + r)} ${_f(cy - k)} ${_f(cx + r)} ${_f(cy)} c f Q');
  }

  void _drawText(
    String text, {
    required double x,
    required double y,
    required String font,
    required double size,
    required _PdfRgb color,
  }) {
    _appendText(_cur, text, x: x, y: y, font: font, size: size, color: color);
  }

  void _appendText(
    StringBuffer buf,
    String text, {
    required double x,
    required double y,
    required String font,
    required double size,
    required _PdfRgb color,
  }) {
    final escaped = _escapePdfString(_sanitize(text));
    buf.writeln(
      'BT ${color.fill} /$font ${_f(size)} Tf 1 0 0 1 ${_f(x)} ${_f(y)} Tm ($escaped) Tj ET',
    );
  }

  // =================== TEXT METRICS & SANITIZATION ===================

  String _f(double v) => v.toStringAsFixed(2);

  static String _stripInlineMarkdown(String s) {
    return s
        .replaceAllMapped(RegExp(r'\*\*(.+?)\*\*'), (m) => m.group(1)!)
        .replaceAllMapped(RegExp(r'__(.+?)__'), (m) => m.group(1)!)
        .replaceAllMapped(RegExp(r'`([^`]+)`'), (m) => m.group(1)!)
        .replaceAllMapped(RegExp(r'\[([^\]]+)\]\(([^)]+)\)'), (m) => '${m.group(1)} (${m.group(2)})');
  }

  static String _sanitize(String input) {
    final replaced = input
        .replaceAll('\u2014', '--') // em dash
        .replaceAll('\u2013', '-') // en dash
        .replaceAll('\u2022', '*') // bullet
        .replaceAll('\u2018', "'")
        .replaceAll('\u2019', "'")
        .replaceAll('\u201C', '"')
        .replaceAll('\u201D', '"')
        .replaceAll('\u2026', '...')
        .replaceAll('\u2192', '->')
        .replaceAll('\u2190', '<-')
        .replaceAll('\u2713', '[x]')
        .replaceAll('\u2714', '[x]')
        .replaceAll('\u00D7', 'x')
        .replaceAll('\u2264', '<=')
        .replaceAll('\u2265', '>=')
        .replaceAll('\t', '    ');

    final sb = StringBuffer();
    for (final rune in replaced.runes) {
      if (rune >= 32 && rune <= 126) {
        sb.writeCharCode(rune);
      } else if (rune == 160) {
        sb.write(' ');
      }
    }
    return sb.toString();
  }

  static String _escapePdfString(String s) {
    return s
        .replaceAll(r'\', r'\\')
        .replaceAll('(', r'\(')
        .replaceAll(')', r'\)')
        .replaceAll('\r', '')
        .replaceAll('\n', ' ');
  }

  static double _charWidthFactor(int codeUnit, {bool bold = false}) {
    final scale = bold ? 1.06 : 1.0;
    if (codeUnit == 32) return 0.28 * scale; // space
    if (codeUnit == 105 || codeUnit == 108 || codeUnit == 73 || codeUnit == 124 || codeUnit == 33 || codeUnit == 46 || codeUnit == 44 || codeUnit == 58 || codeUnit == 59 || codeUnit == 39) {
      return 0.27 * scale; // i l I | ! . , : ; '
    }
    if (codeUnit == 102 || codeUnit == 106 || codeUnit == 114 || codeUnit == 116 || codeUnit == 40 || codeUnit == 41 || codeUnit == 45 || codeUnit == 47) {
      return 0.34 * scale; // f j r t ( ) - /
    }
    if (codeUnit == 109 || codeUnit == 119 || codeUnit == 77 || codeUnit == 87 || codeUnit == 64 || codeUnit == 37) {
      return 0.86 * scale; // m w M W @ %
    }
    if (codeUnit >= 65 && codeUnit <= 90) {
      return 0.67 * scale; // Uppercase A-Z
    }
    return 0.54 * scale;
  }

  static double _measureText(String text, {required double size, bool bold = false}) {
    final clean = _sanitize(text);
    double sum = 0;
    for (int i = 0; i < clean.length; i++) {
      sum += _charWidthFactor(clean.codeUnitAt(i), bold: bold) * size;
    }
    return sum;
  }

  static String _truncateToWidth(
    String text, {
    required double maxWidth,
    required double size,
    bool bold = false,
  }) {
    final clean = _sanitize(text);
    if (_measureText(clean, size: size, bold: bold) <= maxWidth) return clean;
    final sb = StringBuffer();
    double w = _measureText('...', size: size, bold: bold);
    for (int i = 0; i < clean.length; i++) {
      final cw = _charWidthFactor(clean.codeUnitAt(i), bold: bold) * size;
      if (w + cw > maxWidth) break;
      w += cw;
      sb.writeCharCode(clean.codeUnitAt(i));
    }
    return '${sb.toString().trimRight()}...';
  }

  static List<String> _wrapText(
    String text, {
    required double maxWidth,
    required double size,
    bool bold = false,
  }) {
    final clean = _sanitize(text).trim();
    if (clean.isEmpty) return const [''];
    final words = clean.split(RegExp(r'\s+'));
    final lines = <String>[];
    final current = StringBuffer();

    for (final word in words) {
      if (current.isEmpty) {
        if (_measureText(word, size: size, bold: bold) <= maxWidth) {
          current.write(word);
        } else {
          // Hard split overly long token (e.g. URL)
          String chunk = '';
          for (int i = 0; i < word.length; i++) {
            final next = '$chunk${word[i]}';
            if (_measureText(next, size: size, bold: bold) > maxWidth && chunk.isNotEmpty) {
              lines.add(chunk);
              chunk = word[i];
            } else {
              chunk = next;
            }
          }
          current.write(chunk);
        }
      } else {
        final candidate = '${current.toString()} $word';
        if (_measureText(candidate, size: size, bold: bold) <= maxWidth) {
          current.write(' $word');
        } else {
          lines.add(current.toString());
          current.clear();
          current.write(word);
        }
      }
    }
    if (current.isNotEmpty) {
      lines.add(current.toString());
    }
    return lines;
  }

  static List<String> _wrapMonospace(String line, {required int maxChars}) {
    final clean = _sanitize(line);
    if (clean.length <= maxChars) return [clean];
    final out = <String>[];
    for (int i = 0; i < clean.length; i += maxChars) {
      out.add(clean.substring(i, math.min(i + maxChars, clean.length)));
    }
    return out;
  }
}
