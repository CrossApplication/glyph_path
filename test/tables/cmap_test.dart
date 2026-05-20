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
}
