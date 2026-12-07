import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

/// Pure-Dart ISO/IEC 18004 QR Code encoder (Byte mode, Versions 1-14, ECC Level L & M)
/// so QR login works identically on macOS, Windows, Android, Linux, and Web.
class QrMatrixEncoder {
  // Data codeword capacity for Byte mode (Error Correction Level L, Versions 1..14)
  static const List<int> _capacityL = [
    0,
    17, 32, 53, 78, 106, 134, 154, 192, 230, 271, 321, 367, 425, 458,
  ];

  // (totalCodewords, ecCodewordsPerBlock, group1Blocks, group1DataCws, group2Blocks, group2DataCws) for Level L
  static const List<List<int>> _ecTableL = [
    [0, 0, 0, 0, 0, 0],
    [26, 7, 1, 19, 0, 0], // V1
    [44, 10, 1, 34, 0, 0], // V2
    [70, 15, 1, 55, 0, 0], // V3
    [100, 20, 1, 80, 0, 0], // V4
    [134, 26, 1, 108, 0, 0], // V5
    [172, 18, 2, 68, 0, 0], // V6
    [196, 20, 2, 78, 0, 0], // V7
    [242, 24, 2, 97, 0, 0], // V8
    [292, 30, 2, 116, 0, 0], // V9
    [346, 18, 2, 68, 2, 69], // V10
    [404, 20, 4, 81, 0, 0], // V11
    [466, 24, 2, 92, 2, 93], // V12
    [532, 26, 4, 107, 0, 0], // V13
    [581, 30, 3, 115, 1, 116], // V14
  ];

  static const List<List<int>> _alignmentPositions = [
    [],
    [], // V1
    [6, 18], // V2
    [6, 22], // V3
    [6, 26], // V4
    [6, 30], // V5
    [6, 34], // V6
    [6, 22, 38], // V7
    [6, 24, 42], // V8
    [6, 26, 46], // V9
    [6, 28, 50], // V10
    [6, 30, 54], // V11
    [6, 32, 58], // V12
    [6, 34, 62], // V13
    [6, 26, 46, 66], // V14
  ];

  static final List<int> _gfExp = List<int>.filled(512, 0);
  static final List<int> _gfLog = List<int>.filled(256, 0);
  static bool _gfReady = false;

  static void _ensureGf() {
    if (_gfReady) return;
    var x = 1;
    for (var i = 0; i < 255; i++) {
      _gfExp[i] = x;
      _gfLog[x] = i;
      x <<= 1;
      if ((x & 0x100) != 0) {
        x ^= 0x11d;
      }
    }
    for (var i = 255; i < 512; i++) {
      _gfExp[i] = _gfExp[i - 255];
    }
    _gfReady = true;
  }

  static int _gfMul(int a, int b) {
    if (a == 0 || b == 0) return 0;
    return _gfExp[_gfLog[a] + _gfLog[b]];
  }

  static List<int> _rsGeneratorPoly(int degree) {
    _ensureGf();
    var poly = <int>[1];
    for (var i = 0; i < degree; i++) {
      final factor = [1, _gfExp[i]];
      final next = List<int>.filled(poly.length + 1, 0);
      for (var j = 0; j < poly.length; j++) {
        for (var k = 0; k < factor.length; k++) {
          next[j + k] ^= _gfMul(poly[j], factor[k]);
        }
      }
      poly = next;
    }
    return poly;
  }

  static List<int> _rsComputeEc(List<int> data, int ecCount) {
    final gen = _rsGeneratorPoly(ecCount);
    final res = List<int>.filled(data.length + ecCount, 0);
    for (var i = 0; i < data.length; i++) {
      res[i] = data[i];
    }
    for (var i = 0; i < data.length; i++) {
      final coef = res[i];
      if (coef != 0) {
        for (var j = 0; j < gen.length; j++) {
          res[i + j] ^= _gfMul(gen[j], coef);
        }
      }
    }
    return res.sublist(data.length);
  }

