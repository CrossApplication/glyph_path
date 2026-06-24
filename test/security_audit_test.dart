import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/tables/cmap.dart';
import 'package:glyph_path/src/tables/cff.dart';
import 'package:glyph_path/src/tables/gpos.dart';
import 'package:glyph_path/src/tables/kern.dart';
import 'package:glyph_path/src/tables/os2.dart';
import 'package:glyph_path/src/font_header.dart';
import 'package:glyph_path/src/resource_limits.dart';

// ---------------------------------------------------------------------------
// cmap format 12 builder
// ---------------------------------------------------------------------------

/// Builds a cmap format 12 subtable with a single group mapping
/// [startCode]..[endCode] → glyphId 1, 2, …
///
/// The entire subtable is self-contained in the returned [Uint8List].
Uint8List _buildFormat12Subtable(int startCode, int endCode) {
  const int numGroups = 1;
  const int length = 16 + 12 * numGroups;
  final Uint8List b = Uint8List(length);
  final ByteData v = ByteData.sublistView(b);
  int p = 0;
  v.setUint16(p, 12, Endian.big);
  p += 2; // format
  v.setUint16(p, 0, Endian.big);
  p += 2; // reserved
  v.setUint32(p, length, Endian.big);
  p += 4; // length
  v.setUint32(p, 0, Endian.big);
  p += 4; // language
  v.setUint32(p, numGroups, Endian.big);
  p += 4; // numGroups
  v.setUint32(p, startCode, Endian.big);
  p += 4;
  v.setUint32(p, endCode, Endian.big);
  p += 4;
  v.setUint32(p, 1, Endian.big);
  p += 4; // startGlyphId = 1
  return b;
}

// ---------------------------------------------------------------------------
// kern builder helpers (reusable)
// ---------------------------------------------------------------------------

/// Builds a minimal kern table binary with a single format-0 subtable.
///
/// [nPairs] is written as-is; [bufferNPairs] controls how many pair entries
/// actually appear in the buffer (independent of the declared [nPairs]).
Uint8List _buildKernTable({required int nPairs, required int bufferNPairs}) {
  final int subtableBodyBytes = 8 + bufferNPairs * 6;
  final int subtableLength = 6 + subtableBodyBytes; // header(6) + body
  final int totalBytes = 4 + subtableLength;
  final Uint8List b = Uint8List(totalBytes);
  final ByteData v = ByteData.sublistView(b);
  // Table header
  v.setUint16(0, 0, Endian.big); // version
  v.setUint16(2, 1, Endian.big); // nTables=1
  // Subtable header
  v.setUint16(4, 0, Endian.big); // subtable version
  v.setUint16(6, subtableLength, Endian.big); // length
  v.setUint16(8, 0x0001, Endian.big); // coverage (format 0, horizontal)
  // Format-0 body
  v.setUint16(10, nPairs, Endian.big); // nPairs (possibly inflated)
  v.setUint16(12, 0, Endian.big); // searchRange
  v.setUint16(14, 0, Endian.big); // entrySelector
  v.setUint16(16, 0, Endian.big); // rangeShift
  // Write bufferNPairs valid pairs (left=1, right=2, value=10)
  for (int i = 0; i < bufferNPairs; i++) {
    final int base = 18 + i * 6;
    v.setUint16(base, 1, Endian.big);
    v.setUint16(base + 2, 2, Endian.big);
    v.setInt16(base + 4, 10, Endian.big);
  }
  return b;
}

// Max pairs that fit within one format-0 subtable: floor((65535 - 14) / 6).
const int _maxPairsPerSubtable = 10920;

