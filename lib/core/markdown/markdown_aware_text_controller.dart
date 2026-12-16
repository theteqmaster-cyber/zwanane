import 'package:flutter/material.dart';

import '../theme/theme.dart';
import 'zwanane_markdown_helper.dart';

/// A drop-in [TextEditingController] that keeps exact 1:1 character offsets while
/// gently muting Markdown syntax noise (`###`, `**`, `` ` ``, table pipes) and
/// highlighting headings, bold, italic, code, quotes, and checklists even while editing.
///
/// When [preserveLineHeight] is true (used on Notak ruled diary paper), font sizes and
/// line heights are NEVER altered so text stays pixel-locked to the 28px notebook lines.
class MarkdownAwareTextController extends TextEditingController {
  final Color accentColor;
  final bool preserveLineHeight;

  MarkdownAwareTextController({
    super.text,
    this.accentColor = AppColors.primaryLight,
    this.preserveLineHeight = true,
  });

  static const int _maxStyledLength = 40000;

  static final RegExp _headingLineRegex = RegExp(r'^(\s{0,3})(#{1,6})(\s+)(.*)$');
  static final RegExp _gluedHeadingRegex = RegExp(r'^(\s{0,3})(#{2,6})([^\s#].*)$');
  static final RegExp _fenceLineRegex = RegExp(r'^\s{0,3}(`{3,}|~{3,})');
  static final RegExp _checklistLineRegex =
      RegExp(r'^(\s*)([-*+]\s+\[)([ xX])(\]\s+)(.*)$');
  static final RegExp _blockquoteLineRegex = RegExp(r'^(\s{0,3})(>\s?)(.*)$');
  static final RegExp _hrLineRegex = RegExp(r'^\s{0,3}(-{3,}|\*{3,}|_{3,})\s*$');
  static final RegExp _inlineTokenRegex = RegExp(
    r'(\*\*[^\s*](?:[^*\n]*[^\s*])?\*\*|~~[^\s~](?:[^~\n]*[^\s~])?~~|`[^`\n]+`|(?<!\*)\*[^\s*](?:[^*\n]*[^\s*])?\*(?!\*))',
  );

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final raw = text;
    final baseStyle = style ?? const TextStyle();

    // Never interfere with active IME composition on mobile keyboards or huge pastes
    final isComposingActive = withComposing &&
        value.isComposingRangeValid &&
        !value.composing.isCollapsed;
    if (raw.isEmpty ||
        isComposingActive ||
        raw.length > _maxStyledLength ||
        !ZwananeMarkdownHelper.hasRichMarkdown(raw)) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final syntaxMutedStyle = baseStyle.copyWith(
      color: (baseStyle.color ?? AppColors.textPrimary).withValues(alpha: 0.30),
      fontWeight: FontWeight.w400,
    );
    final codeBg = isDark
        ? const Color(0xFF1E293B).withValues(alpha: 0.72)
        : const Color(0xFFE2E8F0).withValues(alpha: 0.75);
    final codeColor = isDark ? AppColors.cyan : const Color(0xFF0369A1);
    final quoteColor = isDark ? AppColors.textSecondary : const Color(0xFF475569);
    final tablePipeColor = accentColor.withValues(alpha: 0.45);
    final doneColor = (baseStyle.color ?? AppColors.textPrimary).withValues(alpha: 0.48);

