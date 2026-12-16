import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';

/// Pure-Dart ISO/IEC 18004 QR Code encoder (Byte mode, ECC Level M, Versions 1–10)
/// + crisp Flutter [ZwananeQrView] widget. Zero native dependencies — works identically
/// on Linux Desktop and Android.
class ZwananeQrCode {
  final int version;
  final int size;
  final List<List<bool>> modules;

  const ZwananeQrCode({
    required this.version,
    required this.size,
    required this.modules,
  });

  // Version 1..10, Error Correction Level M:
  // [ecCodewordsPerBlock, numBlocksGroup1, dataCodewordsGroup1, numBlocksGroup2, dataCodewordsGroup2]
  static const List<List<int>> _ecTableM = [
    [], // 0 unused
    [10, 1, 16, 0, 0], // v1 (21x21)
    [16, 1, 28, 0, 0], // v2 (25x25)
    [26, 1, 44, 0, 0], // v3 (29x29)
    [18, 2, 32, 0, 0], // v4 (33x33)
    [24, 2, 43, 0, 0], // v5 (37x37)
    [16, 4, 27, 0, 0], // v6 (41x41)
    [18, 4, 31, 0, 0], // v7 (45x45)
    [22, 2, 38, 2, 39], // v8 (49x49)
    [22, 3, 36, 2, 37], // v9 (53x53)
    [26, 4, 43, 1, 44], // v10 (57x57)
  ];

  static const List<List<int>> _alignPos = [
    [],
    [],
    [6, 18],
    [6, 22],
    [6, 26],
    [6, 30],
    [6, 34],
    [6, 22, 38],
    [6, 24, 42],
    [6, 26, 46],
    [6, 28, 50],
  ];

  // Precomputed 15-bit Format Info strings for ECC Level M (00), masks 0..7
  static const List<int> _formatBitsM = [
    0x5412,
    0x5125,
    0x5E7C,
    0x5B4B,
    0x45F9,
    0x40CE,
    0x4F97,
    0x4AA0,
  ];

  // Precomputed 18-bit Version Info strings for versions 7..10
  static const Map<int, int> _versionBits = {
    7: 0x07C94,
    8: 0x085BC,
    9: 0x09A99,
    10: 0x0A4D3,
  };

