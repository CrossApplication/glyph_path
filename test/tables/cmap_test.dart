import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/font_header.dart';
import 'package:glyph_path/src/tables/cmap.dart';

/// Writes a minimal cmap format 4 header into [bytes] at offset 0.
void _writeCmapFormat4Header(
  ByteData v, {
  required int length,
  required int segCountX2,
}) {
  v.setUint16(0, 4, Endian.big); // format = 4
  v.setUint16(2, length, Endian.big); // length
  v.setUint16(4, 0, Endian.big); // language
  v.setUint16(6, segCountX2, Endian.big); // segCountX2
  v.setUint16(8, 0, Endian.big); // searchRange
  v.setUint16(10, 0, Endian.big); // entrySelector
  v.setUint16(12, 0, Endian.big); // rangeShift
}

void main() {
  group('cmap format 4: segCountX2 even-ness check', () {
    test('odd segCountX2 (0x0009) throws FontParseException', () {
      // segCountX2 = 9 is odd → structurally invalid; must reject before array reads.
      final Uint8List bytes = Uint8List(24);
      _writeCmapFormat4Header(
        ByteData.sublistView(bytes),
        length: 24,
        segCountX2: 9, // odd → invalid
      );
      expect(
        () => parseCmapFormat4(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });
  });

  group('cmap format 4: minimum-length check', () {
    test('length < 16 + 8 * segCount throws FontParseException', () {
      // segCountX2 = 20 → segCount = 10, minLength = 16 + 80 = 96.
      // length = 32 → far below minimum; must reject before any array read.
      final Uint8List bytes = Uint8List(32);
      _writeCmapFormat4Header(
        ByteData.sublistView(bytes),
        length: 32,
        segCountX2: 20, // segCount = 10, minLength = 96
      );
      expect(
        () => parseCmapFormat4(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });

    test('length == 16 + 8 * segCount (no glyphIdArray) parses normally', () {
      // segCount = 1, minLength = 16 + 8 = 24.
      // Single terminator segment: startCode = endCode = 0xFFFF.
      // No glyphIdArray bytes follow the four segment arrays.
      final Uint8List bytes = Uint8List(24);
      final ByteData v = ByteData.sublistView(bytes);
      _writeCmapFormat4Header(v, length: 24, segCountX2: 2); // segCount = 1
      v.setUint16(14, 0xFFFF, Endian.big); // endCode[0]
      v.setUint16(16, 0, Endian.big); // reservedPad
      v.setUint16(18, 0xFFFF, Endian.big); // startCode[0]
      v.setInt16(20, 1, Endian.big); // idDelta[0]
      v.setUint16(22, 0, Endian.big); // idRangeOffset[0]
      expect(() => parseCmapFormat4(BinaryReader(bytes)), returnsNormally);
    });
  });

  group('cmap format 4: length even-ness check', () {
    test('odd length (25) throws FontParseException', () {
      // segCount = 1 → minLength = 24; length = 25 passes min-length but is odd.
      // Without the even guard, the parser silently truncates glyphIdArray.
      final Uint8List bytes = Uint8List(25);
      final ByteData v = ByteData.sublistView(bytes);
      _writeCmapFormat4Header(v, length: 25, segCountX2: 2);
      v.setUint16(14, 0xFFFF, Endian.big); // endCode[0]
      v.setUint16(16, 0, Endian.big); // reservedPad
      v.setUint16(18, 0xFFFF, Endian.big); // startCode[0]
      v.setInt16(20, 1, Endian.big); // idDelta[0]
      v.setUint16(22, 0, Endian.big); // idRangeOffset[0]
      expect(
        () => parseCmapFormat4(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });
  });

  group('cmap format 4: glyphIdArrayByteLen even-ness check', () {
    test('odd glyphIdArrayByteLen (3) throws FontParseException', () {
      // segCount = 1 → glyphIdArrayBase = 24; length = 27 → byteLen = 3 (odd).
      // Without the even guard, ~/2 silently drops the last byte.
      final Uint8List bytes = Uint8List(28);
      final ByteData v = ByteData.sublistView(bytes);
      _writeCmapFormat4Header(v, length: 27, segCountX2: 2);
      v.setUint16(14, 0xFFFF, Endian.big); // endCode[0]
      v.setUint16(16, 0, Endian.big); // reservedPad
      v.setUint16(18, 0xFFFF, Endian.big); // startCode[0]
      v.setInt16(20, 1, Endian.big); // idDelta[0]
      v.setUint16(22, 0, Endian.big); // idRangeOffset[0]
      expect(
        () => parseCmapFormat4(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });
  });

  group('cmap format 4: truncated header preflight', () {
    test('4-byte buffer (< 14) throws FontParseException, not RangeError', () {
      // Only 4 bytes: format field fits but fixed header is 14 bytes total.
      // Without the preflight guard the parser throws RangeError from BinaryReader.
      final Uint8List bytes = Uint8List(4);
      ByteData.sublistView(bytes).setUint16(0, 4, Endian.big); // format = 4
      expect(
        () => parseCmapFormat4(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });

    test('exactly 14-byte buffer passes the preflight guard', () {
      // 14 bytes satisfies reader.length - base >= 14.
      // The length field (bytes 2-3) is set to 14, which will then fail the
      // segCount check — but that is a later guard, not the preflight.
      final Uint8List bytes = Uint8List(14);
      final ByteData v = ByteData.sublistView(bytes);
      v.setUint16(0, 4, Endian.big); // format = 4
      v.setUint16(2, 14, Endian.big); // length = 14
      // language = 0 (default), segCountX2 = 0 → segCount = 0 → minLength = 16
      // length 14 < minLength 16 → FontParseException from length check (not preflight)
      expect(
        () => parseCmapFormat4(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });
  });

  group('cmap format 12: buffer-bounds check', () {
    test('length 9999 exceeds 16-byte buffer: throws FontParseException', () {
      // numGroups == 0, length == 9999, buffer is only 16 bytes.
      // base + length (0 + 9999) > reader.length (16) → must throw before reading groups.
      final Uint8List bytes = Uint8List(16);
      final ByteData v = ByteData.sublistView(bytes);
      v.setUint16(0, 12, Endian.big); // format = 12
      v.setUint16(2, 0, Endian.big); // reserved
      v.setUint32(4, 9999, Endian.big); // length far exceeds buffer
      v.setUint32(8, 0, Endian.big); // language = 0
      v.setUint32(12, 0, Endian.big); // numGroups = 0
      expect(
        () => parseCmapFormat12(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });

    test(
      'base + length == reader.length: returns empty map without throwing',
      () {
        // base == 0, length == 16, reader.length == 16 → exact boundary must pass.
        final Uint8List bytes = Uint8List(16);
        final ByteData v = ByteData.sublistView(bytes);
        v.setUint16(0, 12, Endian.big); // format = 12
        v.setUint16(2, 0, Endian.big); // reserved
        v.setUint32(
          4,
          16,
          Endian.big,
        ); // length == reader.length (exact boundary)
        v.setUint32(8, 0, Endian.big); // language = 0
        v.setUint32(12, 0, Endian.big); // numGroups = 0
        final Map<int, int> result = parseCmapFormat12(BinaryReader(bytes));
        expect(result, isEmpty);
      },
    );
  });

  group('cmap format 12: truncated header preflight', () {
    test('6-byte buffer (< 16) throws FontParseException, not RangeError', () {
      // Only 6 bytes: format + reserved fit but fixed header is 16 bytes total.
      // Without the preflight guard the parser throws RangeError reading length (uint32).
      final Uint8List bytes = Uint8List(6);
      ByteData.sublistView(bytes).setUint16(0, 12, Endian.big); // format = 12
      expect(
        () => parseCmapFormat12(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });

    test('exactly 16-byte buffer passes the preflight guard', () {
      // 16 bytes satisfies reader.length - base >= 16.
      // numGroups = 0 → minLength = 16; length field = 16 → passes all checks.
      final Uint8List bytes = Uint8List(16);
      final ByteData v = ByteData.sublistView(bytes);
      v.setUint16(0, 12, Endian.big); // format = 12
      v.setUint16(2, 0, Endian.big); // reserved
      v.setUint32(4, 16, Endian.big); // length = 16
      v.setUint32(8, 0, Endian.big); // language = 0
      v.setUint32(12, 0, Endian.big); // numGroups = 0
      expect(() => parseCmapFormat12(BinaryReader(bytes)), returnsNormally);
    });
  });
}
