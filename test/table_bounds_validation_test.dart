import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/glyph_path.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/tables/head.dart';
import 'package:glyph_path/src/tables/hhea.dart';
import 'package:glyph_path/src/tables/maxp.dart';
import 'package:glyph_path/src/tables/cmap.dart';
import 'package:glyph_path/src/tables/kern.dart';

/// Builds a kern table binary: 4-byte table header + one subtable.
///
/// [subtableLength] is the value written into the subtable's own length field.
/// [format]        is the high byte of the coverage field (0 = format 0).
/// [coverageFlags] is the low byte of the coverage field (default 0x01 = horizontal).
/// [nPairs]        is the nPairs value written into format-0 body (ignored for other formats).
/// [bufferSize]    is the total allocation. Must be large enough for the header and at least
///                 the subtable header (10 bytes). Defaults to 4 + subtableLength.
Uint8List _buildKernRaw({
  required int subtableLength,
  required int format,
  int coverageFlags = 0x01,
  int nPairs = 0,
  int? bufferSize,
}) {
  final int total = bufferSize ?? (4 + subtableLength);
  final Uint8List bytes = Uint8List(total);
  final ByteData v = ByteData.sublistView(bytes);
  // Table header (4 bytes)
  v.setUint16(0, 0, Endian.big); // version
  v.setUint16(2, 1, Endian.big); // nTables = 1
  // Subtable header (6 bytes at pos 4)
  v.setUint16(4, 0, Endian.big); // subtable version
  v.setUint16(6, subtableLength, Endian.big); // length
  v.setUint16(8, (format << 8) | coverageFlags, Endian.big); // coverage
  // Format-0 body (if buffer allows)
  if (total > 10) {
    v.setUint16(10, nPairs, Endian.big); // nPairs
  }
  return bytes;
}