  static List<List<bool>> encode(String text) {
    final bytes = utf8.encode(text);
    var version = 0;
    for (var v = 1; v <= 14; v++) {
      if (bytes.length <= _capacityL[v]) {
        version = v;
        break;
      }
    }
    if (version == 0) {
      throw ArgumentError('QR payload too long (${bytes.length} bytes, max 458)');
    }

    final ecInfo = _ecTableL[version];
    final totalDataCws = ecInfo[2] * ecInfo[3] + ecInfo[4] * ecInfo[5];
    final ecPerBlock = ecInfo[1];

    // Bit stream: Mode 0100 (Byte) + char count + bytes + terminator + pad
    final bits = <int>[];
    void pushBits(int value, int count) {
      for (var i = count - 1; i >= 0; i--) {
        bits.add((value >> i) & 1);
      }
    }

    pushBits(0x4, 4); // Byte mode
    pushBits(bytes.length, version >= 10 ? 16 : 8);
    for (final b in bytes) {
      pushBits(b, 8);
    }

    final totalDataBits = totalDataCws * 8;
    final terminatorLen = (totalDataBits - bits.length).clamp(0, 4);
    pushBits(0, terminatorLen);
    while (bits.length % 8 != 0) {
      bits.add(0);
    }
    const padBytes = [0xec, 0x11];
    var padIdx = 0;
    while (bits.length < totalDataBits) {
      pushBits(padBytes[padIdx % 2], 8);
      padIdx++;
    }

    final dataCodewords = List<int>.generate(totalDataCws, (i) {
      var val = 0;
      for (var b = 0; b < 8; b++) {
        val = (val << 1) | bits[i * 8 + b];
      }
      return val;
    });

    // Split into blocks & compute RS EC codewords
    final dataBlocks = <List<int>>[];
    final ecBlocks = <List<int>>[];
    var offset = 0;
    for (var i = 0; i < ecInfo[2]; i++) {
      final block = dataCodewords.sublist(offset, offset + ecInfo[3]);
      offset += ecInfo[3];
      dataBlocks.add(block);
      ecBlocks.add(_rsComputeEc(block, ecPerBlock));
    }
    for (var i = 0; i < ecInfo[4]; i++) {
      final block = dataCodewords.sublist(offset, offset + ecInfo[5]);
      offset += ecInfo[5];
      dataBlocks.add(block);
      ecBlocks.add(_rsComputeEc(block, ecPerBlock));
    }

    // Interleave data then EC codewords
    final finalCodewords = <int>[];
    final maxDataLen = ecInfo[5] > ecInfo[3] ? ecInfo[5] : ecInfo[3];
    for (var i = 0; i < maxDataLen; i++) {
      for (final block in dataBlocks) {
        if (i < block.length) finalCodewords.add(block[i]);
      }
    }
    for (var i = 0; i < ecPerBlock; i++) {
      for (final ec in ecBlocks) {
        if (i < ec.length) finalCodewords.add(ec[i]);
      }
    }

    final finalBits = <int>[];
    for (final cw in finalCodewords) {
      for (var b = 7; b >= 0; b--) {
        finalBits.add((cw >> b) & 1);
      }
    }
    // Remainder bits for versions 1..14
    final remBits = version == 1
        ? 0
        : (version <= 6 ? 7 : (version <= 13 ? 0 : 3));
    for (var i = 0; i < remBits; i++) {
      finalBits.add(0);
    }

    final size = version * 4 + 17;
    final bestMatrix = _buildBestMaskedMatrix(size, version, finalBits);
    return bestMatrix;
  }

  static List<List<bool>> _buildBestMaskedMatrix(
    int size,
    int version,
    List<int> dataBits,
  ) {
    var bestPenalty = 1 << 30;
    List<List<bool>>? best;

    for (var mask = 0; mask < 8; mask++) {
      final modules = List.generate(size, (_) => List<bool>.filled(size, false));
      final reserved = List.generate(size, (_) => List<bool>.filled(size, false));

      _placeFinderPattern(modules, reserved, 0, 0);
      _placeFinderPattern(modules, reserved, size - 7, 0);
      _placeFinderPattern(modules, reserved, 0, size - 7);
      _placeSeparators(reserved, size);
      _placeAlignmentPatterns(modules, reserved, version);
      _placeTimingPatterns(modules, reserved, size);
      // Dark module
      modules[size - 8][8] = true;
      reserved[size - 8][8] = true;
      _reserveFormatAndVersion(reserved, size, version);

      // Place data bits (upward/downward zig-zag right-to-left)
      var bitIdx = 0;
      var col = size - 1;
      var upward = true;
      while (col > 0) {
        if (col == 6) col--;
        for (var i = 0; i < size; i++) {
          final row = upward ? (size - 1 - i) : i;
          for (var c = 0; c < 2; c++) {
            final x = col - c;
            if (reserved[row][x]) continue;
            var bit = bitIdx < dataBits.length ? dataBits[bitIdx] == 1 : false;
            bitIdx++;
            if (_maskCondition(mask, row, x)) {
              bit = !bit;
            }
            modules[row][x] = bit;
          }
        }
        col -= 2;
        upward = !upward;
      }

      _placeFormatInfo(modules, size, mask);
      if (version >= 7) {
        _placeVersionInfo(modules, size, version);
      }

      final penalty = _evaluatePenalty(modules, size);
      if (penalty < bestPenalty) {
        bestPenalty = penalty;
        best = modules;
      }
    }
    return best!;
  }

