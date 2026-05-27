import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/font_header.dart';
import 'package:glyph_path/src/tables/hmtx.dart';

void main() {
  group('parseHmtx numberOfHMetrics bounds', () {
    test(
      'throws FontParseException when numberOfHMetrics exceeds numGlyphs',
      () {
        // numberOfHMetrics = 5 > numGlyphs = 3: malformed font data.
        final BinaryReader reader = BinaryReader(Uint8List(100));
        expect(
          () => parseHmtx(reader, numberOfHMetrics: 5, numGlyphs: 3),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test(
      'throws FontParseException when numberOfHMetrics far exceeds numGlyphs',
      () {
        final BinaryReader reader = BinaryReader(Uint8List(1000));
        expect(
          () => parseHmtx(reader, numberOfHMetrics: 1000, numGlyphs: 2),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test('parses successfully when numberOfHMetrics equals numGlyphs', () {
      // numberOfHMetrics = numGlyphs = 3: boundary value, no trailing LSBs.
      // requiredBytes = 3 * 4 = 12
      final Uint8List bytes = Uint8List(12);
      final ByteData view = ByteData.sublistView(bytes);
      view.setUint16(0, 100, Endian.big); // advance 0
      view.setInt16(2, 1, Endian.big); // lsb 0
      view.setUint16(4, 200, Endian.big); // advance 1
      view.setInt16(6, 2, Endian.big); // lsb 1
      view.setUint16(8, 300, Endian.big); // advance 2
      view.setInt16(10, 3, Endian.big); // lsb 2

      final BinaryReader reader = BinaryReader(bytes);
      final HmtxTable hmtx = parseHmtx(
        reader,
        numberOfHMetrics: 3,
        numGlyphs: 3,
      );
      expect(hmtx.advanceWidths, equals(<int>[100, 200, 300]));
      expect(hmtx.leftSideBearings, equals(<int>[1, 2, 3]));
    });
  });
}
