import 'package:flutter/material.dart';

/// Summary of Markdown / AI-formatted structures detected inside a note or task.
class ZwananeMarkdownSummary {
  final bool isRichMarkdown;
  final int headingCount;
  final int tableCount;
  final int codeBlockCount;
  final int checklistTotal;
  final int checklistDone;

  const ZwananeMarkdownSummary({
    required this.isRichMarkdown,
    required this.headingCount,
    required this.tableCount,
    required this.codeBlockCount,
    required this.checklistTotal,
    required this.checklistDone,
  });

  static const ZwananeMarkdownSummary empty = ZwananeMarkdownSummary(
    isRichMarkdown: false,
    headingCount: 0,
    tableCount: 0,
    codeBlockCount: 0,
    checklistTotal: 0,
    checklistDone: 0,
  );

  bool get hasTables => tableCount > 0;
  bool get hasCodeBlocks => codeBlockCount > 0;
  bool get hasChecklists => checklistTotal > 0;
}

/// Typed top-level block produced by [ZwananeMarkdownHelper.parseBlocks].
/// Preserves exact 0-based [startLine] / [endLine] indices against the original text.
sealed class ZwananeMdBlock {
  final int startLine;
  final int endLine;

  const ZwananeMdBlock({required this.startLine, required this.endLine});
}

class ZwananeMdTextBlock extends ZwananeMdBlock {
  final String markdown;

  const ZwananeMdTextBlock({
    required this.markdown,
    required super.startLine,
    required super.endLine,
  });
}

class ZwananeMdTableBlock extends ZwananeMdBlock {
  final List<String> headers;
  final List<TextAlign> alignments;
  final List<List<String>> rows;

  const ZwananeMdTableBlock({
    required this.headers,
    required this.alignments,
    required this.rows,
    required super.startLine,
    required super.endLine,
  });

  /// Formats the table cleanly as tab-separated values for spreadsheet / doc paste.
  String toTsv() {
    final buf = StringBuffer();
    buf.writeln(headers.map((h) => h.replaceAll('\n', ' ')).join('\t'));
    for (final row in rows) {
      buf.writeln(row.map((c) => c.replaceAll('\n', ' ')).join('\t'));
    }
    return buf.toString().trimRight();
  }

  /// Formats the table back into clean GFM Markdown.
  String toMarkdown() {
    String esc(String v) => v.replaceAll('\n', '<br>').replaceAll('|', r'\|');
    final buf = StringBuffer();
    buf.writeln('| ${headers.map(esc).join(' | ')} |');
    final seps = alignments.map((a) {
      switch (a) {
        case TextAlign.center:
          return ':---:';
        case TextAlign.right:
          return '---:';
        default:
          return '---';
      }
    });
    buf.writeln('| ${seps.join(' | ')} |');
    for (final row in rows) {
      buf.writeln('| ${row.map(esc).join(' | ')} |');
    }
    return buf.toString().trimRight();
  }
}

class ZwananeMdCodeBlock extends ZwananeMdBlock {
  final String language;
  final String code;

  const ZwananeMdCodeBlock({
    required this.language,
    required this.code,
    required super.startLine,
    required super.endLine,
  });
}

class ZwananeMdChecklistItem {
  final int lineIndex;
  final bool checked;
  final String text;
  final int indentLevel;

  const ZwananeMdChecklistItem({
    required this.lineIndex,
    required this.checked,
    required this.text,
    this.indentLevel = 0,
  });
}

class ZwananeMdChecklistBlock extends ZwananeMdBlock {
  final List<ZwananeMdChecklistItem> items;

  const ZwananeMdChecklistBlock({
    required this.items,
    required super.startLine,
    required super.endLine,
  });
}

/// Pure, fast, offline Markdown detection, AI-paste normalization, block parsing,
/// card snippet generation, and checklist mutation utilities for Zwanane.
class ZwananeMarkdownHelper {
  ZwananeMarkdownHelper._();