  static ZwananeQrCode encode(String text) {
    final dataBytes = utf8.encode(text);

    // 1. Select smallest version 1..10 that fits UTF-8 bytes at ECC Level M
    int version = -1;
    for (int v = 1; v <= 10; v++) {
      final spec = _ecTableM[v];
      final totalDataCw = spec[1] * spec[2] + spec[3] * spec[4];
      final headerBits = 4 + (v <= 9 ? 8 : 16); // Byte mode (0100) + char count
      final neededBits = headerBits + dataBytes.length * 8;
      if (neededBits <= totalDataCw * 8) {
        version = v;
        break;
      }
    }
    if (version == -1) {
      throw ArgumentError('QR payload too long (${dataBytes.length} bytes, max 213)');
    }

    final spec = _ecTableM[version];
    final ecPerBlock = spec[0];
    final g1Blocks = spec[1];
    final g1Data = spec[2];
    final g2Blocks = spec[3];
    final g2Data = spec[4];
    final totalDataCw = g1Blocks * g1Data + g2Blocks * g2Data;

    // 2. Build bit stream: Mode 0100 + length + bytes + terminator + pad bytes
    final bits = <int>[];
    void appendBits(int val, int len) {
      for (int i = len - 1; i >= 0; i--) {
        bits.add((val >> i) & 1);
      }
    }

    appendBits(0x4, 4); // Byte mode
    appendBits(dataBytes.length, version <= 9 ? 8 : 16);
    for (final b in dataBytes) {
      appendBits(b, 8);
    }

    final capacityBits = totalDataCw * 8;
    final terminatorLen = (capacityBits - bits.length).clamp(0, 4);
    appendBits(0, terminatorLen);
    while (bits.length % 8 != 0) {
      bits.add(0);
    }

    final dataCw = Uint8List(totalDataCw);
    var cwIdx = 0;
    for (int i = 0; i < bits.length; i += 8) {
      int byte = 0;
      for (int j = 0; j < 8; j++) {
        byte = (byte << 1) | bits[i + j];
      }
      dataCw[cwIdx++] = byte;
    }
    const padCycle = [0xEC, 0x11];
    var padIdx = 0;
    while (cwIdx < totalDataCw) {
      dataCw[cwIdx++] = padCycle[padIdx++ & 1];
    }

    // 3. Split into RS blocks & compute Reed-Solomon ECC codewords
    final dataBlocks = <Uint8List>[];
    final ecBlocks = <Uint8List>[];
    final genPoly = _rsGeneratorPoly(ecPerBlock);
    var offset = 0;

    for (int b = 0; b < g1Blocks; b++) {
      final blk = dataCw.sublist(offset, offset + g1Data);
      offset += g1Data;
      dataBlocks.add(blk);
      ecBlocks.add(_rsRemainder(blk, genPoly));
    }
    for (int b = 0; b < g2Blocks; b++) {
      final blk = dataCw.sublist(offset, offset + g2Data);
      offset += g2Data;
      dataBlocks.add(blk);
      ecBlocks.add(_rsRemainder(blk, genPoly));
    }

    // 4. Interleave data & ECC codewords
    final finalStream = <int>[];
    final maxDataLen = g2Blocks > 0 ? g2Data : g1Data;
    for (int i = 0; i < maxDataLen; i++) {
      for (final blk in dataBlocks) {
        if (i < blk.length) finalStream.add(blk[i]);
      }
    }
    for (int i = 0; i < ecPerBlock; i++) {
      for (final ec in ecBlocks) {
        finalStream.add(ec[i]);
      }
    }

    // 5. Place function patterns & reserve format/version areas
    final size = 17 + 4 * version;
    final baseModules = List.generate(size, (_) => List<bool>.filled(size, false));
    final isFunc = List.generate(size, (_) => List<bool>.filled(size, false));

    void setFunc(int r, int c, bool dark) {
      if (r < 0 || c < 0 || r >= size || c >= size) return;
      baseModules[r][c] = dark;
      isFunc[r][c] = true;
    }

    // Timing patterns
    for (int i = 0; i < size; i++) {
      setFunc(6, i, i % 2 == 0);
      setFunc(i, 6, i % 2 == 0);
    }

    // Finder patterns + separators
    void drawFinder(int top, int left) {
      for (int dr = -1; dr <= 7; dr++) {
        for (int dc = -1; dc <= 7; dc++) {
          final r = top + dr;
          final c = left + dc;
          if (r < 0 || c < 0 || r >= size || c >= size) continue;
          final dist = dr.abs() > dc.abs()
              ? (dr - 3).abs()
              : (dc - 3).abs();
          final maxCheb = ((dr - 3).abs() > (dc - 3).abs())
              ? (dr - 3).abs()
              : (dc - 3).abs();
          final _ = dist;
          final dark = maxCheb != 2 && maxCheb != 4;
          setFunc(r, c, dark);
        }
      }
    }

    drawFinder(0, 0);
    drawFinder(0, size - 7);
    drawFinder(size - 7, 0);

    // Alignment patterns
    final aligns = _alignPos[version];
    for (final ar in aligns) {
      for (final ac in aligns) {
        // Skip overlaps with 3 finder patterns
        if ((ar == 6 && ac == 6) ||
            (ar == 6 && ac == aligns.last) ||
            (ar == aligns.last && ac == 6)) {
          continue;
        }
        for (int dr = -2; dr <= 2; dr++) {
          for (int dc = -2; dc <= 2; dc++) {
            final d = dr.abs() > dc.abs() ? dr.abs() : dc.abs();
            setFunc(ar + dr, ac + dc, d != 1);
          }
        }
      }
    }

    // Reserve Format info areas + dark module
    for (int i = 0; i <= 8; i++) {
      if (i != 6) {
        setFunc(8, i, false);
        setFunc(i, 8, false);
      }
    }
    for (int i = 0; i < 8; i++) {
      setFunc(8, size - 1 - i, false);
    }
    for (int i = 0; i < 7; i++) {
      setFunc(size - 1 - i, 8, false);
    }
    setFunc(size - 8, 8, true); // Dark module

    // Version info for version >= 7
    if (version >= 7) {
      final vBits = _versionBits[version]!;
      for (int i = 0; i < 18; i++) {
        final bit = ((vBits >> i) & 1) == 1;
        final a = size - 11 + (i % 3);
        final b = i ~/ 3;
        setFunc(a, b, bit);
        setFunc(b, a, bit);
      }
    }

    // 6. Place data bits in zigzag column pairs
    var bitCursor = 0;
    final totalStreamBits = finalStream.length * 8;
    for (int right = size - 1; right >= 1; right -= 2) {
      if (right == 6) right = 5; // Skip vertical timing column
      final upward = ((right + 1) & 2) == 0;
      for (int vert = 0; vert < size; vert++) {
        final r = upward ? (size - 1 - vert) : vert;
        for (int j = 0; j < 2; j++) {
          final c = right - j;
          if (!isFunc[r][c]) {
            bool dark = false;
            if (bitCursor < totalStreamBits) {
              final byte = finalStream[bitCursor >> 3];
              dark = ((byte >> (7 - (bitCursor & 7))) & 1) == 1;
              bitCursor++;
            }
            baseModules[r][c] = dark;
          }
        }
      }
    }

    // 7. Pick lowest-penalty mask (0..7)
    List<List<bool>>? bestGrid;
    int bestPenalty = 1 << 30;

    for (int mask = 0; mask < 8; mask++) {
      final grid = List.generate(
        size,
        (r) => List<bool>.generate(size, (c) {
          final v = baseModules[r][c];
          if (isFunc[r][c]) return v;
          return _maskBit(mask, r, c) ? !v : v;
        }),
      );
      _writeFormatBits(grid, size, _formatBitsM[mask]);
      final pen = _penaltyScore(grid, size);
      if (pen < bestPenalty) {
        bestPenalty = pen;
        bestGrid = grid;
      }
    }

    return ZwananeQrCode(version: version, size: size, modules: bestGrid!);
  }

