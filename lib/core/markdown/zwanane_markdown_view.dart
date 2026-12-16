import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../theme/theme.dart';
import 'zwanane_markdown_helper.dart';

enum ZwananeMarkdownVariant {
  /// Authentic Notak diary paper feel: PatrickHand typography, ruled-paper harmony,
  /// crisp tabular cards for wide AI tables, and strict single-line-break preservation.
  notakPaper,

  /// Clean modern Okum card typography with accent-tinted headings, quotes,
  /// scrollable AI tables, and interactive checklists.
  okumCard,

  /// Compact crisp layout tailored for Focusy AI chat bubbles & Focus Room .md docs.
  chatCompact,
}

/// Shared, offline, crash-proof Markdown & AI-Table renderer for Notak, Focus Room,
/// Okum, Focusy AI, and Ulwazi `.md` documents.
///
/// Key guarantees:
/// - `softLineBreak: true` everywhere so handwritten single-Enter lines NEVER wrap into blobs.
/// - Bulletproof horizontally-scrollable [ZwananeMarkdownTable] cards with `<br>` support,
///   inline bold/italic/code, column alignment, zebra rows, and 1-tap Copy.
/// - Styled [ZwananeCodeBlock] cards with language badge and 1-tap Copy.
/// - Interactive `- [ ]` / `- [x]` checklists mapped 1:1 to source line indices.
class ZwananeMarkdownView extends StatelessWidget {
  final String data;
  final ZwananeMarkdownVariant variant;
  final Color? accentColor;
  final bool selectable;
  final bool scrollable;
  final ScrollController? scrollController;
  final EdgeInsetsGeometry padding;
  final ValueChanged<int>? onToggleCheckbox;
  final VoidCallback? onRequestEdit;
  final bool showContinueWritingHint;