  static final RegExp _atxHeadingRegex = RegExp(r'^\s{0,3}(#{1,6})\s+\S');
  static final RegExp _gluedMultiHashHeadingRegex =
      RegExp(r'^(\s{0,3})(#{2,6})([^\s#].*)$');
  static final RegExp _fenceStartRegex = RegExp(r'^\s{0,3}(`{3,}|~{3,})(.*)$');
  static final RegExp _checklistRegex =
      RegExp(r'^(\s*)([-*+])\s+\[([ xX])\]\s+(.+)$');
  static final RegExp _blockquoteRegex = RegExp(r'^\s{0,3}>\s+\S');
  static final RegExp _hrRegex = RegExp(r'^\s{0,3}(-{3,}|\*{3,}|_{3,})\s*$');
  static final RegExp _boldPairRegex =
      RegExp(r'\*\*[^\s*](?:[^*\n]*[^\s*])?\*\*');
  static final RegExp _strikePairRegex =
      RegExp(r'~~[^\s~](?:[^~\n]*[^\s~])?~~');
  static final RegExp _inlineCodeRegex = RegExp(r'`[^`\n]+`');
  static final RegExp _mdLinkRegex = RegExp(r'\[([^\]]+)\]\((https?://[^)\s]+)\)');
  static final RegExp _brTagRegex = RegExp(r'<br\s*/?>', caseSensitive: false);
  static final RegExp _fancyBulletRegex = RegExp(r'^(\s*)[•▪◦]\s+');
  static final RegExp _zeroWidthRegex = RegExp(r'[\u200B-\u200D\uFEFF]');

  /// Cleans invisible web/AI copy-paste characters while preserving exact line count.
  static String cleanLinePreserving(String raw) {
    return raw
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll(_zeroWidthRegex, '')
        .replaceAll('\u00A0', ' ');
  }

  /// Normalizes a single non-code prose line for cleaner Markdown parsing
  /// (never alters single `#tags` like `#scs2211` or `#urgent`).
  static String _normalizeProseLine(String line) {
    var out = line;
    final glued = _gluedMultiHashHeadingRegex.firstMatch(out);
    if (glued != null) {
      out = '${glued.group(1)}${glued.group(2)} ${glued.group(3)}';
    }
    final fancy = _fancyBulletRegex.firstMatch(out);
    if (fancy != null) {
      out = '${fancy.group(1)}- ${out.substring(fancy.end)}';
    }
    return out;
  }