    final spans = <InlineSpan>[];
    final lines = raw.split('\n');
    bool inCodeFence = false;
    String fenceChar = '`';
    int fenceLen = 3;

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];

      // Handle code fences first
      final fenceMatch = _fenceLineRegex.firstMatch(line);
      if (fenceMatch != null) {
        final marker = fenceMatch.group(1)!;
        if (!inCodeFence) {
          inCodeFence = true;
          fenceChar = marker[0];
          fenceLen = marker.length;
          spans.add(TextSpan(text: line, style: syntaxMutedStyle));
        } else if (line.trim().length >= fenceLen &&
            line.trim().split('').every((c) => c == fenceChar)) {
          inCodeFence = false;
          spans.add(TextSpan(text: line, style: syntaxMutedStyle));
        } else {
          spans.add(
            TextSpan(
              text: line,
              style: baseStyle.copyWith(
                color: codeColor,
                backgroundColor: codeBg,
              ),
            ),
          );
        }
      } else if (inCodeFence) {
        spans.add(
          TextSpan(
            text: line,
            style: baseStyle.copyWith(
              color: codeColor,
              backgroundColor: codeBg,
            ),
          ),
        );
      } else if (_hrLineRegex.hasMatch(line)) {
        spans.add(TextSpan(text: line, style: syntaxMutedStyle));
      } else if (_headingLineRegex.hasMatch(line)) {
        final m = _headingLineRegex.firstMatch(line)!;
        final level = m.group(2)!.length;
        final headingColor = level == 1
            ? accentColor
            : (level == 2 ? AppColors.secondary : baseStyle.color);
        final headingStyle = baseStyle.copyWith(
          color: headingColor,
          fontWeight: FontWeight.w700,
          fontSize: preserveLineHeight
              ? baseStyle.fontSize
              : (baseStyle.fontSize ?? 15) + (level == 1 ? 4 : (level == 2 ? 2 : 1)),
        );
        spans.add(TextSpan(text: '${m.group(1)}${m.group(2)}${m.group(3)}', style: syntaxMutedStyle));
        _appendInlineSpans(
          spans,
          m.group(4)!,
          headingStyle,
          syntaxMutedStyle,
          codeColor,
          codeBg,
        );
      } else if (_gluedHeadingRegex.hasMatch(line)) {
        final m = _gluedHeadingRegex.firstMatch(line)!;
        final headingStyle = baseStyle.copyWith(
          color: accentColor,
          fontWeight: FontWeight.w700,
        );
        spans.add(TextSpan(text: '${m.group(1)}${m.group(2)}', style: syntaxMutedStyle));
        _appendInlineSpans(
          spans,
          m.group(3)!,
          headingStyle,
          syntaxMutedStyle,
          codeColor,
          codeBg,
        );
      } else if (_checklistLineRegex.hasMatch(line)) {
        final m = _checklistLineRegex.firstMatch(line)!;
        final checked = m.group(3)!.toLowerCase() == 'x';
        spans.add(TextSpan(text: m.group(1), style: baseStyle));
        spans.add(
          TextSpan(
            text: '${m.group(2)}${m.group(3)}${m.group(4)}',
            style: baseStyle.copyWith(
              color: checked ? AppColors.mint : accentColor,
              fontWeight: FontWeight.w700,
            ),
          ),
        );
        final itemStyle = checked
            ? baseStyle.copyWith(
                color: doneColor,
                decoration: TextDecoration.lineThrough,
              )
            : baseStyle;
        _appendInlineSpans(
          spans,
          m.group(5)!,
          itemStyle,
          syntaxMutedStyle,
          codeColor,
          codeBg,
        );
      } else if (_blockquoteLineRegex.hasMatch(line)) {
        final m = _blockquoteLineRegex.firstMatch(line)!;
        spans.add(TextSpan(text: '${m.group(1)}${m.group(2)}', style: syntaxMutedStyle));
        _appendInlineSpans(
          spans,
          m.group(3)!,
          baseStyle.copyWith(color: quoteColor, fontStyle: FontStyle.italic),
          syntaxMutedStyle,
          codeColor,
          codeBg,
        );
      } else if (ZwananeMarkdownHelper.isTableSeparatorLine(line)) {
        spans.add(TextSpan(text: line, style: syntaxMutedStyle));
      } else if (line.contains('|') &&
          ((i + 1 < lines.length &&
                  ZwananeMarkdownHelper.isTableHeaderPair(line, lines[i + 1])) ||
              (i > 0 && ZwananeMarkdownHelper.isTableSeparatorLine(lines[i - 1])) ||
              line.trim().startsWith('|'))) {
        // Softly tint table pipes so table rows look structured while editing
        final isHeader = i + 1 < lines.length &&
            ZwananeMarkdownHelper.isTableHeaderPair(line, lines[i + 1]);
        final cellBase = isHeader
            ? baseStyle.copyWith(fontWeight: FontWeight.w700, color: accentColor)
            : baseStyle;
        _appendTableRowSpans(
          spans,
          line,
          cellBase,
          tablePipeColor,
          syntaxMutedStyle,
          codeColor,
          codeBg,
        );
      } else {
        _appendInlineSpans(
          spans,
          line,
          baseStyle,
          syntaxMutedStyle,
          codeColor,
          codeBg,
        );
      }

      if (i < lines.length - 1) {
        spans.add(TextSpan(text: '\n', style: baseStyle));
      }
    }

    return TextSpan(style: baseStyle, children: spans);
  }

  void _appendTableRowSpans(
    List<InlineSpan> out,
    String line,
    TextStyle cellStyle,
    Color pipeColor,
    TextStyle syntaxMutedStyle,
    Color codeColor,
    Color codeBg,
  ) {
    int start = 0;
    for (int i = 0; i < line.length; i++) {
      if (line[i] == '|') {
        if (i > start) {
          _appendInlineSpans(
            out,
            line.substring(start, i),
            cellStyle,
            syntaxMutedStyle,
            codeColor,
            codeBg,
          );
        }
        out.add(TextSpan(text: '|', style: cellStyle.copyWith(color: pipeColor)));
        start = i + 1;
      }
    }
    if (start < line.length) {
      _appendInlineSpans(
        out,
        line.substring(start),
        cellStyle,
        syntaxMutedStyle,
        codeColor,
        codeBg,
      );
    }
  }

  void _appendInlineSpans(
    List<InlineSpan> out,
    String text,
    TextStyle baseStyle,
    TextStyle syntaxMutedStyle,
    Color codeColor,
    Color codeBg,
  ) {
    if (text.isEmpty) return;
    int lastEnd = 0;
    for (final m in _inlineTokenRegex.allMatches(text)) {
      if (m.start > lastEnd) {
        out.add(TextSpan(text: text.substring(lastEnd, m.start), style: baseStyle));
      }
      final tok = m.group(0)!;
      if (tok.startsWith('**') && tok.endsWith('**') && tok.length > 4) {
        out.add(TextSpan(text: '**', style: syntaxMutedStyle));
        out.add(
          TextSpan(
            text: tok.substring(2, tok.length - 2),
            style: baseStyle.copyWith(fontWeight: FontWeight.w700),
          ),
        );
        out.add(TextSpan(text: '**', style: syntaxMutedStyle));
      } else if (tok.startsWith('~~') && tok.endsWith('~~') && tok.length > 4) {
        out.add(TextSpan(text: '~~', style: syntaxMutedStyle));
        out.add(
          TextSpan(
            text: tok.substring(2, tok.length - 2),
            style: baseStyle.copyWith(
              decoration: TextDecoration.lineThrough,
              color: (baseStyle.color ?? AppColors.textPrimary).withValues(alpha: 0.6),
            ),
          ),
        );
        out.add(TextSpan(text: '~~', style: syntaxMutedStyle));
      } else if (tok.startsWith('`') && tok.endsWith('`') && tok.length > 2) {
        out.add(TextSpan(text: '`', style: syntaxMutedStyle));
        out.add(
          TextSpan(
            text: tok.substring(1, tok.length - 1),
            style: baseStyle.copyWith(
              color: codeColor,
              backgroundColor: codeBg,
            ),
          ),
        );
        out.add(TextSpan(text: '`', style: syntaxMutedStyle));
      } else if (tok.startsWith('*') && tok.endsWith('*') && tok.length > 2) {
        out.add(TextSpan(text: '*', style: syntaxMutedStyle));
        out.add(
          TextSpan(
            text: tok.substring(1, tok.length - 1),
            style: baseStyle.copyWith(fontStyle: FontStyle.italic),
          ),
        );
        out.add(TextSpan(text: '*', style: syntaxMutedStyle));
      } else {
        out.add(TextSpan(text: tok, style: baseStyle));
      }
      lastEnd = m.end;
    }
    if (lastEnd < text.length) {
      out.add(TextSpan(text: text.substring(lastEnd), style: baseStyle));
    }
  }
}

