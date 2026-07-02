import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/font_header.dart';
import 'package:glyph_path/src/tables/maxp.dart';

BinaryReader _makeReader(List<int> bytes) =>
    BinaryReader(Uint8List.fromList(bytes));

void main() {
  group('parseMaxp', () {
    test('parses version 0.5 table and returns correct numGlyphs', () {
      // version 0x00005000, numGlyphs = 512 (0x0200)
      final BinaryReader reader = _makeReader(<int>[
        0x00,
        0x00,
        0x50,
        0x00,
        0x02,
        0x00,
      ]);
      final MaxpTable result = parseMaxp(reader);
      expect(result.numGlyphs, equals(512));
    });

    test('parses version 1.0 table and returns correct numGlyphs', () {
      // version 0x00010000, numGlyphs = 3 — pad to 32 bytes
      final List<int> bytes = List<int>.filled(32, 0);
      bytes[0] = 0x00;
      bytes[1] = 0x01;
      bytes[2] = 0x00;
      bytes[3] = 0x00;
      bytes[4] = 0x00;
      bytes[5] = 0x03;
      final BinaryReader reader = _makeReader(bytes);
      final MaxpTable result = parseMaxp(reader);
      expect(result.numGlyphs, equals(3));
    });

    test('throws FontParseException for unknown version 0xFFFFFFFF', () {
      // version 0xFFFFFFFF (undefined), numGlyphs = 1
      final BinaryReader reader = _makeReader(<int>[
        0xFF,
        0xFF,
        0xFF,
        0xFF,
        0x00,
        0x01,
      ]);
      expect(() => parseMaxp(reader), throwsA(isA<FontParseException>()));
    });

    test('throws FontParseException for numGlyphs = 0', () {
      final BinaryReader reader = _makeReader(<int>[
        0x00,
        0x00,
        0x50,
        0x00,
        0x00,
        0x00,
      ]);
      expect(() => parseMaxp(reader), throwsA(isA<FontParseException>()));
    });
  });
}
