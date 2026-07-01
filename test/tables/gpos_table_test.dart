import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/font_header.dart';
import 'package:glyph_path/src/resource_limits.dart';
import 'package:glyph_path/src/tables/gpos.dart';

// ---------------------------------------------------------------------------
// Binary builders
// ---------------------------------------------------------------------------

/// Wraps a pre-built subtable in a minimal GPOS table structure.
///
/// The GPOS has one feature with [featureTag] referencing one lookup of
/// [lookupType]. The subtable bytes are appended after the lookup header.
Uint8List _buildGposTable({
  required Uint8List subtable,
  String featureTag = 'kern',
  int lookupType = 2,
}) {
  // Fixed positions (all absolute within the output binary):
  const int scriptListOff = 10; // 2 bytes: ScriptCount=0
  const int featureListOff = 12; // 8 bytes: Count + 1 FeatureRecord
  const int featureDataOff = 20; // 6 bytes: Params + LookupCount + LookupIndex
  const int lookupListOff = 26; // 4 bytes: Count + 1 Offset
  const int lookupOff = 30; // 8 bytes: Type + Flag + SubCount + 1 SubOffset
  const int subtableOff = 38;
  final int totalSize = subtableOff + subtable.length;

  final Uint8List bytes = Uint8List(totalSize);
  final ByteData v = ByteData.sublistView(bytes);

  // GPOS header
  v.setUint16(0, 1, Endian.big); // MajorVersion
  v.setUint16(2, 0, Endian.big); // MinorVersion
  v.setUint16(4, scriptListOff, Endian.big);
  v.setUint16(6, featureListOff, Endian.big);
  v.setUint16(8, lookupListOff, Endian.big);

  // ScriptList: 0 scripts
  v.setUint16(scriptListOff, 0, Endian.big);

  // FeatureList: 1 feature
  v.setUint16(featureListOff, 1, Endian.big);
  final List<int> tag = featureTag.codeUnits;
  bytes[featureListOff + 2] = tag[0];
  bytes[featureListOff + 3] = tag[1];
  bytes[featureListOff + 4] = tag[2];
  bytes[featureListOff + 5] = tag[3];
  v.setUint16(featureListOff + 6, featureDataOff - featureListOff, Endian.big);

  // Feature data: references lookup index 0
  v.setUint16(featureDataOff, 0, Endian.big); // FeatureParamsOffset
  v.setUint16(featureDataOff + 2, 1, Endian.big); // LookupIndexCount
  v.setUint16(featureDataOff + 4, 0, Endian.big); // LookupListIndex[0]

  // LookupList: 1 lookup
  v.setUint16(lookupListOff, 1, Endian.big);
  v.setUint16(lookupListOff + 2, lookupOff - lookupListOff, Endian.big);

  // Lookup header
  v.setUint16(lookupOff, lookupType, Endian.big);
  v.setUint16(lookupOff + 2, 0, Endian.big); // LookupFlag
  v.setUint16(lookupOff + 4, 1, Endian.big); // SubTableCount
  v.setUint16(lookupOff + 6, subtableOff - lookupOff, Endian.big);

  // Subtable payload
  bytes.setRange(subtableOff, subtableOff + subtable.length, subtable);

  return bytes;
}