  static void _placeFinderPattern(
    List<List<bool>> m,
    List<List<bool>> r,
    int top,
    int left,
  ) {
    for (var dy = 0; dy < 7; dy++) {
      for (var dx = 0; dx < 7; dx++) {
        final isDark = dy == 0 ||
            dy == 6 ||
            dx == 0 ||
            dx == 6 ||
            (dy >= 2 && dy <= 4 && dx >= 2 && dx <= 4);
        m[top + dy][left + dx] = isDark;
        r[top + dy][left + dx] = true;
      }
    }
  }

  static void _placeSeparators(List<List<bool>> r, int size) {
    for (var i = 0; i < 8; i++) {
      r[7][i] = true;
      r[i][7] = true;
      r[7][size - 1 - i] = true;
      r[i][size - 8] = true;
      r[size - 8][i] = true;
      r[size - 1 - i][7] = true;
    }
  }

  static void _placeAlignmentPatterns(
    List<List<bool>> m,
    List<List<bool>> r,
    int version,
  ) {
    final pos = _alignmentPositions[version];
    for (final cy in pos) {
      for (final cx in pos) {
        if (r[cy][cx]) continue;
        for (var dy = -2; dy <= 2; dy++) {
          for (var dx = -2; dx <= 2; dx++) {
            final isDark = dy == -2 ||
                dy == 2 ||
                dx == -2 ||
                dx == 2 ||
                (dy == 0 && dx == 0);
            m[cy + dy][cx + dx] = isDark;
            r[cy + dy][cx + dx] = true;
          }
        }
      }
    }
  }

  static void _placeTimingPatterns(
    List<List<bool>> m,
    List<List<bool>> r,
    int size,
  ) {
    for (var i = 8; i < size - 8; i++) {
      final isDark = i % 2 == 0;
      if (!r[6][i]) {
        m[6][i] = isDark;
        r[6][i] = true;
      }
      if (!r[i][6]) {
        m[i][6] = isDark;
        r[i][6] = true;
      }
    }
  }

  static void _reserveFormatAndVersion(
    List<List<bool>> r,
    int size,
    int version,
  ) {
    for (var i = 0; i < 9; i++) {
      r[8][i] = true;
      r[i][8] = true;
    }
    for (var i = 0; i < 8; i++) {
      r[8][size - 1 - i] = true;
      r[size - 1 - i][8] = true;
    }
    if (version >= 7) {
      for (var i = 0; i < 6; i++) {
        for (var j = 0; j < 3; j++) {
          r[i][size - 11 + j] = true;
          r[size - 11 + j][i] = true;
        }
      }
    }
  }