/// Builds a kern table binary with 7 format-0 subtables of [_maxPairsPerSubtable]
/// pairs each (total = 76440), which exceeds [ResourceLimits.maxKernPairs] (65535).
///
/// All pairs use the same (left=1, right=2, value=10) entry so that no large
/// intermediate Dart [List] is allocated — bytes are written directly.
Uint8List _buildMultiSubtableKernTableForSecurity() {
  const int nSubtables = 7;
  const int subtableLength =
      14 + _maxPairsPerSubtable * 6; // 65534 bytes, fits Uint16
  const int totalBytes = 4 + nSubtables * subtableLength;

  final Uint8List b = Uint8List(totalBytes);
  final ByteData v = ByteData.sublistView(b);
  int pos = 0;

  v.setUint16(pos, 0, Endian.big);
  pos += 2; // version
  v.setUint16(pos, nSubtables, Endian.big);
  pos += 2; // nTables

  for (int s = 0; s < nSubtables; s++) {
    v.setUint16(pos, 0, Endian.big);
    pos += 2; // subtable version
    v.setUint16(pos, subtableLength, Endian.big);
    pos += 2; // length
    v.setUint16(pos, 0x0001, Endian.big);
    pos += 2; // coverage (format 0, horizontal)
    v.setUint16(pos, _maxPairsPerSubtable, Endian.big);
    pos += 2; // nPairs
    v.setUint16(pos, 0, Endian.big);
    pos += 2; // searchRange
    v.setUint16(pos, 0, Endian.big);
    pos += 2; // entrySelector
    v.setUint16(pos, 0, Endian.big);
    pos += 2; // rangeShift
    for (int i = 0; i < _maxPairsPerSubtable; i++) {
      v.setUint16(pos, 1, Endian.big);
      pos += 2; // left
      v.setUint16(pos, 2, Endian.big);
      pos += 2; // right
      v.setInt16(pos, 10, Endian.big);
      pos += 2; // value
    }
  }

  return b;
}

// ---------------------------------------------------------------------------
// GPOS table builder helpers (for ClassDef security tests)
// ---------------------------------------------------------------------------

/// Wraps a pre-built subtable in a minimal GPOS table with a kern feature.
Uint8List _buildGposTable({required Uint8List subtable, int lookupType = 2}) {
  const int scriptListOff = 10;
  const int featureListOff = 12;
  const int featureDataOff = 20;
  const int lookupListOff = 26;
  const int lookupOff = 30;
  const int subtableOff = 38;
  final int totalSize = subtableOff + subtable.length;

  final Uint8List bytes = Uint8List(totalSize);
  final ByteData v = ByteData.sublistView(bytes);

  v.setUint16(0, 1, Endian.big);
  v.setUint16(2, 0, Endian.big);
  v.setUint16(4, scriptListOff, Endian.big);
  v.setUint16(6, featureListOff, Endian.big);
  v.setUint16(8, lookupListOff, Endian.big);
  v.setUint16(scriptListOff, 0, Endian.big);
  v.setUint16(featureListOff, 1, Endian.big);
  bytes[featureListOff + 2] = 0x6B; // 'k'
  bytes[featureListOff + 3] = 0x65; // 'e'
  bytes[featureListOff + 4] = 0x72; // 'r'
  bytes[featureListOff + 5] = 0x6E; // 'n'
  v.setUint16(featureListOff + 6, featureDataOff - featureListOff, Endian.big);
  v.setUint16(featureDataOff, 0, Endian.big);
  v.setUint16(featureDataOff + 2, 1, Endian.big);
  v.setUint16(featureDataOff + 4, 0, Endian.big);
  v.setUint16(lookupListOff, 1, Endian.big);
  v.setUint16(lookupListOff + 2, lookupOff - lookupListOff, Endian.big);
  v.setUint16(lookupOff, lookupType, Endian.big);
  v.setUint16(lookupOff + 2, 0, Endian.big);
  v.setUint16(lookupOff + 4, 1, Endian.big);
  v.setUint16(lookupOff + 6, subtableOff - lookupOff, Endian.big);
  bytes.setRange(subtableOff, subtableOff + subtable.length, subtable);
  return bytes;
}