  const ZwananeMarkdownView({
    super.key,
    required this.data,
    this.variant = ZwananeMarkdownVariant.okumCard,
    this.accentColor,
    this.selectable = true,
    this.scrollable = false,
    this.scrollController,
    this.padding = EdgeInsets.zero,
    this.onToggleCheckbox,
    this.onRequestEdit,
    this.showContinueWritingHint = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = accentColor ??
        (variant == ZwananeMarkdownVariant.notakPaper
            ? AppColors.primaryLight
            : AppColors.okumPurpleLight);

    final blocks = ZwananeMarkdownHelper.parseBlocks(data);
    final styleSheet = _buildStyleSheet(context, isDark, accent);

    final contentChildren = <Widget>[];
    for (int i = 0; i < blocks.length; i++) {
      final block = blocks[i];
      if (i > 0) {
        contentChildren.add(SizedBox(height: variant == ZwananeMarkdownVariant.chatCompact ? 8 : 12));
      }
      switch (block) {
        case ZwananeMdTextBlock():
          contentChildren.add(
            MarkdownBody(
              data: block.markdown,
              selectable: selectable,
              softLineBreak: true,
              shrinkWrap: true,
              fitContent: false,
              styleSheet: styleSheet,
              onTapLink: (text, href, title) {
                if (href != null && href.isNotEmpty) {
                  Clipboard.setData(ClipboardData(text: href));
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                    SnackBar(
                      content: Text('Copied link: $href'),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                }
              },
            ),
          );
        case ZwananeMdTableBlock():
          contentChildren.add(
            ZwananeMarkdownTable(
              table: block,
              accentColor: accent,
              compact: variant == ZwananeMarkdownVariant.chatCompact,
            ),
          );
        case ZwananeMdCodeBlock():
          contentChildren.add(
            ZwananeCodeBlock(
              codeBlock: block,
              accentColor: accent,
              compact: variant == ZwananeMarkdownVariant.chatCompact,
            ),
          );
        case ZwananeMdChecklistBlock():
          contentChildren.add(
            _ZwananeChecklistBlockView(
              block: block,
              variant: variant,
              accentColor: accent,
              onToggleCheckbox: onToggleCheckbox,
            ),
          );
      }
    }

    if (showContinueWritingHint && onRequestEdit != null) {
      contentChildren.add(const SizedBox(height: 18));
      contentChildren.add(
        InkWell(
          key: const Key('markdown_continue_writing_zone'),
          onTap: onRequestEdit,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: accent.withValues(alpha: 0.16),
              ),
              color: accent.withValues(alpha: 0.04),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.edit_note_rounded,
                  size: 16,
                  color: AppColors.textMuted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Tap here to keep writing or edit notes...',
                    style: TextStyle(
                      fontFamily: variant == ZwananeMarkdownVariant.notakPaper
                          ? 'PatrickHand'
                          : null,
                      fontSize: variant == ZwananeMarkdownVariant.notakPaper ? 16 : 13,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    Widget body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: contentChildren,
    );

    if (scrollable) {
      return SingleChildScrollView(
        controller: scrollController,
        padding: padding,
        child: body,
      );
    }

    if (padding != EdgeInsets.zero) {
      return Padding(padding: padding, child: body);
    }
    return body;
  }

  MarkdownStyleSheet _buildStyleSheet(
    BuildContext context,
    bool isDark,
    Color accent,
  ) {
    final isNotak = variant == ZwananeMarkdownVariant.notakPaper;
    final isCompact = variant == ZwananeMarkdownVariant.chatCompact;

    final bodyFontFamily = isNotak ? 'PatrickHand' : null;
    final bodySize = isNotak ? 18.0 : (isCompact ? 13.5 : 14.5);
    final bodyHeight = isNotak ? (28.0 / 18.0) : (isCompact ? 1.48 : 1.56);

    final primaryInk = AppColors.textPrimary;
    final secondaryInk = AppColors.textSecondary;
    final codeBg = isDark
        ? const Color(0xFF1E293B).withValues(alpha: 0.85)
        : const Color(0xFFE2E8F0);
    final codeTextColor = isDark ? AppColors.cyan : const Color(0xFF0369A1);
    final quoteBg = accent.withValues(alpha: isDark ? 0.10 : 0.07);

    return MarkdownStyleSheet(
      p: TextStyle(
        fontFamily: bodyFontFamily,
        fontSize: bodySize,
        height: bodyHeight,
        color: primaryInk,
        letterSpacing: isNotak ? 0.2 : 0.0,
      ),
      pPadding: EdgeInsets.only(bottom: isCompact ? 6 : 8),
      h1: TextStyle(
        fontFamily: bodyFontFamily,
        fontSize: isNotak ? 26 : (isCompact ? 19 : 21),
        fontWeight: FontWeight.w800,
        color: accent,
        height: 1.3,
      ),
      h1Padding: const EdgeInsets.only(top: 10, bottom: 6),
      h2: TextStyle(
        fontFamily: bodyFontFamily,
        fontSize: isNotak ? 22.5 : (isCompact ? 16.5 : 18),
        fontWeight: FontWeight.w700,
        color: isDark ? AppColors.mint : const Color(0xFF0F766E),
        height: 1.32,
      ),
      h2Padding: const EdgeInsets.only(top: 9, bottom: 5),
      h3: TextStyle(
        fontFamily: bodyFontFamily,
        fontSize: isNotak ? 20 : (isCompact ? 15 : 16),
        fontWeight: FontWeight.w700,
        color: isDark ? AppColors.cyan : const Color(0xFF0369A1),
        height: 1.35,
      ),
      h3Padding: const EdgeInsets.only(top: 7, bottom: 4),
      h4: TextStyle(
        fontFamily: bodyFontFamily,
        fontSize: isNotak ? 18.5 : (isCompact ? 14 : 15),
        fontWeight: FontWeight.w700,
        color: primaryInk,
        height: 1.38,
      ),
      h5: TextStyle(
        fontFamily: bodyFontFamily,
        fontSize: bodySize,
        fontWeight: FontWeight.w700,
        color: secondaryInk,
      ),
      h6: TextStyle(
        fontFamily: bodyFontFamily,
        fontSize: bodySize - 1,
        fontWeight: FontWeight.w600,
        color: AppColors.textMuted,
      ),
      strong: TextStyle(
        fontFamily: bodyFontFamily,
        fontWeight: FontWeight.w700,
        color: primaryInk,
      ),
      em: TextStyle(
        fontFamily: bodyFontFamily,
        fontStyle: FontStyle.italic,
        color: primaryInk,
      ),
      del: TextStyle(
        fontFamily: bodyFontFamily,
        decoration: TextDecoration.lineThrough,
        color: AppColors.textMuted,
      ),
      listBullet: TextStyle(
        fontFamily: bodyFontFamily,
        fontSize: bodySize,
        fontWeight: FontWeight.w700,
        color: accent,
      ),
      listIndent: isCompact ? 18 : 22,
      listBulletPadding: const EdgeInsets.only(right: 6),
      code: TextStyle(
        fontFamily: 'monospace',
        fontSize: isNotak ? 13.5 : (isCompact ? 12 : 12.8),
        color: codeTextColor,
        backgroundColor: codeBg,
      ),
      codeblockPadding: const EdgeInsets.all(12),
      codeblockDecoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      blockquote: TextStyle(
        fontFamily: bodyFontFamily,
        fontSize: bodySize,
        height: bodyHeight,
        color: secondaryInk,
        fontStyle: FontStyle.italic,
      ),
      blockquotePadding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      blockquoteDecoration: BoxDecoration(
        color: quoteBg,
        borderRadius: const BorderRadius.only(
          topRight: Radius.circular(10),
          bottomRight: Radius.circular(10),
        ),
        border: Border(
          left: BorderSide(color: accent, width: 3.5),
        ),
      ),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: AppColors.border.withValues(alpha: 0.9),
            width: 1.0,
          ),
        ),
      ),
      a: TextStyle(
        fontFamily: bodyFontFamily,
        color: AppColors.cyan,
        decoration: TextDecoration.underline,
        decorationColor: AppColors.cyan.withValues(alpha: 0.6),
      ),
      blockSpacing: isCompact ? 8 : 10,
    );
  }
}

/// Bulletproof, horizontally-scrollable, AI-grade Markdown Table widget.
/// Handles irregular rows safely, multi-line `<br>` cells, column alignment,
/// inline bold/italic/code spans, zebra striping, and 1-tap Copy Table.
class ZwananeMarkdownTable extends StatefulWidget {
  final ZwananeMdTableBlock table;
  final Color accentColor;
  final bool compact;