  /// Returns true when [line] is a valid GFM table separator row (e.g. `| :--- | :---: |`).
  /// Requires at least one pipe `|` so horizontal rules (`---`) are never mistaken for tables.
  static bool isTableSeparatorLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || !trimmed.contains('|')) return false;
    final cells = _splitTableRow(trimmed);
    if (cells.isEmpty) return false;
    final sepCell = RegExp(r'^:?-{2,}:?$');
    for (final c in cells) {
      if (!sepCell.hasMatch(c.trim())) return false;
    }
    return true;
  }

  /// Returns true when [headerLine] and [separatorLine] form a GFM pipe table header.
  static bool isTableHeaderPair(String headerLine, String separatorLine) {
    final hTrim = headerLine.trim();
    if (hTrim.isEmpty || !hTrim.contains('|')) return false;
    if (!isTableSeparatorLine(separatorLine)) return false;
    final hCells = _splitTableRow(hTrim);
    return hCells.length >= 2 || (hCells.length == 1 && hTrim.startsWith('|'));
  }

  /// Splits a GFM table row respecting escaped `\|` pipes and optional outer pipes.
  static List<String> _splitTableRow(String line) {
    var s = line.trim();
    if (s.startsWith('|')) {
      s = s.substring(1);
    }
    if (s.endsWith('|') && !_isEscapedAt(s, s.length - 1)) {
      s = s.substring(0, s.length - 1);
    }

    final cells = <String>[];
    final current = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final ch = s[i];
      if (ch == '\\' && i + 1 < s.length && s[i + 1] == '|') {
        current.write('|');
        i++;
      } else if (ch == '|') {
        cells.add(_cleanTableCell(current.toString()));
        current.clear();
      } else {
        current.write(ch);
      }
    }
    cells.add(_cleanTableCell(current.toString()));
    return cells;
  }

  static bool _isEscapedAt(String s, int index) {
    int slashes = 0;
    int i = index - 1;
    while (i >= 0 && s[i] == '\\') {
      slashes++;
      i--;
    }
    return slashes.isOdd;
  }

  static String _cleanTableCell(String raw) {
    return raw
        .trim()
        .replaceAll(_brTagRegex, '\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n');
  }

  static List<TextAlign> _parseAlignments(String separatorLine, int columnCount) {
    final sepCells = _splitTableRow(separatorLine);
    final aligns = <TextAlign>[];
    for (int i = 0; i < columnCount; i++) {
      final cell = i < sepCells.length ? sepCells[i].trim() : '';
      final left = cell.startsWith(':');
      final right = cell.endsWith(':');
      if (left && right) {
        aligns.add(TextAlign.center);
      } else if (right) {
        aligns.add(TextAlign.right);
      } else {
        aligns.add(TextAlign.left);
      }
    }
    return aligns;
  }

  /// Strict AI/Markdown auto-detection with ZERO false positives on plain handwritten notes.
  ///
  /// Plain prose, line-by-line handwritten lists, simple `-` bullets, and `#tags`
  /// return `false` so handwritten Notak notes remain 100% untouched.
  static bool hasRichMarkdown(String text) {
    return analyze(text).isRichMarkdown;
  }

  /// Analyzes [text] in a single fast pass and returns structured Markdown metrics.
  static ZwananeMarkdownSummary analyze(String text) {
    if (text.trim().isEmpty) return ZwananeMarkdownSummary.empty;

    final cleaned = cleanLinePreserving(text);
    final lines = cleaned.split('\n');

    int headingCount = 0;
    int tableCount = 0;
    int codeBlockCount = 0;
    int checklistTotal = 0;
    int checklistDone = 0;
    bool hasBoldOrStrike = false;
    bool hasInlineCode = false;
    bool hasBlockquote = false;
    bool hasHr = false;
    bool hasMdLink = false;

    int i = 0;
    while (i < lines.length) {
      final line = lines[i];

      // Fenced code block
      final fence = _fenceStartRegex.firstMatch(line);
      if (fence != null) {
        final markerChar = fence.group(1)![0];
        final markerLen = fence.group(1)!.length;
        codeBlockCount++;
        i++;
        while (i < lines.length) {
          final closeTrim = lines[i].trim();
          if (closeTrim.length >= markerLen &&
              closeTrim.split('').every((c) => c == markerChar)) {
            i++;
            break;
          }
          i++;
        }
        continue;
      }

      // GFM Pipe table
      if (i + 1 < lines.length && isTableHeaderPair(line, lines[i + 1])) {
        tableCount++;
        i += 2;
        while (i < lines.length &&
            lines[i].trim().isNotEmpty &&
            lines[i].contains('|')) {
          i++;
        }
        continue;
      }

      // ATX Headings (# Heading) or glued multi-hash (##Heading)
      if (_atxHeadingRegex.hasMatch(line) ||
          _gluedMultiHashHeadingRegex.hasMatch(line)) {
        headingCount++;
      }

      // Checklists (- [ ] / - [x])
      final chk = _checklistRegex.firstMatch(line);
      if (chk != null) {
        checklistTotal++;
        if (chk.group(3)!.toLowerCase() == 'x') {
          checklistDone++;
        }
      }

      if (_blockquoteRegex.hasMatch(line)) {
        hasBlockquote = true;
      }
      if (_hrRegex.hasMatch(line)) {
        hasHr = true;
      }
      if (!hasBoldOrStrike &&
          (_boldPairRegex.hasMatch(line) || _strikePairRegex.hasMatch(line))) {
        hasBoldOrStrike = true;
      }
      if (!hasInlineCode && _inlineCodeRegex.hasMatch(line)) {
        hasInlineCode = true;
      }
      if (!hasMdLink && _mdLinkRegex.hasMatch(line)) {
        hasMdLink = true;
      }

      i++;
    }

    // Strict trigger rule:
    // Any definitive Markdown construct (heading, table, code block, bold/strike,
    // checklist, inline code, blockquote, markdown link, or HR paired with structure)
    // flags as rich Markdown; plain handwritten prose, simple dashes, and #tags do NOT.
    final isRich = headingCount > 0 ||
        tableCount > 0 ||
        codeBlockCount > 0 ||
        checklistTotal > 0 ||
        hasBoldOrStrike ||
        hasInlineCode ||
        hasBlockquote ||
        hasMdLink ||
        (hasHr && lines.length >= 3);

    return ZwananeMarkdownSummary(
      isRichMarkdown: isRich,
      headingCount: headingCount,
      tableCount: tableCount,
      codeBlockCount: codeBlockCount,
      checklistTotal: checklistTotal,
      checklistDone: checklistDone,
    );
  }

  /// Splits [raw] into typed blocks (Text, Table, Code, Checklist) with exact 1:1
  /// line indices against [raw] so interactive checklists toggle safely without drift.
  static List<ZwananeMdBlock> parseBlocks(String raw) {
    final cleaned = cleanLinePreserving(raw);
    if (cleaned.trim().isEmpty) return const [];

    final lines = cleaned.split('\n');
    final blocks = <ZwananeMdBlock>[];
    final proseLines = <String>[];
    int? proseStart;

    void flushProse(int endLine) {
      if (proseLines.isEmpty) return;
      final joined = proseLines.join('\n');
      if (joined.trim().isNotEmpty) {
        blocks.add(
          ZwananeMdTextBlock(
            markdown: joined,
            startLine: proseStart ?? endLine,
            endLine: endLine,
          ),
        );
      }
      proseLines.clear();
      proseStart = null;
    }

    int i = 0;
    while (i < lines.length) {
      final line = lines[i];

      // 1. Fenced code block (``` or ~~~)
      final fence = _fenceStartRegex.firstMatch(line);
      if (fence != null) {
        flushProse(i - 1);
        final start = i;
        final markerChar = fence.group(1)![0];
        final markerLen = fence.group(1)!.length;
        final lang = fence.group(2)!.trim().split(RegExp(r'\s+')).first;
        final codeBuf = <String>[];
        i++;
        while (i < lines.length) {
          final closeTrim = lines[i].trim();
          if (closeTrim.length >= markerLen &&
              closeTrim.split('').every((c) => c == markerChar)) {
            i++;
            break;
          }
          codeBuf.add(lines[i]);
          i++;
        }
        blocks.add(
          ZwananeMdCodeBlock(
            language: lang,
            code: codeBuf.join('\n'),
            startLine: start,
            endLine: i - 1,
          ),
        );
        continue;
      }

      // 2. GFM Pipe Table (works even when pasted with NO blank line before it!)
      if (i + 1 < lines.length && isTableHeaderPair(line, lines[i + 1])) {
        flushProse(i - 1);
        final start = i;
        final headers = _splitTableRow(line);
        final colCount = headers.length;
        final alignments = _parseAlignments(lines[i + 1], colCount);
        final rows = <List<String>>[];
        i += 2;
        while (i < lines.length) {
          final rowLine = lines[i];
          final rowTrim = rowLine.trim();
          if (rowTrim.isEmpty || !rowTrim.contains('|')) break;
          // Stop if a new heading/fence/HR starts
          if (_fenceStartRegex.hasMatch(rowLine) ||
              _atxHeadingRegex.hasMatch(rowLine)) {
            break;
          }
          final rawCells = _splitTableRow(rowLine);
          // Normalize irregular row lengths safely so Flutter Table NEVER crashes
          final normalizedRow = <String>[];
          if (rawCells.length == colCount) {
            normalizedRow.addAll(rawCells);
          } else if (rawCells.length < colCount) {
            normalizedRow.addAll(rawCells);
            while (normalizedRow.length < colCount) {
              normalizedRow.add('');
            }
          } else {
            normalizedRow.addAll(rawCells.take(colCount - 1));
            normalizedRow.add(rawCells.skip(colCount - 1).join(' · '));
          }
          rows.add(normalizedRow);
          i++;
        }
        blocks.add(
          ZwananeMdTableBlock(
            headers: headers,
            alignments: alignments,
            rows: rows,
            startLine: start,
            endLine: i - 1,
          ),
        );
        continue;
      }

      // 3. Contiguous interactive checklist block (- [ ] / - [x])
      final chkFirst = _checklistRegex.firstMatch(line);
      if (chkFirst != null) {
        flushProse(i - 1);
        final start = i;
        final items = <ZwananeMdChecklistItem>[];
        while (i < lines.length) {
          final m = _checklistRegex.firstMatch(lines[i]);
          if (m == null) break;
          final indentSpaces = m.group(1)!.length;
          items.add(
            ZwananeMdChecklistItem(
              lineIndex: i,
              checked: m.group(3)!.toLowerCase() == 'x',
              text: m.group(4)!.trim(),
              indentLevel: (indentSpaces ~/ 2).clamp(0, 3),
            ),
          );
          i++;
        }
        blocks.add(
          ZwananeMdChecklistBlock(
            items: items,
            startLine: start,
            endLine: i - 1,
          ),
        );
        continue;
      }

      // 4. Regular Markdown / Handwritten Prose line
      proseStart ??= i;
      proseLines.add(_normalizeProseLine(line));
      i++;
    }

    flushProse(lines.length - 1);
    return blocks;
  }

  /// Toggles a Markdown checklist checkbox (`- [ ]` <-> `- [x]`) at [lineIndex]
  /// inside [rawText], preserving all surrounding lines untouched.
  static String toggleCheckboxAtLine(String rawText, int lineIndex) {
    final normalized = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = normalized.split('\n');
    if (lineIndex < 0 || lineIndex >= lines.length) return rawText;

    final m = _checklistRegex.firstMatch(lines[lineIndex]);
    if (m == null) return rawText;

    final isChecked = m.group(3)!.toLowerCase() == 'x';
    final nextMark = isChecked ? ' ' : 'x';
    lines[lineIndex] = '${m.group(1)}${m.group(2)} [$nextMark] ${m.group(4)}';
    return lines.join('\n');
  }

  /// Non-destructive plain-text tidy helper when user taps "Tidy Paste" in Edit mode:
  /// cleans zero-width chars, fixes glued `##Heading` markers, and ensures clean spacing
  /// around pasted AI tables while keeping handwritten prose and `#tags` intact.
  static String tidyAiPaste(String raw) {
    final cleaned = cleanLinePreserving(raw);
    final lines = cleaned.split('\n');
    final out = <String>[];
    bool inFence = false;
    String fenceChar = '`';
    int fenceLen = 3;

    int i = 0;
    while (i < lines.length) {
      final line = lines[i];
      if (!inFence) {
        final f = _fenceStartRegex.firstMatch(line);
        if (f != null) {
          inFence = true;
          fenceChar = f.group(1)![0];
          fenceLen = f.group(1)!.length;
          if (out.isNotEmpty && out.last.trim().isNotEmpty) {
            out.add('');
          }
          out.add(line);
          i++;
          continue;
        }
      } else {
        out.add(line);
        final closeTrim = line.trim();
        if (closeTrim.length >= fenceLen &&
            closeTrim.split('').every((c) => c == fenceChar)) {
          inFence = false;
        }
        i++;
        continue;
      }

      if (i + 1 < lines.length && isTableHeaderPair(line, lines[i + 1])) {
        if (out.isNotEmpty && out.last.trim().isNotEmpty) {
          out.add('');
        }
        final headers = _splitTableRow(line);
        final colCount = headers.length;
        final aligns = _parseAlignments(lines[i + 1], colCount);
        final rows = <List<String>>[];
        i += 2;
        while (i < lines.length &&
            lines[i].trim().isNotEmpty &&
            lines[i].contains('|') &&
            !_fenceStartRegex.hasMatch(lines[i]) &&
            !_atxHeadingRegex.hasMatch(lines[i])) {
          final cells = _splitTableRow(lines[i]);
          while (cells.length < colCount) {
            cells.add('');
          }
          if (cells.length > colCount) {
            final trimmed = cells.take(colCount - 1).toList()
              ..add(cells.skip(colCount - 1).join(' · '));
            rows.add(trimmed);
          } else {
            rows.add(cells);
          }
          i++;
        }
        final tableBlock = ZwananeMdTableBlock(
          headers: headers,
          alignments: aligns,
          rows: rows,
          startLine: 0,
          endLine: 0,
        );
        out.addAll(tableBlock.toMarkdown().split('\n'));
        if (i < lines.length && lines[i].trim().isNotEmpty) {
          out.add('');
        }
        continue;
      }

      out.add(_normalizeProseLine(line));
      i++;
    }

    return out.join('\n').replaceAll(RegExp(r'\n{4,}'), '\n\n\n');
  }

  /// Generates a clean, hash-free, pipe-free card preview snippet for Notak & Okum cards.
  static String toCleanPreview(String raw, {int maxChars = 190}) {
    if (raw.trim().isEmpty) return '';
    final cleaned = cleanLinePreserving(raw);
    final lines = cleaned.split('\n');
    final previewParts = <String>[];
    bool inCode = false;
    String fenceChar = '`';
    int fenceLen = 3;

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;

      if (!inCode) {
        final f = _fenceStartRegex.firstMatch(line);
        if (f != null) {
          inCode = true;
          fenceChar = f.group(1)![0];
          fenceLen = f.group(1)!.length;
          continue;
        }
      } else {
        if (trimmed.length >= fenceLen &&
            trimmed.split('').every((c) => c == fenceChar)) {
          inCode = false;
        }
        continue;
      }

      // Skip table separator rows and horizontal rules
      if (isTableSeparatorLine(trimmed) || _hrRegex.hasMatch(trimmed)) {
        continue;
      }

      // Format table rows cleanly as "Col A · Col B" instead of raw "| A | B |"
      if (trimmed.contains('|') &&
          ((i + 1 < lines.length && isTableHeaderPair(line, lines[i + 1])) ||
              (i > 0 && isTableSeparatorLine(lines[i - 1])) ||
              trimmed.startsWith('|'))) {
        final cells = _splitTableRow(trimmed)
            .map((c) => stripInlineMarkdown(c).replaceAll('\n', ' '))
            .where((c) => c.isNotEmpty)
            .toList();
        if (cells.isNotEmpty) {
          previewParts.add(cells.join(' · '));
        }
        continue;
      }

      // Strip leading block markers
      var cleanLine = trimmed
          .replaceFirst(RegExp(r'^#{1,6}\s*'), '')
          .replaceFirst(RegExp(r'^>\s*'), '')
          .replaceFirst(RegExp(r'^[-*+]\s+\[[ xX]\]\s+'), '☐ ')
          .replaceFirst(RegExp(r'^[-*+•▪◦]\s+'), '• ');

      cleanLine = stripInlineMarkdown(cleanLine).trim();
      if (cleanLine.isNotEmpty) {
        previewParts.add(cleanLine);
      }

      if (previewParts.join('  ').length >= maxChars) break;
    }

    final joined = previewParts.join(' · ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (joined.length <= maxChars) return joined;
    return '${joined.substring(0, maxChars - 1).trimRight()}…';
  }

  /// Strips inline Markdown syntax (`**bold**`, `*italic*`, `` `code` ``, `~~strike~~`, links).
  static String stripInlineMarkdown(String s) {
    return s
        .replaceAll(_brTagRegex, ' ')
        .replaceAllMapped(_mdLinkRegex, (m) => m.group(1)!)
        .replaceAll(RegExp(r'\*\*(.+?)\*\*'), r'$1')
        .replaceAll(RegExp(r'__(.+?)__'), r'$1')
        .replaceAll(RegExp(r'~~(.+?)~~'), r'$1')
        .replaceAll(RegExp(r'`([^`]+)`'), r'$1')
        .replaceAll(RegExp(r'(?<!\*)\*([^\s*][^*]*?)\*(?!\*)'), r'$1');
  }

  /// Extracts genuine Zwanane `#tags` while ignoring Markdown headings (`## Title`),
  /// code blocks, URL anchors (`https://...#sec`), pure numbers (`#1`), and hex colors (`#FF5733`).
  static List<String> extractCleanHashtags(String text) {
    if (text.isEmpty) return const [];
    // Strip fenced and inline code first so code snippets never pollute tags
    final withoutCode = text
        .replaceAll(RegExp(r'```[\s\S]*?```'), ' ')
        .replaceAll(RegExp(r'~~~[\s\S]*?~~~'), ' ')
        .replaceAll(RegExp(r'`[^`\n]+`'), ' ');

    final matches =
        RegExp(r'(?:^|[\s(\[])#([a-zA-Z0-9_\-]+)').allMatches(withoutCode);
    final hexColorWithDigit =
        RegExp(r'^(?=[0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?$)(?=.*\d)[0-9a-fA-F]+$');
    final pureDigits = RegExp(r'^\d+$');

    final tags = <String>{};
    for (final m in matches) {
      final candidate = m.group(1)!;
      if (pureDigits.hasMatch(candidate)) continue;
      if (hexColorWithDigit.hasMatch(candidate)) continue;
      tags.add(candidate.toLowerCase());
    }
    return tags.toList();
  }
}