/// Builds a GPOS table whose PairPosFormat2 classDef2 has 1 range covering
/// glyphs 0..65535 (65536 entries > maxClassDefEntries=65535).
Uint8List _buildGposWithEvilClassDef() {
  // Evil ClassDef Format 2: 1 range (start=0, end=65535, class=1) → 65536 entries
  final Uint8List evilClassDef = Uint8List(10);
  final ByteData ecd = ByteData.sublistView(evilClassDef);
  ecd.setUint16(0, 2, Endian.big); // format=2
  ecd.setUint16(2, 1, Endian.big); // rangeCount=1
  ecd.setUint16(4, 0, Endian.big); // start=0
  ecd.setUint16(6, 65535, Endian.big); // end=65535
  ecd.setUint16(8, 1, Endian.big); // class=1

  // Coverage Format 1: 1 glyph (glyph 0)
  final Uint8List coverage = Uint8List(6);
  final ByteData cov = ByteData.sublistView(coverage);
  cov.setUint16(0, 1, Endian.big);
  cov.setUint16(2, 1, Endian.big);
  cov.setUint16(4, 0, Endian.big);

  // ClassDef1 Format 2: empty (0 ranges)
  final Uint8List classDef1 = Uint8List(4);
  ByteData.sublistView(classDef1).setUint16(0, 2, Endian.big);

  // PairPosFormat2 subtable layout
  const int class1Count = 1;
  const int class2Count = 2;
  const int headerSize = 16;
  const int matrixSize = class1Count * class2Count * 2;
  const int coverageRelOff = headerSize + matrixSize;
  final int cd1RelOff = coverageRelOff + coverage.length;
  final int cd2RelOff = cd1RelOff + classDef1.length;
  final int subtableSize = cd2RelOff + evilClassDef.length;

  final Uint8List subtable = Uint8List(subtableSize);
  final ByteData sv = ByteData.sublistView(subtable);
  int pos = 0;
  sv.setUint16(pos, 2, Endian.big);
  pos += 2;
  sv.setUint16(pos, coverageRelOff, Endian.big);
  pos += 2;
  sv.setUint16(pos, 0x0004, Endian.big);
  pos += 2;
  sv.setUint16(pos, 0, Endian.big);
  pos += 2;
  sv.setUint16(pos, cd1RelOff, Endian.big);
  pos += 2;
  sv.setUint16(pos, cd2RelOff, Endian.big);
  pos += 2;
  sv.setUint16(pos, class1Count, Endian.big);
  pos += 2;
  sv.setUint16(pos, class2Count, Endian.big);
  pos += 2;
  sv.setInt16(pos, 0, Endian.big);
  pos += 2;
  sv.setInt16(pos, 0, Endian.big);
  pos += 2;
  subtable.setRange(pos, pos + coverage.length, coverage);
  pos += coverage.length;
  subtable.setRange(pos, pos + classDef1.length, classDef1);
  pos += classDef1.length;
  subtable.setRange(pos, pos + evilClassDef.length, evilClassDef);

  return _buildGposTable(subtable: subtable);
}

// ---------------------------------------------------------------------------