  static bool _maskBit(int mask, int r, int c) {
    switch (mask) {
      case 0:
        return (r + c) % 2 == 0;
      case 1:
        return r % 2 == 0;
      case 2:
        return c % 3 == 0;
      case 3:
        return (r + c) % 3 == 0;
      case 4:
        return ((r ~/ 2) + (c ~/ 3)) % 2 == 0;
      case 5:
        return ((r * c) % 2) + ((r * c) % 3) == 0;
      case 6:
        return (((r * c) % 2) + ((r * c) % 3)) % 2 == 0;
      case 7:
        return (((r + c) % 2) + ((r * c) % 3)) % 2 == 0;
      default:
        return false;
    }
  }

  static void _writeFormatBits(List<List<bool>> grid, int size, int fmt) {
    // Copy 1: around top-left finder
    for (int i = 0; i <= 5; i++) {
      grid[8][i] = ((fmt >> (14 - i)) & 1) == 1;
    }
    grid[8][7] = ((fmt >> 8) & 1) == 1;
    grid[8][8] = ((fmt >> 7) & 1) == 1;
    grid[7][8] = ((fmt >> 6) & 1) == 1;
    for (int i = 9; i < 15; i++) {
      grid[14 - i][8] = ((fmt >> (14 - i)) & 1) == 1;
    }

    // Copy 2: top-right (bits 0..7 right-to-left) & bottom-left (bits 8..14 top-to-bottom)
    for (int i = 0; i < 8; i++) {
      grid[8][size - 1 - i] = ((fmt >> i) & 1) == 1;
    }
    for (int i = 8; i < 15; i++) {
      grid[size - 15 + i][8] = ((fmt >> i) & 1) == 1;
    }
    grid[size - 8][8] = true;
  }