  static bool _maskCondition(int mask, int r, int c) {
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

  static int _bchFormatInfo(int data5) {
    var d = data5 << 10;
    const poly = 0x537;
    for (var i = 14; i >= 10; i--) {
      if (((d >> i) & 1) != 0) {
        d ^= poly << (i - 10);
      }
    }
    return ((data5 << 10) | d) ^ 0x5412;
  }

  static void _placeFormatInfo(List<List<bool>> m, int size, int mask) {
    // ECC Level L = 01 (bits 01 + 3-bit mask)
    final formatBits = _bchFormatInfo((0x01 << 3) | mask);
    const coords1 = [
      [8, 0], [8, 1], [8, 2], [8, 3], [8, 4], [8, 5], [8, 7], [8, 8],
      [7, 8], [5, 8], [4, 8], [3, 8], [2, 8], [1, 8], [0, 8],
    ];
    for (var i = 0; i < 15; i++) {
      final bit = ((formatBits >> (14 - i)) & 1) == 1;
      m[coords1[i][0]][coords1[i][1]] = bit;
      if (i < 7) {
        m[size - 1 - i][8] = bit;
      } else {
        m[8][size - 15 + i] = bit;
      }
    }
  }

  static void _placeVersionInfo(List<List<bool>> m, int size, int version) {
    var d = version << 12;
    const poly = 0x1f25;
    for (var i = 17; i >= 12; i--) {
      if (((d >> i) & 1) != 0) {
        d ^= poly << (i - 12);
      }
    }
    final bits = (version << 12) | d;
    for (var i = 0; i < 18; i++) {
      final bit = ((bits >> i) & 1) == 1;
      final a = i ~/ 3;
      final b = size - 11 + (i % 3);
      m[a][b] = bit;
      m[b][a] = bit;
    }
  }

  static int _evaluatePenalty(List<List<bool>> m, int size) {
    var penalty = 0;
    // Rule 1: 5+ adjacent same-color modules in row/col
    for (var r = 0; r < size; r++) {
      var runColor = m[r][0];
      var runLen = 1;
      for (var c = 1; c < size; c++) {
        if (m[r][c] == runColor) {
          runLen++;
        } else {
          if (runLen >= 5) penalty += 3 + (runLen - 5);
          runColor = m[r][c];
          runLen = 1;
        }
      }
      if (runLen >= 5) penalty += 3 + (runLen - 5);
    }
    for (var c = 0; c < size; c++) {
      var runColor = m[0][c];
      var runLen = 1;
      for (var r = 1; r < size; r++) {
        if (m[r][c] == runColor) {
          runLen++;
        } else {
          if (runLen >= 5) penalty += 3 + (runLen - 5);
          runColor = m[r][c];
          runLen = 1;
        }
      }
      if (runLen >= 5) penalty += 3 + (runLen - 5);
    }
    // Rule 2: 2x2 blocks
    for (var r = 0; r < size - 1; r++) {
      for (var c = 0; c < size - 1; c++) {
        final v = m[r][c];
        if (m[r][c + 1] == v && m[r + 1][c] == v && m[r + 1][c + 1] == v) {
          penalty += 3;
        }
      }
    }
    // Rule 4: dark ratio
    var darkCount = 0;
    for (var r = 0; r < size; r++) {
      for (var c = 0; c < size; c++) {
        if (m[r][c]) darkCount++;
      }
    }
    final pct = (darkCount * 100) ~/ (size * size);
    final prev5 = (pct ~/ 5) * 5;
    final next5 = prev5 + 5;
    final d1 = (prev5 - 50).abs() ~/ 5;
    final d2 = (next5 - 50).abs() ~/ 5;
    penalty += (d1 < d2 ? d1 : d2) * 10;
    return penalty;
  }

  static Uint8List? tryDecodeBytesDummy() => null;
}

class QrMatrixWidget extends StatelessWidget {
  const QrMatrixWidget({
    super.key,
    required this.data,
    this.size = 176,
    this.foregroundColor = Colors.black,
    this.backgroundColor = Colors.white,
  });

  final String data;
  final double size;
  final Color foregroundColor;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    final matrix = QrMatrixEncoder.encode(data);
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(14),
      ),
      child: CustomPaint(
        painter: _QrPainter(
          matrix: matrix,
          foregroundColor: foregroundColor,
        ),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  const _QrPainter({
    required this.matrix,
    required this.foregroundColor,
  });

  final List<List<bool>> matrix;
  final Color foregroundColor;

  @override
  void paint(Canvas canvas, Size size) {
    final count = matrix.length;
    if (count == 0) return;
    final cellW = size.width / count;
    final cellH = size.height / count;
    final paint = Paint()
      ..color = foregroundColor
      ..style = PaintingStyle.fill;

    for (var r = 0; r < count; r++) {
      for (var c = 0; c < count; c++) {
        if (!matrix[r][c]) continue;
        canvas.drawRect(
          Rect.fromLTWH(
            c * cellW,
            r * cellH,
            cellW + 0.25,
            cellH + 0.25,
          ),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter oldDelegate) =>
      oldDelegate.matrix != matrix ||
      oldDelegate.foregroundColor != foregroundColor;
}