void main() {
  group('Security: cmap format 12 entry count limit', () {
    test(
      '[Red→Green] throws FontParseException when map entries exceed maxGlyphs',
      () {
        // endCharCode = 0x20000 (131072) → 131073 entries, far above maxGlyphs (65535).
        final Uint8List sub = _buildFormat12Subtable(0, 0x20000);
        final BinaryReader r = BinaryReader(sub);
        expect(
          () => parseCmapFormat12(r),
          throwsA(isA<FontParseException>()),
          reason:
              'parseCmapFormat12 must reject a range that would create more '
              'than ResourceLimits.maxGlyphs (${ResourceLimits.maxGlyphs}) entries',
        );
      },
    );

    test('normal range parses successfully', () {
      // A modest range of 100 code points should parse without error.
      final Uint8List sub = _buildFormat12Subtable(0x0041, 0x00A4); // A..¤
      final BinaryReader r = BinaryReader(sub);
      final Map<int, int> result = parseCmapFormat12(r);
      expect(result.length, isPositive);
      expect(result.length, lessThanOrEqualTo(ResourceLimits.maxGlyphs));
    });
  });

  group('Security: CFF charstring bounds', () {
    test(
      '[Red→Green] truncated shortint (byte 28) throws FontParseException',
      () {
        // Byte 28 signals a 3-byte shortint encoding. With only 1 byte, the
        // interpreter reads cs[1] and cs[2] out of bounds.
        expect(
          () => interpretCharstring(<int>[28], 1.0, 0.0),
          throwsA(isA<FontParseException>()),
          reason:
              'Truncated shortint charstring must throw FontParseException, '
              'not RangeError',
        );
      },
    );

    test(
      '[Red→Green] truncated 2-byte number (byte 247) throws FontParseException',
      () {
        // Bytes 247-250 encode 2-byte numbers. With only 1 byte, cs[i+1] is OOB.
        expect(
          () => interpretCharstring(<int>[247], 1.0, 0.0),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test(
      '[Red→Green] truncated fixed-point (byte 255) throws FontParseException',
      () {
        // Byte 255 encodes a 5-byte 16.16 fixed-point. With only 1 byte, OOB.
        expect(
          () => interpretCharstring(<int>[255], 1.0, 0.0),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test('valid endchar-only charstring parses without error', () {
      // Byte 0x0E is endchar. Should parse cleanly.
      expect(() => interpretCharstring(<int>[0x0E], 1.0, 0.0), returnsNormally);
    });
  });

  group('Security: kern pair count limit', () {
    test(
      'nPairs=0xFFFF with insufficient buffer throws FontParseException',
      () {
        // nPairs=65535 but the buffer only has space for 0 pairs.
        // Existing bounds check must reject this.
        final Uint8List b = _buildKernTable(nPairs: 0xFFFF, bufferNPairs: 0);
        final BinaryReader r = BinaryReader(b);
        expect(
          () => parseKern(r),
          throwsA(isA<FontParseException>()),
          reason:
              'Kern table claiming 65535 pairs with no buffer space must '
              'throw FontParseException',
        );
      },
    );

    test('kern table with 10 pairs within limit parses successfully', () {
      final Uint8List b = _buildKernTable(nPairs: 10, bufferNPairs: 10);
      final BinaryReader r = BinaryReader(b);
      expect(() => parseKern(r), returnsNormally);
    });

    test(
      'kern multi-subtable fixture exceeding maxKernPairs throws FontParseException',
      () {
        // 7 subtables × 10920 pairs = 76440 total — exceeds maxKernPairs (65535).
        // The guard in parseKern fires when parsedPairCount reaches 65535.
        final Uint8List b = _buildMultiSubtableKernTableForSecurity();
        final BinaryReader r = BinaryReader(b);
        expect(
          () => parseKern(r),
          throwsA(isA<FontParseException>()),
          reason:
              'Cumulative pair count exceeding ResourceLimits.maxKernPairs '
              '(${ResourceLimits.maxKernPairs}) must throw FontParseException',
        );
      },
    );
  });

  group('Security: CFF subroutine recursion depth limit', () {
    test(
      '[Red→Green] infinite self-referencing local subroutine throws FontParseException',
      () {
        // Byte 32 pushes -107 (= 0 - bias, where bias=107 for 1 subroutine).
        // Opcode 10 is callsubr. Together [32, 10] forms a self-calling charstring.
        final List<int> selfRef = <int>[32, 10];
        expect(
          () => interpretCharstring(
            <int>[32, 10],
            1.0,
            0.0,
            localSubrs: <List<int>>[selfRef],
          ),
          throwsA(isA<FontParseException>()),
          reason:
              'Infinite local subroutine recursion must throw FontParseException, '
              'not StackOverflowError',
        );
      },
    );

    test('subroutine call within depth limit completes normally', () {
      // A charstring that calls a subroutine returning endchar.
      // Subroutine 0: [0x0B] = return
      // Charstring: [32, 10, 0x0E] = callsubr index 0, then endchar
      final List<int> returnSubr = <int>[0x0B]; // opcode: return
      expect(
        () => interpretCharstring(
          <int>[32, 10, 0x0E],
          1.0,
          0.0,
          localSubrs: <List<int>>[returnSubr],
        ),
        returnsNormally,
      );
    });
  });

  group('Security: CFF charstring stack depth limit', () {
    test(
      '[Red→Green] pushing more than maxCffStackDepth values throws FontParseException',
      () {
        // Byte 32 pushes value -107. Repeating it (maxCffStackDepth + 1) times
        // exceeds ResourceLimits.maxCffStackDepth (513).
        final List<int> overflowStack = List<int>.filled(
          ResourceLimits.maxCffStackDepth + 1,
          32,
        );
        expect(
          () => interpretCharstring(overflowStack, 1.0, 0.0),
          throwsA(isA<FontParseException>()),
          reason:
              'Stack depth exceeding maxCffStackDepth must throw FontParseException',
        );
      },
    );

    test('pushing exactly maxCffStackDepth values does not throw', () {
      // maxCffStackDepth pushes followed by endchar should succeed.
      final List<int> atLimit = <int>[
        ...List<int>.filled(ResourceLimits.maxCffStackDepth, 32),
        0x0E, // endchar
      ];
      expect(() => interpretCharstring(atLimit, 1.0, 0.0), returnsNormally);
    });
  });

  group('Security: OS/2 table boundary cases', () {
    test('0-byte OS/2 table returns null (non-fatal)', () {
      final BinaryReader r = BinaryReader(Uint8List(0));
      expect(parseOs2(r), isNull);
    });

    test('73-byte OS/2 table (one byte short) returns null (non-fatal)', () {
      final BinaryReader r = BinaryReader(Uint8List(73));
      expect(parseOs2(r), isNull);
    });

    test('74-byte table with extreme signed values parses without error', () {
      final Uint8List b = Uint8List(74);
      final ByteData v = ByteData.sublistView(b);
      v.setUint16(62, 0xFFFF, Endian.big); // fsSelection = all bits set
      v.setInt16(68, 32767, Endian.big); // sTypoAscender = INT16_MAX
      v.setInt16(70, -32768, Endian.big); // sTypoDescender = INT16_MIN
      v.setInt16(72, 32767, Endian.big); // sTypoLineGap = INT16_MAX
      final Os2Metrics? metrics = parseOs2(BinaryReader(b));
      expect(metrics, isNotNull);
      expect(metrics!.sTypoAscender, equals(32767));
      expect(metrics.sTypoDescender, equals(-32768));
      expect(metrics.sTypoLineGap, equals(32767));
      expect(metrics.useTypoMetrics, isTrue);
    });

    test('exactly 74-byte table parses successfully', () {
      final Uint8List b = Uint8List(74);
      final ByteData v = ByteData.sublistView(b);
      v.setUint16(62, 0x80, Endian.big); // USE_TYPO_METRICS
      v.setInt16(68, 800, Endian.big);
      v.setInt16(70, -200, Endian.big);
      v.setInt16(72, 0, Endian.big);
      final Os2Metrics? metrics = parseOs2(BinaryReader(b));
      expect(metrics, isNotNull);
      expect(metrics!.useTypoMetrics, isTrue);
      expect(metrics.sTypoAscender, equals(800));
      expect(metrics.sTypoDescender, equals(-200));
    });
  });

  group('Security: GPOS ClassDef Format 2 expansion limit', () {
    test(
      '[Red→Green] ClassDef with range covering 65536 glyphs throws FontParseException',
      () {
        final Uint8List gposBytes = _buildGposWithEvilClassDef();
        expect(
          () => parseGpos(BinaryReader(gposBytes)),
          throwsA(isA<FontParseException>()),
          reason:
              'ClassDef Format 2 expanding >maxClassDefEntries glyphs must '
              'throw FontParseException',
        );
      },
    );

    test('ClassDef within entry limit parses normally', () {
      // A small ClassDef2 with 2 glyphs should parse without error.
      // This is covered by the existing PairPosFormat2 tests; here we just
      // verify the guard does not fire for benign data.
      final Uint8List subtable = Uint8List(50);
      // Build a minimal Format2 subtable with empty classDefs (no ranges).
      // posFormat=2, all offsets self-contained, class1Count=1, class2Count=1
      // with zero XAdvance so nothing interesting happens.
      final ByteData sv = ByteData.sublistView(subtable);
      // Coverage: Format 1, 0 glyphs (at offset 20)
      // ClassDef1: Format 2, 0 ranges (at offset 24)
      // ClassDef2: Format 2, 0 ranges (at offset 28)
      // Matrix: 1×1×2 = 2 bytes at offset 16 (xAdv=0)
      sv.setUint16(0, 2, Endian.big); // posFormat
      sv.setUint16(2, 20, Endian.big); // coverageOffset
      sv.setUint16(4, 0x0004, Endian.big); // VF1
      sv.setUint16(6, 0, Endian.big); // VF2
      sv.setUint16(8, 24, Endian.big); // classDef1Offset
      sv.setUint16(10, 28, Endian.big); // classDef2Offset
      sv.setUint16(12, 1, Endian.big); // class1Count
      sv.setUint16(14, 1, Endian.big); // class2Count
      sv.setInt16(16, 0, Endian.big); // matrix[0][0]=0
      sv.setUint16(20, 1, Endian.big); // coverage format=1
      sv.setUint16(22, 0, Endian.big); // glyphCount=0
      sv.setUint16(24, 2, Endian.big); // classDef1 format=2
      sv.setUint16(26, 0, Endian.big); // rangeCount=0
      sv.setUint16(28, 2, Endian.big); // classDef2 format=2
      sv.setUint16(30, 0, Endian.big); // rangeCount=0

      final Uint8List gposBytes = _buildGposTable(subtable: subtable);
      expect(() => parseGpos(BinaryReader(gposBytes)), returnsNormally);
    });
  });
}