void main() {
  group('head: minimum-size bounds check', () {
    test('truncated table (30 bytes) throws FontParseException', () {
      // head requires 54 bytes; 30 bytes < 54 → must reject before any read.
      final BinaryReader reader = BinaryReader(Uint8List(30));
      expect(() => parseHead(reader), throwsA(isA<FontParseException>()));
    });

    test(
      'table at exactly 53 bytes (one byte short) throws FontParseException',
      () {
        final BinaryReader reader = BinaryReader(Uint8List(53));
        expect(() => parseHead(reader), throwsA(isA<FontParseException>()));
      },
    );

    test('table at exactly 54 bytes parses without error', () {
      // Provide a valid-length head table so the happy path still works.
      final Uint8List bytes = Uint8List(54);
      final ByteData view = ByteData.sublistView(bytes);
      view.setUint32(12, 0x5F0F3CF5, Endian.big); // magicNumber
      view.setUint16(18, 2048, Endian.big); // unitsPerEm
      view.setInt16(50, 0, Endian.big); // indexToLocFormat
      final BinaryReader reader = BinaryReader(bytes);
      expect(() => parseHead(reader), returnsNormally);
    });
  });

  group('hhea: minimum-size bounds check', () {
    test('truncated table (20 bytes) throws FontParseException', () {
      // hhea requires 36 bytes; 20 bytes < 36 → must reject.
      final BinaryReader reader = BinaryReader(Uint8List(20));
      expect(() => parseHhea(reader), throwsA(isA<FontParseException>()));
    });

    test(
      'table at exactly 35 bytes (one byte short) throws FontParseException',
      () {
        final BinaryReader reader = BinaryReader(Uint8List(35));
        expect(() => parseHhea(reader), throwsA(isA<FontParseException>()));
      },
    );

    test('table at exactly 36 bytes parses without error', () {
      final Uint8List bytes = Uint8List(36);
      final ByteData view = ByteData.sublistView(bytes);
      view.setUint16(34, 500, Endian.big); // numberOfHMetrics
      final BinaryReader reader = BinaryReader(bytes);
      expect(() => parseHhea(reader), returnsNormally);
    });
  });

  group('maxp: minimum-size bounds check', () {
    test('table shorter than 6 bytes throws FontParseException', () {
      // Any version needs at least 6 bytes (version 4 + numGlyphs 2).
      final BinaryReader reader = BinaryReader(Uint8List(4));
      expect(() => parseMaxp(reader), throwsA(isA<FontParseException>()));
    });

    test('table at exactly 5 bytes throws FontParseException', () {
      final BinaryReader reader = BinaryReader(Uint8List(5));
      expect(() => parseMaxp(reader), throwsA(isA<FontParseException>()));
    });

    test('v1.0 table shorter than 32 bytes throws FontParseException', () {
      // Version field declares v1.0 (0x00010000) but only 20 bytes provided.
      final Uint8List bytes = Uint8List(20);
      final ByteData view = ByteData.sublistView(bytes);
      view.setUint32(0, 0x00010000, Endian.big); // v1.0
      view.setUint16(
        4,
        100,
        Endian.big,
      ); // numGlyphs (would be valid if table big enough)
      final BinaryReader reader = BinaryReader(bytes);
      expect(() => parseMaxp(reader), throwsA(isA<FontParseException>()));
    });

    test('v0.5 table at exactly 6 bytes parses without error', () {
      final Uint8List bytes = Uint8List(6);
      final ByteData view = ByteData.sublistView(bytes);
      view.setUint32(0, 0x00005000, Endian.big); // v0.5
      view.setUint16(4, 1, Endian.big); // numGlyphs = 1
      final BinaryReader reader = BinaryReader(bytes);
      expect(() => parseMaxp(reader), returnsNormally);
    });
  });

  group('cmap format 4: format field and length bounds check', () {
    test('format != 4 throws FontParseException (not ArgumentError)', () {
      // Build a 10-byte buffer with format = 2.
      // Before fix: ArgumentError is thrown, which is NOT FontParseException.
      final Uint8List bytes = Uint8List(10);
      final ByteData view = ByteData.sublistView(bytes);
      view.setUint16(0, 2, Endian.big); // format = 2
      final BinaryReader reader = BinaryReader(bytes);
      expect(
        () => parseCmapFormat4(reader),
        throwsA(isA<FontParseException>()),
      );
    });

    test('format != 4 does not throw ArgumentError', () {
      final Uint8List bytes = Uint8List(10);
      final ByteData view = ByteData.sublistView(bytes);
      view.setUint16(0, 6, Endian.big); // format = 6
      final BinaryReader reader = BinaryReader(bytes);
      expect(
        () => parseCmapFormat4(reader),
        isNot(throwsA(isA<ArgumentError>())),
      );
    });

    test('length field exceeds buffer size throws FontParseException', () {
      // format=4, length=999 but buffer is only 10 bytes.
      // base + length (0 + 999) > reader.length (10) → FontParseException.
      final Uint8List bytes = Uint8List(10);
      final ByteData view = ByteData.sublistView(bytes);
      view.setUint16(0, 4, Endian.big); // format = 4
      view.setUint16(
        2,
        999,
        Endian.big,
      ); // length = 999 (vastly exceeds buffer)
      final BinaryReader reader = BinaryReader(bytes);
      expect(
        () => parseCmapFormat4(reader),
        throwsA(isA<FontParseException>()),
      );
    });

    test('valid format 4 subtable with correct length parses normally', () {
      // Single segment: start=0xFFFF, end=0xFFFF, delta=1, rangeOffset=0 (terminator only).
      // Minimal valid format 4 header: format(2)+length(2)+language(2)+segCountX2(2)+
      //   searchRange(2)+entrySelector(2)+rangeShift(2) = 14 bytes header,
      //   then arrays: endCode[1](2)+pad(2)+startCode[1](2)+idDelta[1](2)+idRangeOffset[1](2) = 10 bytes.
      // Total = 24 bytes.
      final Uint8List bytes = Uint8List(24);
      final ByteData view = ByteData.sublistView(bytes);
      view.setUint16(0, 4, Endian.big); // format
      view.setUint16(2, 24, Endian.big); // length = 24 (fits in buffer)
      view.setUint16(6, 2, Endian.big); // segCountX2 = 2 (1 segment)
      view.setUint16(14, 0xFFFF, Endian.big); // endCode[0] = 0xFFFF
      view.setUint16(16, 0, Endian.big); // reservedPad
      view.setUint16(18, 0xFFFF, Endian.big); // startCode[0] = 0xFFFF
      view.setInt16(20, 1, Endian.big); // idDelta[0] = 1
      view.setUint16(22, 0, Endian.big); // idRangeOffset[0] = 0
      final BinaryReader reader = BinaryReader(bytes);
      expect(() => parseCmapFormat4(reader), returnsNormally);
    });
  });

  group('kern: subtable length bounds check', () {
    test('subtable length exceeds buffer throws FontParseException', () {
      // Table header (4 bytes) + subtable header where length=500 but buffer is 20 bytes.
      // subtableStart(4) + length(500) = 504 > reader.length(20).
      // Use an unknown format (1) so format-0 processing is not triggered.
      final Uint8List bytes = _buildKernRaw(
        subtableLength: 500,
        format:
            1, // unknown → skips format-0 body; reaches seek() which would RangeError
        bufferSize: 20,
      );
      expect(
        () => parseKern(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });

    test('format 0 subtable with length < 14 throws FontParseException', () {
      // Format 0 minimum = 6-byte subtable header + 8-byte format-0 header = 14 bytes.
      // length=10 < 14 → FontParseException must be thrown before reading nPairs.
      final Uint8List bytes = _buildKernRaw(
        subtableLength: 10,
        format: 0,
        bufferSize: 14, // 4 table header + 10 subtable
      );
      expect(
        () => parseKern(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });

    test(
      'format 0 nPairs too large for subtable length throws FontParseException',
      () {
        // subtable length = 20; after header (14 bytes), space for pairs = 6 bytes → 1 pair max.
        // nPairs = 100 → needs 14 + 100*6 = 614 bytes, but length is only 20.
        final Uint8List bytes = _buildKernRaw(
          subtableLength: 20,
          format: 0,
          nPairs: 100,
          bufferSize: 24, // 4 table header + 20 subtable
        );
        expect(
          () => parseKern(BinaryReader(bytes)),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test('valid format 0 kern table with zero pairs returns empty map', () {
      // length=14 (minimum for format 0 with 0 pairs), nPairs=0 → must succeed.
      final Uint8List bytes = _buildKernRaw(
        subtableLength: 14,
        format: 0,
        nPairs: 0,
        bufferSize: 18, // 4 + 14
      );
      // Add the 4 bytes for entrySelector and rangeShift (they are after nPairs).
      // _buildKernRaw allocates 18 bytes total, which is enough for the 14-byte subtable.
      final ByteData view = ByteData.sublistView(bytes);
      // pos 10 = nPairs (already 0)
      // pos 12 = searchRange = 0
      // pos 14 = entrySelector = 0
      // pos 16 = rangeShift = 0
      view.setUint16(10, 0, Endian.big); // nPairs
      view.setUint16(12, 0, Endian.big); // searchRange
      view.setUint16(14, 0, Endian.big); // entrySelector
      view.setUint16(16, 0, Endian.big); // rangeShift
      final Map<int, int> result = parseKern(BinaryReader(bytes));
      expect(result, isEmpty);
    });
  });

  group('cmap format 12: numGroups upper-bound guard', () {
    // Build a structurally valid format 12 with [numGroups] single-code-point
    // groups. All existing checks (minLength, buffer bounds, span) pass;
    // only the new maxCmapGroups guard should reject it.
    Uint8List _buildFormat12WithGroups(int numGroups) {
      final int bufSize = 16 + 12 * numGroups;
      final Uint8List bytes = Uint8List(bufSize);
      final ByteData v = ByteData.sublistView(bytes);
      v.setUint16(0, 12, Endian.big); // format
      v.setUint16(2, 0, Endian.big); // reserved
      v.setUint32(4, bufSize, Endian.big); // length
      v.setUint32(8, 0, Endian.big); // language
      v.setUint32(12, numGroups, Endian.big);
      for (int i = 0; i < numGroups; i++) {
        final int base = 16 + i * 12;
        v.setUint32(base, i + 1, Endian.big); // startCharCode
        v.setUint32(base + 4, i + 1, Endian.big); // endCharCode (single point)
        v.setUint32(base + 8, i + 1, Endian.big); // startGlyphID
      }
      return bytes;
    }

    test('numGroups=10001 (> maxCmapGroups) throws FontParseException', () {
      // Without the guard, this parses successfully (all existing checks pass).
      // With the guard (numGroups > 10000), it must throw FontParseException.
      final Uint8List bytes = _buildFormat12WithGroups(10001);
      expect(
        () => parseCmapFormat12(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });

    test('numGroups=10000 (== maxCmapGroups) parses successfully', () {
      final Uint8List bytes = _buildFormat12WithGroups(10000);
      expect(() => parseCmapFormat12(BinaryReader(bytes)), returnsNormally);
    });
  });

  group('cmap format 4: non-terminal 0xFFFF sentinel handling', () {
    // Build a format 4 with a 0xFFFF segment in the middle (not the last).
    // Segment layout (segCount=3):
    //   [0] start=0x0041 end=0x005A (A-Z, 26 code points)
    //   [1] start=0xFFFF end=0xFFFF (sentinel in the middle – spec violation)
    //   [2] start=0x0000 end=0xFFFE (65535 code points – beyond the BMP)
    //
    // With continue (current): totalIterations = 26 + 65535 = 65561 > 65536 → throws
    // With break   (fix)     : totalIterations = 26                           → no throw
    Uint8List _buildFormat4NonTerminalSentinel() {
      const int segCount = 3;
      // header(14) + endCodes(6) + pad(2) + startCodes(6) + deltas(6) + rangeOffsets(6) = 40
      final Uint8List bytes = Uint8List(40);
      final ByteData v = ByteData.sublistView(bytes);
      v.setUint16(0, 4, Endian.big); // format
      v.setUint16(2, 40, Endian.big); // length
      v.setUint16(4, 0, Endian.big); // language
      v.setUint16(6, segCount * 2, Endian.big); // segCountX2
      // searchRange / entrySelector / rangeShift left as 0
      // endCodes at offset 14
      v.setUint16(14, 0x005A, Endian.big); // seg[0] end
      v.setUint16(16, 0xFFFF, Endian.big); // seg[1] end
      v.setUint16(18, 0xFFFE, Endian.big); // seg[2] end
      v.setUint16(20, 0, Endian.big); // reservedPad
      // startCodes at offset 22
      v.setUint16(22, 0x0041, Endian.big); // seg[0] start = 'A'
      v.setUint16(24, 0xFFFF, Endian.big); // seg[1] start = sentinel
      v.setUint16(26, 0x0000, Endian.big); // seg[2] start (after sentinel)
      // idDeltas at offset 28 (all 1)
      v.setInt16(28, 1, Endian.big);
      v.setInt16(30, 1, Endian.big);
      v.setInt16(32, 1, Endian.big);
      // idRangeOffsets at offset 34 (all 0)
      v.setUint16(34, 0, Endian.big);
      v.setUint16(36, 0, Endian.big);
      v.setUint16(38, 0, Endian.big);
      return bytes;
    }

    test(
      'non-terminal 0xFFFF: iteration count stops at sentinel (returnsNormally)',
      () {
        // With break, only seg[0] (26 iters) is counted; seg[2] is ignored.
        // With continue (current code), 26 + 65535 = 65561 > maxCmapIterations → throws.
        final Uint8List bytes = _buildFormat4NonTerminalSentinel();
        expect(() => parseCmapFormat4(BinaryReader(bytes)), returnsNormally);
      },
    );
  });
}