/// Builds a PairPosFormat 1 subtable binary.
///
/// [pairs] is a list of (leftGlyphId, rightGlyphId, xAdvance).
/// ValueFormat1 = 0x0004 (XAdvance only), ValueFormat2 = 0.
Uint8List _buildFormat1Subtable(
  List<(int left, int right, int xAdv)> pairs, {
  int valueFormat1 = 0x0004,
}) {
  // Group by left glyph (sorted for Coverage).
  final Map<int, List<(int, int)>> byLeft = <int, List<(int, int)>>{};
  for (final (int, int, int) p in pairs) {
    byLeft.putIfAbsent(p.$1, () => <(int, int)>[]).add((p.$2, p.$3));
  }
  final List<int> leftGlyphs = byLeft.keys.toList()..sort();

  // Compute sizes and relative offsets (all relative to subtable start = 0).
  // Header: PosFormat(2) + CoverageOffset(2) + VF1(2) + VF2(2) + PairSetCount(2)
  //         + PairSetOffset[n](2 each)
  final int headerSize = 10 + leftGlyphs.length * 2;
  final int coverageRelOff = headerSize;
  final int coverageSize = 4 + leftGlyphs.length * 2;

  int pairSetBase = headerSize + coverageSize;
  final List<int> pairSetRelOffsets = <int>[];
  for (final int lg in leftGlyphs) {
    pairSetRelOffsets.add(pairSetBase);
    // valueRecord size = number of set bits in valueFormat1 * 2 bytes
    final int vrSize = _valueRecordSize(valueFormat1);
    pairSetBase += 2 + byLeft[lg]!.length * (2 + vrSize);
  }
  final int totalSize = pairSetBase;

  final Uint8List bytes = Uint8List(totalSize);
  final ByteData v = ByteData.sublistView(bytes);
  int pos = 0;

  // PairPosFormat1 header
  v.setUint16(pos, 1, Endian.big);
  pos += 2;
  v.setUint16(pos, coverageRelOff, Endian.big);
  pos += 2;
  v.setUint16(pos, valueFormat1, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // VF2
  v.setUint16(pos, leftGlyphs.length, Endian.big);
  pos += 2;
  for (final int off in pairSetRelOffsets) {
    v.setUint16(pos, off, Endian.big);
    pos += 2;
  }

  // Coverage Format 1
  v.setUint16(pos, 1, Endian.big);
  pos += 2;
  v.setUint16(pos, leftGlyphs.length, Endian.big);
  pos += 2;
  for (final int g in leftGlyphs) {
    v.setUint16(pos, g, Endian.big);
    pos += 2;
  }

  // PairSets
  for (final int lg in leftGlyphs) {
    final List<(int, int)> rPairs = byLeft[lg]!;
    v.setUint16(pos, rPairs.length, Endian.big);
    pos += 2;
    for (final (int right, int xAdv) in rPairs) {
      v.setUint16(pos, right, Endian.big);
      pos += 2;
      // Write ValueRecord1 fields in order based on valueFormat1.
      if (valueFormat1 & 0x0001 != 0) {
        v.setInt16(pos, 0, Endian.big);
        pos += 2;
      }
      if (valueFormat1 & 0x0002 != 0) {
        v.setInt16(pos, 0, Endian.big);
        pos += 2;
      }
      if (valueFormat1 & 0x0004 != 0) {
        v.setInt16(pos, xAdv, Endian.big);
        pos += 2;
      }
      if (valueFormat1 & 0x0008 != 0) {
        v.setInt16(pos, 0, Endian.big);
        pos += 2;
      }
    }
  }

  return bytes;
}

/// Builds a PairPosFormat 2 subtable where valueFormat1=0 and valueFormat2=0
/// (cellSize=0). The specified class counts are encoded in the header but no
/// matrix bytes are needed because each value record is 0 bytes wide.
Uint8List _buildFormat2SubtableZeroValueFormat({
  required int class1Count,
  required int class2Count,
}) {
  // Layout (relative to subtable start):
  //   0  header (16 bytes)
  //  16  Coverage: Format 1, glyphCount=0
  //  20  ClassDef1: Format 2, rangeCount=0
  //  24  ClassDef2: Format 2, rangeCount=0
  const int covOff = 16;
  const int cd1Off = 20;
  const int cd2Off = 24;
  final Uint8List bytes = Uint8List(28);
  final ByteData v = ByteData.sublistView(bytes);
  v.setUint16(0, 2, Endian.big);
  v.setUint16(2, covOff, Endian.big);
  v.setUint16(4, 0, Endian.big); // valueFormat1=0
  v.setUint16(6, 0, Endian.big); // valueFormat2=0
  v.setUint16(8, cd1Off, Endian.big);
  v.setUint16(10, cd2Off, Endian.big);
  v.setUint16(12, class1Count, Endian.big);
  v.setUint16(14, class2Count, Endian.big);
  v.setUint16(16, 1, Endian.big); // Coverage Format 1
  v.setUint16(18, 0, Endian.big); // glyphCount=0
  v.setUint16(20, 2, Endian.big); // ClassDef Format 2
  v.setUint16(22, 0, Endian.big); // rangeCount=0
  v.setUint16(24, 2, Endian.big); // ClassDef Format 2
  v.setUint16(26, 0, Endian.big); // rangeCount=0
  return bytes;
}

/// Builds a PairPosFormat 2 subtable with class1Count=256, class2Count=256
/// (product=65536 > maxGposMatrixCells=65535) and a full zero matrix.
///
/// Coverage and ClassDef offsets are set to 0, which points them at the
/// posFormat=2 header byte. _parseClassDef reads format=2, rangeCount=0 →
/// empty map. _parseCoverageOrdered reads coverageFormat=2, rangeCount=0 →
/// empty list. This lets the current code (without the matrix cell pre-check)
/// complete the 256×256 loop without error — no FontParseException is thrown
/// (Red). After the pre-check is added, the exception fires before the loop.
Uint8List _buildFormat2SubtableOverflowMatrix() {
  const int class1Count = 256;
  const int class2Count = 256;
  const int matrixSize = class1Count * class2Count * 2; // XAdvance only, vf1=4
  final Uint8List bytes = Uint8List(16 + matrixSize);
  final ByteData v = ByteData.sublistView(bytes);
  v.setUint16(0, 2, Endian.big); // posFormat=2
  v.setUint16(2, 0, Endian.big); // coverageOffset=0 (re-uses posFormat bytes)
  v.setUint16(4, 0x0004, Endian.big); // valueFormat1=4 (XAdvance)
  v.setUint16(8, 0, Endian.big); // classDef1Offset=0
  v.setUint16(10, 0, Endian.big); // classDef2Offset=0
  v.setUint16(12, class1Count, Endian.big);
  v.setUint16(14, class2Count, Endian.big);
  // matrix: 131072 zero bytes (all XAdvances = 0)
  return bytes;
}

int _valueRecordSize(int valueFormat) {
  int count = 0;
  for (int bit = 0; bit < 8; bit++) {
    if (valueFormat & (1 << bit) != 0) count++;
  }
  return count * 2;
}

/// Builds a ClassDef table (Format 2) from a glyph→class map.
Uint8List _buildClassDef2(Map<int, int> classDef) {
  if (classDef.isEmpty) {
    final Uint8List b = Uint8List(4);
    ByteData.sublistView(b).setUint16(0, 2, Endian.big);
    return b;
  }
  final List<MapEntry<int, int>> sorted = classDef.entries.toList()
    ..sort(
      (MapEntry<int, int> a, MapEntry<int, int> b) => a.key.compareTo(b.key),
    );
  final List<(int, int, int)> ranges = <(int, int, int)>[];
  int rStart = sorted[0].key;
  int rEnd = sorted[0].key;
  int rCls = sorted[0].value;
  for (int i = 1; i < sorted.length; i++) {
    if (sorted[i].key == rEnd + 1 && sorted[i].value == rCls) {
      rEnd++;
    } else {
      ranges.add((rStart, rEnd, rCls));
      rStart = sorted[i].key;
      rEnd = sorted[i].key;
      rCls = sorted[i].value;
    }
  }
  ranges.add((rStart, rEnd, rCls));

  final Uint8List bytes = Uint8List(4 + ranges.length * 6);
  final ByteData v = ByteData.sublistView(bytes);
  int pos = 0;
  v.setUint16(pos, 2, Endian.big);
  pos += 2;
  v.setUint16(pos, ranges.length, Endian.big);
  pos += 2;
  for (final (int s, int e, int c) in ranges) {
    v.setUint16(pos, s, Endian.big);
    pos += 2;
    v.setUint16(pos, e, Endian.big);
    pos += 2;
    v.setUint16(pos, c, Endian.big);
    pos += 2;
  }
  return bytes;
}

/// Builds a PairPosFormat 2 subtable binary.
///
/// [classDef1] maps left glyph IDs to class1 indices (non-zero only).
/// [classDef2] maps right glyph IDs to class2 indices (non-zero only).
/// [matrix] is row-major: matrix[c1][c2] = xAdvance.
/// [coverage] lists all covered left glyph IDs.
Uint8List _buildFormat2Subtable({
  required Map<int, int> classDef1,
  required Map<int, int> classDef2,
  required List<List<int>> matrix,
  required List<int> coverage,
}) {
  final int class1Count = matrix.length;
  final int class2Count = matrix.isEmpty ? 0 : matrix[0].length;

  final Uint8List cd1Bytes = _buildClassDef2(classDef1);
  final Uint8List cd2Bytes = _buildClassDef2(classDef2);

  // Coverage Format 1
  final Uint8List covBytes = Uint8List(4 + coverage.length * 2);
  final ByteData cv = ByteData.sublistView(covBytes);
  cv.setUint16(0, 1, Endian.big);
  cv.setUint16(2, coverage.length, Endian.big);
  for (int i = 0; i < coverage.length; i++) {
    cv.setUint16(4 + i * 2, coverage[i], Endian.big);
  }

  // Layout (all relative to subtable start):
  // Header:  16 bytes
  // Matrix:  class1Count * class2Count * 2 bytes  (VF1=XAdvance only, VF2=0)
  // Coverage, ClassDef1, ClassDef2 follow
  const int headerSize = 16;
  final int matrixSize = class1Count * class2Count * 2;
  final int coverageRelOff = headerSize + matrixSize;
  final int cd1RelOff = coverageRelOff + covBytes.length;
  final int cd2RelOff = cd1RelOff + cd1Bytes.length;
  final int totalSize = cd2RelOff + cd2Bytes.length;

  final Uint8List bytes = Uint8List(totalSize);
  final ByteData v = ByteData.sublistView(bytes);
  int pos = 0;

  v.setUint16(pos, 2, Endian.big);
  pos += 2; // PosFormat
  v.setUint16(pos, coverageRelOff, Endian.big);
  pos += 2;
  v.setUint16(pos, 0x0004, Endian.big);
  pos += 2; // VF1 = XAdvance
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // VF2
  v.setUint16(pos, cd1RelOff, Endian.big);
  pos += 2;
  v.setUint16(pos, cd2RelOff, Endian.big);
  pos += 2;
  v.setUint16(pos, class1Count, Endian.big);
  pos += 2;
  v.setUint16(pos, class2Count, Endian.big);
  pos += 2;

  for (int c1 = 0; c1 < class1Count; c1++) {
    for (int c2 = 0; c2 < class2Count; c2++) {
      v.setInt16(pos, matrix[c1][c2], Endian.big);
      pos += 2;
    }
  }
  bytes.setRange(pos, pos + covBytes.length, covBytes);
  pos += covBytes.length;
  bytes.setRange(pos, pos + cd1Bytes.length, cd1Bytes);
  pos += cd1Bytes.length;
  bytes.setRange(pos, pos + cd2Bytes.length, cd2Bytes);

  return bytes;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  group('parseGpos PairPosFormat1', () {
    test('returns a Map for a valid PairPosFormat1 GPOS table', () {
      final Uint8List subtable = _buildFormat1Subtable(<(int, int, int)>[
        (1, 2, -80),
      ]);
      final Uint8List gposBytes = _buildGposTable(subtable: subtable);
      final Map<int, int> result = parseGpos(BinaryReader(gposBytes));
      expect(result, isA<Map<int, int>>());
    });

    test('extracts XAdvance for a specific glyph pair', () {
      final Uint8List subtable = _buildFormat1Subtable(<(int, int, int)>[
        (1, 2, -80),
      ]);
      final Uint8List gposBytes = _buildGposTable(subtable: subtable);
      final Map<int, int> result = parseGpos(BinaryReader(gposBytes));
      expect(result[(1 << 16) | 2], equals(-80));
      expect(result.length, equals(1));
    });

    test('extracts multiple pairs across multiple left glyphs', () {
      final Uint8List subtable = _buildFormat1Subtable(<(int, int, int)>[
        (1, 2, -80),
        (1, 3, -40),
        (4, 5, 20),
      ]);
      final Uint8List gposBytes = _buildGposTable(subtable: subtable);
      final Map<int, int> result = parseGpos(BinaryReader(gposBytes));
      expect(result[(1 << 16) | 2], equals(-80));
      expect(result[(1 << 16) | 3], equals(-40));
      expect(result[(4 << 16) | 5], equals(20));
    });

    test('ignores XPlacement and YPlacement fields in ValueRecord', () {
      // ValueFormat1 = 0x0007: XPlacement(0) + YPlacement(0) + XAdvance(-80)
      final Uint8List subtable = _buildFormat1Subtable(<(int, int, int)>[
        (1, 2, -80),
      ], valueFormat1: 0x0007);
      final Uint8List gposBytes = _buildGposTable(subtable: subtable);
      final Map<int, int> result = parseGpos(BinaryReader(gposBytes));
      expect(result[(1 << 16) | 2], equals(-80));
    });
  });

  group('parseGpos PairPosFormat2', () {
    test('extracts non-zero XAdvance from class matrix', () {
      // glyph 10 → class1=1, glyph 20 → class2=1; matrix[1][1] = -50
      final Uint8List subtable = _buildFormat2Subtable(
        classDef1: <int, int>{10: 1},
        classDef2: <int, int>{20: 1},
        matrix: <List<int>>[
          <int>[0, 0], // class1=0 (default): no kern
          <int>[0, -50], // class1=1: glyph10 + class2=1 → -50
        ],
        coverage: <int>[10],
      );
      final Uint8List gposBytes = _buildGposTable(subtable: subtable);
      final Map<int, int> result = parseGpos(BinaryReader(gposBytes));
      expect(result[(10 << 16) | 20], equals(-50));
    });

    test('zero XAdvance entries are not included in the map', () {
      final Uint8List subtable = _buildFormat2Subtable(
        classDef1: <int, int>{10: 1, 11: 2},
        classDef2: <int, int>{20: 1},
        matrix: <List<int>>[
          <int>[0, 0],
          <int>[0, -50],
          <int>[0, 0], // class1=2 has no kern with class2=1
        ],
        coverage: <int>[10, 11],
      );
      final Uint8List gposBytes = _buildGposTable(subtable: subtable);
      final Map<int, int> result = parseGpos(BinaryReader(gposBytes));
      expect(result[(10 << 16) | 20], equals(-50));
      expect(result.containsKey((11 << 16) | 20), isFalse);
    });

    test('multiple class pairs with non-zero kern are all returned', () {
      final Uint8List subtable = _buildFormat2Subtable(
        classDef1: <int, int>{10: 1, 11: 2},
        classDef2: <int, int>{20: 1, 21: 2},
        matrix: <List<int>>[
          <int>[0, 0, 0],
          <int>[0, -50, -30],
          <int>[0, -20, 0],
        ],
        coverage: <int>[10, 11],
      );
      final Uint8List gposBytes = _buildGposTable(subtable: subtable);
      final Map<int, int> result = parseGpos(BinaryReader(gposBytes));
      expect(result[(10 << 16) | 20], equals(-50));
      expect(result[(10 << 16) | 21], equals(-30));
      expect(result[(11 << 16) | 20], equals(-20));
      expect(result.containsKey((11 << 16) | 21), isFalse);
    });

    // --- Class 0 bug regression tests (TDD Red phase) ---

    test('covered glyph not in classDef1 is treated as class1=0', () {
      // glyph 5 is covered but NOT in classDef1 → implicit class1=0
      // classDef2: glyph 20 → class2=1
      // matrix[0][1] = -100: class1=0 + class2=1 kern
      final Uint8List subtable = _buildFormat2Subtable(
        classDef1: <int, int>{}, // no explicit class1 assignments
        classDef2: <int, int>{20: 1},
        matrix: <List<int>>[
          <int>[
            0,
            -100,
          ], // class1=0: covered glyph 5 + class2=1 glyph 20 → -100
        ],
        coverage: <int>[5],
      );
      final Uint8List gposBytes = _buildGposTable(subtable: subtable);
      final Map<int, int> result = parseGpos(BinaryReader(gposBytes));
      expect(result[(5 << 16) | 20], equals(-100));
    });

    test('glyph not in classDef2 is treated as class2=0', () {
      // glyph 5 is class1=1
      // classDef2 only registers glyph 20 as class2=1; glyph 7 is NOT registered → class2=0
      // matrix[1][0] = -80: class1=1 + class2=0 kern
      final Uint8List subtable = _buildFormat2Subtable(
        classDef1: <int, int>{5: 1},
        classDef2: <int, int>{20: 1},
        matrix: <List<int>>[
          <int>[0, 0], // class1=0: no kern
          <int>[-80, 0], // class1=1: class2=0 → -80; class2=1 → 0
        ],
        coverage: <int>[5],
      );
      final Uint8List gposBytes = _buildGposTable(subtable: subtable);
      // numGlyphs=10: glyphs 0–9 exist; glyph 7 is not in classDef2 → class2=0
      final Map<int, int> result = parseGpos(
        BinaryReader(gposBytes),
        numGlyphs: 10,
      );
      expect(result[(5 << 16) | 7], equals(-80));
    });

    test('class [0][0] pair with non-zero XAdvance is included in the map', () {
      // glyph 3 is covered but NOT in classDef1 → class1=0
      // no explicit classDef2 entries → all glyphs are class2=0
      // matrix[0][0] = -50
      final Uint8List subtable = _buildFormat2Subtable(
        classDef1: <int, int>{},
        classDef2: <int, int>{},
        matrix: <List<int>>[
          <int>[-50], // class1=0 + class2=0 → -50
        ],
        coverage: <int>[3],
      );
      final Uint8List gposBytes = _buildGposTable(subtable: subtable);
      // numGlyphs=5: glyphs 0–4 exist, all in class2=0; glyph 3 is covered (class1=0)
      final Map<int, int> result = parseGpos(
        BinaryReader(gposBytes),
        numGlyphs: 5,
      );
      // glyph 3 (class1=0) + glyph 1 (class2=0) should kern at -50
      expect(result[(3 << 16) | 1], equals(-50));
    });

    test(
      'throws FontParseException when generated pair count exceeds maxGposPairs',
      () {
        // 256 covered glyphs (glyphs 1–256), none in classDef1 → all in class1=0.
        // numGlyphs=300, no classDef2 entries → all 300 glyphs in class2=0.
        // matrix[0][0] = -100 (non-zero XAdvance triggers expansion).
        // Total pairs: 256 × 300 = 76800 > maxGposPairs (65535).
        final List<int> coverageGlyphs = List<int>.generate(
          256,
          (int i) => i + 1,
        );
        final Uint8List subtable = _buildFormat2Subtable(
          classDef1: <int, int>{},
          classDef2: <int, int>{},
          matrix: <List<int>>[
            <int>[-100],
          ],
          coverage: coverageGlyphs,
        );
        final Uint8List gposBytes = _buildGposTable(subtable: subtable);
        expect(
          () => parseGpos(BinaryReader(gposBytes), numGlyphs: 300),
          throwsA(isA<FontParseException>()),
        );
      },
    );
  });

  group('parseGpos malformed data', () {
    test('returns empty map when featureListOffset is zero', () {
      // GPOS header with featureListOffset = 0: pre-validation must short-circuit.
      final Uint8List bytes = Uint8List(30);
      final ByteData v = ByteData.sublistView(bytes);
      v.setUint16(0, 1, Endian.big); // majorVersion
      v.setUint16(2, 0, Endian.big); // minorVersion
      v.setUint16(4, 10, Endian.big); // scriptListOffset
      v.setUint16(6, 0, Endian.big); // featureListOffset = 0 (invalid)
      v.setUint16(8, 20, Endian.big); // lookupListOffset
      expect(parseGpos(BinaryReader(bytes)), isEmpty);
    });

    test('returns empty map when lookupListOffset exceeds buffer length', () {
      // featureListOffset=10 is within the 30-byte buffer; lookupListOffset=40 is not.
      final Uint8List bytes = Uint8List(30);
      final ByteData v = ByteData.sublistView(bytes);
      v.setUint16(0, 1, Endian.big);
      v.setUint16(2, 0, Endian.big);
      v.setUint16(4, 10, Endian.big);
      v.setUint16(6, 10, Endian.big); // featureListOffset = 10 (valid)
      v.setUint16(
        8,
        40,
        Endian.big,
      ); // lookupListOffset = 40 > buffer length 30 (invalid)
      expect(parseGpos(BinaryReader(bytes)), isEmpty);
    });

    test('returns empty map when FeatureList is truncated mid-read', () {
      // GPOS header: featureListOffset=10, lookupListOffset=10.
      // At offset 10: featureCount=100 but buffer ends at 12, so feature record reads fail.
      // parseGpos catches the RangeError and returns an empty map.
      final Uint8List bytes = Uint8List(12);
      final ByteData v = ByteData.sublistView(bytes);
      v.setUint16(0, 1, Endian.big);
      v.setUint16(2, 0, Endian.big);
      v.setUint16(4, 10, Endian.big);
      v.setUint16(6, 10, Endian.big); // featureListOffset = 10
      v.setUint16(8, 10, Endian.big); // lookupListOffset = 10
      v.setUint16(10, 100, Endian.big); // featureCount=100, but no data follows
      expect(parseGpos(BinaryReader(bytes)), isEmpty);
    });

    test('returns empty map when LookupList is truncated mid-read', () {
      // FeatureList has a valid kern feature referencing lookup index 0.
      // LookupList claims 5 lookups but the buffer ends after the first offset.
      // parseGpos catches the RangeError and returns an empty map.
      final Uint8List bytes = Uint8List(28);
      final ByteData v = ByteData.sublistView(bytes);
      v.setUint16(0, 1, Endian.big); // majorVersion
      v.setUint16(2, 0, Endian.big); // minorVersion
      v.setUint16(4, 10, Endian.big); // scriptListOffset (ignored)
      v.setUint16(6, 10, Endian.big); // featureListOffset = 10
      v.setUint16(8, 24, Endian.big); // lookupListOffset = 24
      // FeatureList at offset 10:
      v.setUint16(10, 1, Endian.big); // featureCount = 1
      bytes[12] = 0x6B;
      bytes[13] = 0x65;
      bytes[14] = 0x72;
      bytes[15] = 0x6E; // 'kern'
      v.setUint16(
        16,
        8,
        Endian.big,
      ); // featureDataOffset = 8 → absolute 10+8=18
      // Feature data at offset 18:
      v.setUint16(18, 0, Endian.big); // featureParamsOffset
      v.setUint16(20, 1, Endian.big); // lookupIndexCount = 1
      v.setUint16(22, 0, Endian.big); // lookupListIndex[0] = 0
      // LookupList at offset 24 (only 4 bytes remain):
      v.setUint16(
        24,
        5,
        Endian.big,
      ); // lookupCount = 5 (claims 5, but not enough data)
      v.setUint16(
        26,
        4,
        Endian.big,
      ); // lookupRelOffset[0] = 4 (offset 1 of 5 succeeds)
      // Reading offsets 1–4 (positions 28–36) will exceed buffer length 28 → caught.
      expect(parseGpos(BinaryReader(bytes)), isEmpty);
    });

    test('returns empty map when PairPos subtable is truncated mid-read', () {
      // Valid FeatureList and LookupList but the PairPos subtable bytes are cut off
      // immediately after posFormat is read. parseGpos catches the RangeError and
      // returns an empty map.
      final Uint8List bytes = Uint8List(40);
      final ByteData v = ByteData.sublistView(bytes);
      v.setUint16(0, 1, Endian.big); // majorVersion
      v.setUint16(2, 0, Endian.big); // minorVersion
      v.setUint16(4, 10, Endian.big); // scriptListOffset (ignored)
      v.setUint16(6, 10, Endian.big); // featureListOffset = 10
      v.setUint16(8, 26, Endian.big); // lookupListOffset = 26
      // FeatureList at offset 10:
      v.setUint16(10, 1, Endian.big); // featureCount = 1
      bytes[12] = 0x6B;
      bytes[13] = 0x65;
      bytes[14] = 0x72;
      bytes[15] = 0x6E; // 'kern'
      v.setUint16(16, 8, Endian.big); // featureDataOffset = 8 → absolute 18
      v.setUint16(18, 0, Endian.big); // featureParamsOffset
      v.setUint16(20, 1, Endian.big); // lookupIndexCount = 1
      v.setUint16(22, 0, Endian.big); // lookupListIndex[0] = 0
      // Padding bytes 24-25 (scriptList area, zeros).
      // LookupList at offset 26:
      v.setUint16(26, 1, Endian.big); // lookupCount = 1
      v.setUint16(
        28,
        4,
        Endian.big,
      ); // lookupRelOffset[0] = 4 → lookup at 26+4=30
      // Lookup at offset 30:
      v.setUint16(30, 2, Endian.big); // lookupType = 2 (PairPos)
      v.setUint16(32, 0, Endian.big); // lookupFlag
      v.setUint16(34, 1, Endian.big); // subTableCount = 1
      v.setUint16(
        36,
        8,
        Endian.big,
      ); // subtableRelOffset[0] = 8 → subtable at 30+8=38
      // PairPos subtable at offset 38 (only posFormat, then truncated):
      v.setUint16(38, 1, Endian.big); // posFormat = 1
      // Buffer ends at 40; reading coverageOffset at position 40 → caught.
      expect(parseGpos(BinaryReader(bytes)), isEmpty);
    });

    test('returns empty map when GPOS header is too short (fuzz reproducer)', () {
      // Reproducer: 3-byte buffer → readUint16 at position 4 throws RangeError.
      // parseGpos must catch it and return an empty map (gpos-resilient-parse spec).
      expect(
        parseGpos(BinaryReader(Uint8List.fromList(<int>[0x00, 0x01, 0x00]))),
        isEmpty,
      );
    });

    test('returns empty map for empty buffer', () {
      expect(parseGpos(BinaryReader(Uint8List(0))), isEmpty);
    });
  });

  group('parseGpos security limits', () {
    test(
      'throws FontParseException when Coverage Format 2 expansion exceeds maxCoverageGlyphs',
      () {
        // Build a PairPosFormat 1 subtable whose Coverage table is Format 2.
        // Two ranges: 0..65534 (65535 entries) + 65535..65535 (1 entry) = 65536
        // total, which exceeds maxCoverageGlyphs (65535).
        // PairSetCount = 0 so no pair data is needed; the exception fires during
        // coverage expansion before any pair sets are accessed.
        final Uint8List subtable = Uint8List(26);
        final ByteData v = ByteData.sublistView(subtable);
        v.setUint16(0, 1, Endian.big); // PosFormat = 1
        v.setUint16(2, 10, Endian.big); // CoverageOffset (relative to subtable)
        v.setUint16(4, 0x0004, Endian.big); // ValueFormat1 = XAdvance
        v.setUint16(6, 0, Endian.big); // ValueFormat2
        v.setUint16(8, 0, Endian.big); // PairSetCount = 0
        // Coverage Format 2 at offset 10
        v.setUint16(10, 2, Endian.big); // CoverageFormat = 2
        v.setUint16(12, 2, Endian.big); // RangeCount = 2
        // Range 1: start=0, end=65534 → 65535 entries
        v.setUint16(14, 0, Endian.big);
        v.setUint16(16, 65534, Endian.big);
        v.setUint16(18, 0, Endian.big); // startCoverageIndex
        // Range 2: start=65535, end=65535 → 1 more entry → total = 65536
        v.setUint16(20, 65535, Endian.big);
        v.setUint16(22, 65535, Endian.big);
        v.setUint16(24, 65535, Endian.big); // startCoverageIndex

        final Uint8List gposBytes = _buildGposTable(subtable: subtable);
        expect(
          () => parseGpos(BinaryReader(gposBytes)),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test(
      'throws FontParseException when Format 1 pair count exceeds maxGposPairs',
      () {
        // 256 left glyphs all pointing to one shared PairSet of 256 pairs.
        // Total pairs counted = 256×256 = 65536 > maxGposPairs (65535).
        // All PairSetOffsets are identical and small enough to fit in uint16.
        const int numLeft = 256;
        const int numRight = 256;
        const int headerSize = 10 + numLeft * 2; // 522
        const int coverageRelOff = headerSize; // 522
        const int coverageSize = 4 + numLeft * 2; // 516
        const int pairSetRelOff = headerSize + coverageSize; // 1038
        const int pairSetSize = 2 + numRight * 4; // 1026
        const int totalSubtableSize = pairSetRelOff + pairSetSize; // 2064

        final Uint8List subtable = Uint8List(totalSubtableSize);
        final ByteData v = ByteData.sublistView(subtable);
        int pos = 0;

        v.setUint16(pos, 1, Endian.big);
        pos += 2; // PosFormat = 1
        v.setUint16(pos, coverageRelOff, Endian.big);
        pos += 2; // CoverageOffset
        v.setUint16(pos, 0x0004, Endian.big);
        pos += 2; // ValueFormat1 (XAdvance only)
        v.setUint16(pos, 0, Endian.big);
        pos += 2; // ValueFormat2
        v.setUint16(pos, numLeft, Endian.big);
        pos += 2; // PairSetCount
        for (int i = 0; i < numLeft; i++) {
          v.setUint16(pos, pairSetRelOff, Endian.big);
          pos += 2; // all 256 left glyphs share one PairSet
        }

        // Coverage Format 1: glyph IDs 1..numLeft
        v.setUint16(pos, 1, Endian.big);
        pos += 2;
        v.setUint16(pos, numLeft, Endian.big);
        pos += 2;
        for (int g = 1; g <= numLeft; g++) {
          v.setUint16(pos, g, Endian.big);
          pos += 2;
        }

        // Single shared PairSet: numRight pairs with non-zero xAdvance
        v.setUint16(pos, numRight, Endian.big);
        pos += 2;
        for (int r = 1; r <= numRight; r++) {
          v.setUint16(pos, r, Endian.big);
          pos += 2;
          v.setInt16(pos, -10, Endian.big);
          pos += 2;
        }

        final Uint8List gposBytes = _buildGposTable(subtable: subtable);
        expect(
          () => parseGpos(BinaryReader(gposBytes)),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test('throws FontParseException when all-zero-xAdvance Format 1 pairs '
        'exceed maxGposPairs (H1: zero-value pair DoS)', () {
      // Identical shape to the previous test, but every pair has xAdvance=0.
      // A version that only counts non-zero xAdvance pairs would never
      // increment the counter here and silently iterate 256×256 = 65536
      // pairs (and, with crafted pairSetCount/pairValueCount near 65535,
      // up to ~4.3 billion in the worst case) without ever throwing.
      const int numLeft = 256;
      const int numRight = 256;
      const int headerSize = 10 + numLeft * 2;
      const int coverageRelOff = headerSize;
      const int coverageSize = 4 + numLeft * 2;
      const int pairSetRelOff = headerSize + coverageSize;
      const int pairSetSize = 2 + numRight * 4;
      const int totalSubtableSize = pairSetRelOff + pairSetSize;

      final Uint8List subtable = Uint8List(totalSubtableSize);
      final ByteData v = ByteData.sublistView(subtable);
      int pos = 0;

      v.setUint16(pos, 1, Endian.big);
      pos += 2; // PosFormat = 1
      v.setUint16(pos, coverageRelOff, Endian.big);
      pos += 2; // CoverageOffset
      v.setUint16(pos, 0x0004, Endian.big);
      pos += 2; // ValueFormat1 (XAdvance only)
      v.setUint16(pos, 0, Endian.big);
      pos += 2; // ValueFormat2
      v.setUint16(pos, numLeft, Endian.big);
      pos += 2; // PairSetCount
      for (int i = 0; i < numLeft; i++) {
        v.setUint16(pos, pairSetRelOff, Endian.big);
        pos += 2; // all 256 left glyphs share one PairSet
      }

      // Coverage Format 1: glyph IDs 1..numLeft
      v.setUint16(pos, 1, Endian.big);
      pos += 2;
      v.setUint16(pos, numLeft, Endian.big);
      pos += 2;
      for (int g = 1; g <= numLeft; g++) {
        v.setUint16(pos, g, Endian.big);
        pos += 2;
      }

      // Single shared PairSet: numRight pairs, all with xAdvance=0.
      v.setUint16(pos, numRight, Endian.big);
      pos += 2;
      for (int r = 1; r <= numRight; r++) {
        v.setUint16(pos, r, Endian.big);
        pos += 2;
        v.setInt16(pos, 0, Endian.big); // xAdvance = 0
        pos += 2;
      }

      final Uint8List gposBytes = _buildGposTable(subtable: subtable);
      expect(
        () => parseGpos(BinaryReader(gposBytes)),
        throwsA(isA<FontParseException>()),
      );
    });
  });

  group('parseGpos Format 2 matrix guards', () {
    test(
      'cellSize=0 subtable with maximum class counts completes in under 100ms',
      () {
        // When valueFormat1=0 and valueFormat2=0, each value record is 0 bytes
        // wide. Without an early return the nested loop spins class1Count ×
        // class2Count times consuming no bytes. With class1Count=class2Count=65535
        // that is ~4 billion no-op iterations — a CPU-exhaustion DoS. The early
        // return must fire before the loop to keep parsing under 100ms.
        //
        // Note: Dart's async timeout cannot interrupt a synchronous loop, so
        // this test asserts elapsed time via Stopwatch. In Red state the loop
        // runs to completion (~20+ seconds) and the elapsed assertion fails.
        // After the cellSize==0 early return is added the test completes in
        // microseconds.
        final Uint8List subtable = _buildFormat2SubtableZeroValueFormat(
          class1Count: 65535,
          class2Count: 65535,
        );
        final Uint8List gposBytes = _buildGposTable(subtable: subtable);
        final Stopwatch sw = Stopwatch()..start();
        final Map<int, int> result = parseGpos(
          BinaryReader(gposBytes),
          numGlyphs: 0,
        );
        sw.stop();
        expect(result, isEmpty);
        expect(sw.elapsed.inMilliseconds, lessThan(100));
      },
      timeout: const Timeout(Duration(minutes: 1)),
    );

    test(
      'class1Count × class2Count > maxGposMatrixCells throws FontParseException',
      () {
        // 256 × 256 = 65536 > ResourceLimits.maxGposMatrixCells (65535).
        // Without the pre-check the loop completes with an empty result
        // (no exception). After the pre-check is added the exception is thrown.
        final Uint8List subtable = _buildFormat2SubtableOverflowMatrix();
        final Uint8List gposBytes = _buildGposTable(subtable: subtable);
        expect(
          () => parseGpos(BinaryReader(gposBytes), numGlyphs: 0),
          throwsA(isA<FontParseException>()),
        );
      },
    );
  });

  group('parseGpos edge cases', () {
    test('returns empty map when kern feature is absent', () {
      final Uint8List subtable = _buildFormat1Subtable(<(int, int, int)>[
        (1, 2, -80),
      ]);
      // Use 'liga' tag instead of 'kern'
      final Uint8List gposBytes = _buildGposTable(
        subtable: subtable,
        featureTag: 'liga',
      );
      final Map<int, int> result = parseGpos(BinaryReader(gposBytes));
      expect(result, isEmpty);
    });

    test('skips non-PairPos lookup without throwing', () {
      // Lookup type 1 (SinglePos) instead of type 2: should be skipped.
      final Uint8List gposBytes = _buildGposTable(
        subtable: Uint8List(4), // placeholder, never parsed
        lookupType: 1,
      );
      expect(() => parseGpos(BinaryReader(gposBytes)), returnsNormally);
      final Map<int, int> result = parseGpos(BinaryReader(gposBytes));
      expect(result, isEmpty);
    });
  });

  group('Security: GPOS FeatureList kern lookup-index reference limit', () {
    test('featureCount × lookupIndexCount exceeding maxGposFeatureLookupRefs '
        'throws FontParseException', () {
      // 300 'kern' features, all sharing one FeatureTable that declares 300
      // lookup-index entries. Cumulative refs = 300 × 300 = 90 000 >
      // maxGposFeatureLookupRefs (65535). All features share the same
      // FeatureTable offset, so the binary stays small regardless of
      // featureCount — only the iteration cost scales (mirrors the crafted
      // font that took ~1.9s to parse for a ~157KB input before this fix).
      const int featureCount = 300;
      const int lookupIndexCount = 300;
      expect(
        featureCount * lookupIndexCount,
        greaterThan(ResourceLimits.maxGposFeatureLookupRefs),
      );
      const int headerSize = 10;
      const int scriptListOffset = headerSize;
      const int featureListOffset = scriptListOffset + 2;
      const int featureListSize = 2 + featureCount * 6;
      const int featureTableOffset = featureListOffset + featureListSize;
      const int featureTableSize = 4 + lookupIndexCount * 2;
      const int lookupListOffset = featureTableOffset + featureTableSize;
      const int totalSize = lookupListOffset + 2;

      final Uint8List bytes = Uint8List(totalSize);
      final ByteData v = ByteData.sublistView(bytes);

      v.setUint16(0, 1, Endian.big); // majorVersion
      v.setUint16(2, 0, Endian.big); // minorVersion
      v.setUint16(4, scriptListOffset, Endian.big);
      v.setUint16(6, featureListOffset, Endian.big);
      v.setUint16(8, lookupListOffset, Endian.big);

      v.setUint16(scriptListOffset, 0, Endian.big); // ScriptList: 0 scripts

      v.setUint16(featureListOffset, featureCount, Endian.big);
      for (int i = 0; i < featureCount; i++) {
        final int recordOffset = featureListOffset + 2 + i * 6;
        bytes[recordOffset] = 0x6b; // 'k'
        bytes[recordOffset + 1] = 0x65; // 'e'
        bytes[recordOffset + 2] = 0x72; // 'r'
        bytes[recordOffset + 3] = 0x6e; // 'n'
        v.setUint16(
          recordOffset + 4,
          featureTableOffset - featureListOffset,
          Endian.big,
        );
      }

      v.setUint16(featureTableOffset, 0, Endian.big); // featureParamsOffset
      v.setUint16(
        featureTableOffset + 2,
        lookupIndexCount,
        Endian.big,
      ); // lookupIndexCount
      // lookupIndex entries left as zero — only the iteration count matters.

      v.setUint16(lookupListOffset, 0, Endian.big); // lookupCount = 0

      expect(
        () => parseGpos(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });

    test(
      'featureCount × lookupIndexCount within the limit parses normally',
      () {
        // 10 × 10 = 100 references, far below maxGposFeatureLookupRefs.
        const int featureCount = 10;
        const int lookupIndexCount = 10;
        const int headerSize = 10;
        const int scriptListOffset = headerSize;
        const int featureListOffset = scriptListOffset + 2;
        const int featureListSize = 2 + featureCount * 6;
        const int featureTableOffset = featureListOffset + featureListSize;
        const int featureTableSize = 4 + lookupIndexCount * 2;
        const int lookupListOffset = featureTableOffset + featureTableSize;
        const int totalSize = lookupListOffset + 2;

        final Uint8List bytes = Uint8List(totalSize);
        final ByteData v = ByteData.sublistView(bytes);

        v.setUint16(0, 1, Endian.big);
        v.setUint16(2, 0, Endian.big);
        v.setUint16(4, scriptListOffset, Endian.big);
        v.setUint16(6, featureListOffset, Endian.big);
        v.setUint16(8, lookupListOffset, Endian.big);

        v.setUint16(scriptListOffset, 0, Endian.big);

        v.setUint16(featureListOffset, featureCount, Endian.big);
        for (int i = 0; i < featureCount; i++) {
          final int recordOffset = featureListOffset + 2 + i * 6;
          bytes[recordOffset] = 0x6b;
          bytes[recordOffset + 1] = 0x65;
          bytes[recordOffset + 2] = 0x72;
          bytes[recordOffset + 3] = 0x6e;
          v.setUint16(
            recordOffset + 4,
            featureTableOffset - featureListOffset,
            Endian.big,
          );
        }

        v.setUint16(featureTableOffset, 0, Endian.big);
        v.setUint16(featureTableOffset + 2, lookupIndexCount, Endian.big);

        v.setUint16(lookupListOffset, 0, Endian.big);

        expect(() => parseGpos(BinaryReader(bytes)), returnsNormally);
      },
    );
  });
}