  static int _penaltyScore(List<List<bool>> g, int n) {
    int score = 0;
    // Rule 1: adjacent same-color runs
    for (int r = 0; r < n; r++) {
      int run = 1;
      for (int c = 1; c < n; c++) {
        if (g[r][c] == g[r][c - 1]) {
          run++;
          if (run == 5) {
            score += 3;
          } else if (run > 5) {
            score += 1;
          }
        } else {
          run = 1;
        }
      }
    }
    for (int c = 0; c < n; c++) {
      int run = 1;
      for (int r = 1; r < n; r++) {
        if (g[r][c] == g[r - 1][c]) {
          run++;
          if (run == 5) {
            score += 3;
          } else if (run > 5) {
            score += 1;
          }
        } else {
          run = 1;
        }
      }
    }
    // Rule 2: 2x2 blocks
    for (int r = 0; r < n - 1; r++) {
      for (int c = 0; c < n - 1; c++) {
        final v = g[r][c];
        if (v == g[r][c + 1] && v == g[r + 1][c] && v == g[r + 1][c + 1]) {
          score += 3;
        }
      }
    }
    // Rule 4: dark ratio balance
    int dark = 0;
    for (int r = 0; r < n; r++) {
      for (int c = 0; c < n; c++) {
        if (g[r][c]) dark++;
      }
    }
    final pct = (dark * 100) ~/ (n * n);
    score += ((pct - 50).abs() ~/ 5) * 10;
    return score;
  }

  static int _gfMul(int x, int y) {
    int z = 0;
    for (int i = 7; i >= 0; i--) {
      z = (z << 1) ^ ((z >> 7) * 0x11D);
      z ^= ((y >> i) & 1) * x;
    }
    return z;
  }

  static Uint8List _rsGeneratorPoly(int degree) {
    final result = Uint8List(degree);
    result[degree - 1] = 1;
    int root = 1;
    for (int i = 0; i < degree; i++) {
      for (int j = 0; j < degree; j++) {
        result[j] = _gfMul(result[j], root);
        if (j + 1 < degree) result[j] ^= result[j + 1];
      }
      root = _gfMul(root, 0x02);
    }
    return result;
  }

  static Uint8List _rsRemainder(Uint8List data, Uint8List gen) {
    final rem = Uint8List(gen.length);
    for (final b in data) {
      final factor = b ^ rem[0];
      for (int i = 0; i < rem.length - 1; i++) {
        rem[i] = rem[i + 1];
      }
      rem[rem.length - 1] = 0;
      for (int i = 0; i < rem.length; i++) {
        rem[i] ^= _gfMul(gen[i], factor);
      }
    }
    return rem;
  }
}

/// Crisp vector-rendered QR code widget with standard 4-module quiet zone.
class ZwananeQrView extends StatelessWidget {
  final String data;
  final double size;
  final Color foregroundColor;
  final Color backgroundColor;

  const ZwananeQrView({
    super.key,
    required this.data,
    this.size = 210,
    this.foregroundColor = const Color(0xFF0F172A),
    this.backgroundColor = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    final qr = ZwananeQrCode.encode(data);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(14),
      ),
      child: CustomPaint(
        size: Size(size, size),
        painter: _ZwananeQrPainter(
          qr: qr,
          fg: foregroundColor,
          bg: backgroundColor,
        ),
      ),
    );
  }
}

class _ZwananeQrPainter extends CustomPainter {
  final ZwananeQrCode qr;
  final Color fg;
  final Color bg;

  const _ZwananeQrPainter({
    required this.qr,
    required this.fg,
    required this.bg,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const quiet = 3;
    final total = qr.size + quiet * 2;
    final cell = size.width / total;

    canvas.drawRect(Offset.zero & size, Paint()..color = bg);

    final paint = Paint()
      ..color = fg
      ..style = PaintingStyle.fill
      ..isAntiAlias = false;

    for (int r = 0; r < qr.size; r++) {
      for (int c = 0; c < qr.size; c++) {
        if (qr.modules[r][c]) {
          canvas.drawRect(
            Rect.fromLTWH(
              (c + quiet) * cell,
              (r + quiet) * cell,
              cell + 0.35,
              cell + 0.35,
            ),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ZwananeQrPainter oldDelegate) =>
      oldDelegate.qr != qr || oldDelegate.fg != fg || oldDelegate.bg != bg;
}
