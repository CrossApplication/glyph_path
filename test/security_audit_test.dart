import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/tables/cmap.dart';
import 'package:glyph_path/src/tables/cff.dart';
import 'package:glyph_path/src/tables/kern.dart';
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
}
