import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/font_header.dart';
import 'package:glyph_path/src/tables/hhea.dart';

// hhea table layout (36 bytes):
//   0: version(4), 4: ascender(2), 6: descender(2), 8: lineGap(2),
//  10: advanceWidthMax(2), 12: minLeftSideBearing(2), 14: minRightSideBearing(2),
//  16: xMaxExtent(2), 18: caretSlopeRise(2), 20: caretSlopeRun(2),
//  22: caretOffset(2), 24: reserved*4(8), 32: metricDataFormat(2),
//  34: numberOfHMetrics(2)
Uint8List _buildHhea({
  int ascender = 800,
  int descender = -200,
  int lineGap = 0,
  int numberOfHMetrics = 1,
}) {
  final Uint8List b = Uint8List(36);
  final ByteData v = ByteData.sublistView(b);
  v.setUint32(0, 0x00010000, Endian.big);
  v.setInt16(4, ascender, Endian.big);
  v.setInt16(6, descender, Endian.big);
  v.setInt16(8, lineGap, Endian.big);
  v.setUint16(34, numberOfHMetrics, Endian.big);
  return b;
}

void main() {
  group('parseHhea', () {
    test('parses a well-formed table and extracts all four fields', () {
      final BinaryReader reader = BinaryReader(
        _buildHhea(
          ascender: 800,
          descender: -200,
          lineGap: 90,
          numberOfHMetrics: 5,
        ),
      );
      final HheaTable result = parseHhea(reader);
      expect(result.ascender, equals(800));
      expect(result.descender, equals(-200));
      expect(result.lineGap, equals(90));
      expect(result.numberOfHMetrics, equals(5));
    });

    test('descender is preserved as a negative value', () {
      final BinaryReader reader = BinaryReader(_buildHhea(descender: -432));
      expect(parseHhea(reader).descender, equals(-432));
    });

    test('numberOfHMetrics = 0 parses without throwing (validated by hmtx, '
        'not hhea)', () {
      final BinaryReader reader = BinaryReader(_buildHhea(numberOfHMetrics: 0));
      expect(parseHhea(reader).numberOfHMetrics, equals(0));
    });

    test('numberOfHMetrics = 65535 (uint16 max) parses without throwing', () {
      final BinaryReader reader = BinaryReader(
        _buildHhea(numberOfHMetrics: 0xFFFF),
      );
      expect(parseHhea(reader).numberOfHMetrics, equals(0xFFFF));
    });

    test('advances the reader position past the 36-byte table', () {
      final BinaryReader reader = BinaryReader(_buildHhea());
      parseHhea(reader);
      expect(reader.position, equals(36));
    });

    test('throws FontParseException for a table one byte short (35 bytes)', () {
      final Uint8List full = _buildHhea();
      final BinaryReader reader = BinaryReader(full.sublist(0, 35));
      expect(() => parseHhea(reader), throwsA(isA<FontParseException>()));
    });

    test('parses successfully at exactly the 36-byte minimum', () {
      final BinaryReader reader = BinaryReader(_buildHhea());
      expect(() => parseHhea(reader), returnsNormally);
    });

    test('reads fields relative to the reader\'s current position, not '
        'absolute offset 0', () {
      // Prepend 10 bytes of unrelated data before the hhea table to confirm
      // parseHhea uses `base = reader.position`, not a hardcoded start.
      final Uint8List prefix = Uint8List(10);
      final Uint8List hhea = _buildHhea(ascender: 700, numberOfHMetrics: 3);
      final Uint8List combined = Uint8List.fromList(<int>[...prefix, ...hhea]);
      final BinaryReader reader = BinaryReader(combined);
      reader.seek(10);
      final HheaTable result = parseHhea(reader);
      expect(result.ascender, equals(700));
      expect(result.numberOfHMetrics, equals(3));
    });
  });
}