  const ZwananeMarkdownTable({
    super.key,
    required this.table,
    required this.accentColor,
    this.compact = false,
  });

  @override
  State<ZwananeMarkdownTable> createState() => _ZwananeMarkdownTableState();
}

class _ZwananeMarkdownTableState extends State<ZwananeMarkdownTable> {
  bool _copied = false;

  Future<void> _copyTable() async {
    await Clipboard.setData(ClipboardData(text: widget.table.toTsv()));
    if (!mounted) return;
    setState(() => _copied = true);
    Future.delayed(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  List<double> _computeColumnWidths(double availableWidth, bool isNarrow) {
    final colCount = widget.table.headers.length;
    if (colCount == 0) return const [];

    final minCol = isNarrow ? 92.0 : 104.0;
    final maxCol = isNarrow ? 210.0 : 280.0;
    final charPx = widget.compact ? 7.4 : 8.0;

    final preferred = <double>[];
    for (int c = 0; c < colCount; c++) {
      int longestLine = _longestVisualLine(widget.table.headers[c]);
      for (final row in widget.table.rows) {
        if (c < row.length) {
          longestLine = math.max(longestLine, _longestVisualLine(row[c]));
        }
      }
      final est = (longestLine * charPx + 28.0).clamp(minCol, maxCol);
      preferred.add(est);
    }

    final total = preferred.fold<double>(0, (a, b) => a + b);
    if (total < availableWidth && availableWidth.isFinite && availableWidth > 0) {
      // Scale proportionally so small tables fill card width cleanly without awkward gaps
      final scale = availableWidth / total;
      return preferred.map((w) => w * scale).toList();
    }
    return preferred;
  }

  int _longestVisualLine(String cell) {
    final clean = ZwananeMarkdownHelper.stripInlineMarkdown(cell);
    int best = 0;
    for (final part in clean.split('\n')) {
      if (part.length > best) best = part.length;
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark
        ? const Color(0xFF0E1525).withValues(alpha: 0.94)
        : Colors.white.withValues(alpha: 0.96);
    final headerBg = widget.accentColor.withValues(alpha: isDark ? 0.18 : 0.12);
    final zebraBg = isDark
        ? Colors.white.withValues(alpha: 0.03)
        : const Color(0xFFF8FAFC);
    final dividerCol = isDark
        ? const Color(0xFF28354D)
        : const Color(0xFFE2E8F0);

    final colCount = widget.table.headers.length;
    if (colCount == 0) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final availW = constraints.maxWidth.isFinite
            ? math.max(200.0, constraints.maxWidth - 2.0)
            : 560.0;
        final isNarrow = availW < 460;
        final colWidths = _computeColumnWidths(availW, isNarrow);
        final totalWidth = colWidths.fold<double>(0, (a, b) => a + b);
        final needsHorizontalScroll = totalWidth > availW + 2.0;

        final columnWidthMap = <int, TableColumnWidth>{
          for (int i = 0; i < colWidths.length; i++)
            i: FixedColumnWidth(colWidths[i]),
        };

        final cellPad = widget.compact
            ? const EdgeInsets.symmetric(horizontal: 10, vertical: 8)
            : const EdgeInsets.symmetric(horizontal: 12, vertical: 9);

        final headerTextStyle = TextStyle(
          fontSize: widget.compact ? 12.2 : 12.8,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary,
          height: 1.35,
        );
        final cellTextStyle = TextStyle(
          fontSize: widget.compact ? 12.2 : 13.0,
          color: AppColors.textPrimary,
          height: 1.42,
        );

        final tableWidget = Table(
          columnWidths: columnWidthMap,
          defaultVerticalAlignment: TableCellVerticalAlignment.top,
          border: TableBorder(
            horizontalInside: BorderSide(color: dividerCol, width: 0.8),
            verticalInside: BorderSide(
              color: dividerCol.withValues(alpha: 0.55),
              width: 0.7,
            ),
          ),
          children: [
            // Styled Header Row
            TableRow(
              decoration: BoxDecoration(color: headerBg),
              children: [
                for (int c = 0; c < colCount; c++)
                  Padding(
                    padding: cellPad,
                    child: _InlineMarkdownCellText(
                      text: widget.table.headers[c],
                      style: headerTextStyle,
                      textAlign: widget.table.alignments[c],
                      isDark: isDark,
                    ),
                  ),
              ],
            ),
            // Data Rows with subtle zebra striping
            for (int r = 0; r < widget.table.rows.length; r++)
              TableRow(
                decoration: BoxDecoration(
                  color: r.isOdd ? zebraBg : Colors.transparent,
                ),
                children: [
                  for (int c = 0; c < colCount; c++)
                    Padding(
                      padding: cellPad,
                      child: _InlineMarkdownCellText(
                        text: c < widget.table.rows[r].length
                            ? widget.table.rows[r][c]
                            : '',
                        style: cellTextStyle,
                        textAlign: widget.table.alignments[c],
                        isDark: isDark,
                      ),
                    ),
                ],
              ),
          ],
        );

        return Container(
          key: const Key('zwanane_markdown_table'),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: widget.accentColor.withValues(alpha: isDark ? 0.28 : 0.24),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.20 : 0.05),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Compact Table Utility Strip
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: widget.accentColor.withValues(alpha: isDark ? 0.10 : 0.07),
                    border: Border(bottom: BorderSide(color: dividerCol, width: 0.7)),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.table_chart_outlined,
                        size: 13,
                        color: widget.accentColor,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          '${widget.table.rows.length} rows · $colCount cols${needsHorizontalScroll ? ' · scroll →' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        onTap: _copyTable,
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _copied ? Icons.check_rounded : Icons.copy_rounded,
                                size: 12,
                                color: _copied ? AppColors.mint : AppColors.textMuted,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _copied ? 'Copied' : 'Copy',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: _copied ? AppColors.mint : AppColors.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                // Horizontally Scrollable Table Grid
                if (needsHorizontalScroll)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(width: totalWidth, child: tableWidget),
                  )
                else
                  tableWidget,
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Renders a table cell or checklist line cleanly with inline `**bold**`, `*italic*`,
/// `` `code` ``, `~~strike~~`, and multi-line `<br>` support at 60fps.
class _InlineMarkdownCellText extends StatelessWidget {
  final String text;
  final TextStyle style;
  final TextAlign textAlign;
  final bool isDark;
  final bool selectable;

  const _InlineMarkdownCellText({
    required this.text,
    required this.style,
    this.textAlign = TextAlign.left,
    required this.isDark,
    this.selectable = true,
  });

  static final RegExp _tokenRegex = RegExp(
    r'(\*\*[^\s*](?:[^*\n]*[^\s*])?\*\*|__[^\s_](?:[^_\n]*[^\s_])?__|~~[^\s~](?:[^~\n]*[^\s~])?~~|`[^`\n]+`|(?<!\*)\*[^\s*](?:[^*\n]*[^\s*])?\*(?!\*)|\[([^\]]+)\]\((https?://[^)\s]+)\))',
  );

  @override
  Widget build(BuildContext context) {
    final codeBg = isDark
        ? const Color(0xFF1E293B)
        : const Color(0xFFE2E8F0);
    final codeColor = isDark ? AppColors.cyan : const Color(0xFF0369A1);

    final spans = <InlineSpan>[];
    int lastEnd = 0;

    for (final m in _tokenRegex.allMatches(text)) {
      if (m.start > lastEnd) {
        spans.add(TextSpan(text: text.substring(lastEnd, m.start)));
      }
      final tok = m.group(0)!;
      if ((tok.startsWith('**') && tok.endsWith('**')) ||
          (tok.startsWith('__') && tok.endsWith('__'))) {
        spans.add(
          TextSpan(
            text: tok.substring(2, tok.length - 2),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        );
      } else if (tok.startsWith('~~') && tok.endsWith('~~')) {
        spans.add(
          TextSpan(
            text: tok.substring(2, tok.length - 2),
            style: TextStyle(
              decoration: TextDecoration.lineThrough,
              color: AppColors.textMuted,
            ),
          ),
        );
      } else if (tok.startsWith('`') && tok.endsWith('`')) {
        spans.add(
          TextSpan(
            text: tok.substring(1, tok.length - 1),
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: (style.fontSize ?? 13) - 1.0,
              color: codeColor,
              backgroundColor: codeBg,
            ),
          ),
        );
      } else if (tok.startsWith('*') && tok.endsWith('*')) {
        spans.add(
          TextSpan(
            text: tok.substring(1, tok.length - 1),
            style: const TextStyle(fontStyle: FontStyle.italic),
          ),
        );
      } else if (m.group(2) != null) {
        spans.add(
          TextSpan(
            text: m.group(2)!,
            style: const TextStyle(
              color: AppColors.cyan,
              decoration: TextDecoration.underline,
            ),
          ),
        );
      } else {
        spans.add(TextSpan(text: tok));
      }
      lastEnd = m.end;
    }

    if (lastEnd < text.length) {
      spans.add(TextSpan(text: text.substring(lastEnd)));
    }

    final span = TextSpan(
      style: style,
      children: spans.isEmpty ? [TextSpan(text: text)] : spans,
    );
    if (!selectable) {
      return Text.rich(span, textAlign: textAlign);
    }
    return SelectableText.rich(span, textAlign: textAlign);
  }
}

/// Styled fenced code block card with language chip, horizontal scroll, and 1-tap Copy.
class ZwananeCodeBlock extends StatefulWidget {
  final ZwananeMdCodeBlock codeBlock;
  final Color accentColor;
  final bool compact;

  const ZwananeCodeBlock({
    super.key,
    required this.codeBlock,
    required this.accentColor,
    this.compact = false,
  });

  @override
  State<ZwananeCodeBlock> createState() => _ZwananeCodeBlockState();
}

class _ZwananeCodeBlockState extends State<ZwananeCodeBlock> {
  bool _copied = false;

  Future<void> _copyCode() async {
    await Clipboard.setData(ClipboardData(text: widget.codeBlock.code));
    if (!mounted) return;
    setState(() => _copied = true);
    Future.delayed(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0B1120) : const Color(0xFFF1F5F9);
    final barBg = isDark ? const Color(0xFF151F33) : const Color(0xFFE2E8F0);
    final borderCol = isDark ? const Color(0xFF28354D) : const Color(0xFFCBD5E1);
    final langLabel = widget.codeBlock.language.isEmpty
        ? 'CODE'
        : widget.codeBlock.language.toUpperCase();

    return Container(
      key: const Key('zwanane_markdown_code_block'),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: borderCol),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
              decoration: BoxDecoration(
                color: barBg,
                border: Border(bottom: BorderSide(color: borderCol, width: 0.7)),
              ),
              child: Row(
                children: [
                  Icon(Icons.code_rounded, size: 13, color: widget.accentColor),
                  const SizedBox(width: 6),
                  Text(
                    langLabel,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const Spacer(),
                  InkWell(
                    onTap: _copyCode,
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _copied ? Icons.check_rounded : Icons.copy_rounded,
                            size: 12,
                            color: _copied ? AppColors.mint : AppColors.textMuted,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _copied ? 'Copied' : 'Copy',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: _copied ? AppColors.mint : AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.all(widget.compact ? 10 : 12),
              child: SelectableText(
                widget.codeBlock.code,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: widget.compact ? 12.0 : 12.6,
                  height: 1.48,
                  color: isDark ? const Color(0xFFE2E8F0) : const Color(0xFF0F172A),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Interactive Markdown checklist block (`- [ ]` / `- [x]`) with exact source line toggling.
class _ZwananeChecklistBlockView extends StatelessWidget {
  final ZwananeMdChecklistBlock block;
  final ZwananeMarkdownVariant variant;
  final Color accentColor;
  final ValueChanged<int>? onToggleCheckbox;

  const _ZwananeChecklistBlockView({
    required this.block,
    required this.variant,
    required this.accentColor,
    required this.onToggleCheckbox,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isNotak = variant == ZwananeMarkdownVariant.notakPaper;
    final isCompact = variant == ZwananeMarkdownVariant.chatCompact;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: block.items.map((item) {
        final itemStyle = TextStyle(
          fontFamily: isNotak ? 'PatrickHand' : null,
          fontSize: isNotak ? 18.0 : (isCompact ? 13.5 : 14.5),
          height: isNotak ? (28.0 / 18.0) : 1.48,
          color: item.checked ? AppColors.textMuted : AppColors.textPrimary,
          decoration: item.checked ? TextDecoration.lineThrough : null,
        );

        return Padding(
          padding: EdgeInsets.only(
            left: item.indentLevel * 18.0,
            bottom: 4,
          ),
          child: InkWell(
            key: Key('md_checklist_item_${item.lineIndex}'),
            onTap: onToggleCheckbox != null
                ? () => onToggleCheckbox!(item.lineIndex)
                : null,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.only(top: isNotak ? 5 : 2, right: 9),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: item.checked
                            ? AppColors.mint
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(
                          color: item.checked
                              ? AppColors.mint
                              : accentColor.withValues(alpha: 0.7),
                          width: 1.6,
                        ),
                      ),
                      child: item.checked
                          ? const Icon(
                              Icons.check_rounded,
                              size: 13,
                              color: Colors.white,
                            )
                          : null,
                    ),
                  ),
                  Expanded(
                    child: _InlineMarkdownCellText(
                      text: item.text,
                      style: itemStyle,
                      isDark: isDark,
                      selectable: onToggleCheckbox == null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

/// Compact metadata pills (e.g. `Table`, `Code`, `2/4`) for Notak & Okum dashboard cards.
class ZwananeMarkdownBadges extends StatelessWidget {
  final ZwananeMarkdownSummary summary;
  final Color accentColor;

  const ZwananeMarkdownBadges({
    super.key,
    required this.summary,
    this.accentColor = AppColors.cyan,
  });

  @override
  Widget build(BuildContext context) {
    if (!summary.hasTables && !summary.hasCodeBlocks && !summary.hasChecklists) {
      return const SizedBox.shrink();
    }
    return Wrap(
      spacing: 5,
      runSpacing: 4,
      children: [
        if (summary.hasTables)
          _pill(
            Icons.table_chart_outlined,
            summary.tableCount == 1 ? 'Table' : '${summary.tableCount} Tables',
            AppColors.cyan,
          ),
        if (summary.hasCodeBlocks)
          _pill(
            Icons.code_rounded,
            summary.codeBlockCount == 1 ? 'Code' : '${summary.codeBlockCount} Code',
            AppColors.okumPurpleLight,
          ),
        if (summary.hasChecklists)
          _pill(
            Icons.checklist_rounded,
            '${summary.checklistDone}/${summary.checklistTotal}',
            summary.checklistDone == summary.checklistTotal
                ? AppColors.mint
                : accentColor,
          ),
      ],
    );
  }

  Widget _pill(IconData icon, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 10.5, color: color),
          const SizedBox(width: 3),
          Text(
            label,
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
