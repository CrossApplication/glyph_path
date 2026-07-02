/// Tests for hmtx parser pre-bounds validation.
///
/// Verifies that `parseHmtx()` throws `FontParseException` (not `RangeError`)
/// when the buffer is too short to hold the required metrics, when
/// `numberOfHMetrics` is non-positive, and that the exception's `offset`
/// field points to the reader's start position.
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/font_header.dart';
import 'package:glyph_path/src/tables/hmtx.dart';

void main() {
  group('parseHmtx bounds validation', () {
    test(
      'throws FontParseException when buffer is shorter than required bytes',
      () {
        // numberOfHMetrics = 2, numGlyphs = 3
        //   requiredBytes = 2 * 4 + (3 - 2) * 2 = 10
        // Provide only 7 bytes.
        final BinaryReader reader = BinaryReader(Uint8List(7));
        expect(
          () => parseHmtx(reader, numberOfHMetrics: 2, numGlyphs: 3),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test('thrown FontParseException has offset pointing to reader start', () {
      // Start the reader at position 0 over a parent buffer of 7 bytes,
      // then verify the exception's `offset` reflects that base position.
      final BinaryReader reader = BinaryReader(Uint8List(7));
      try {
        parseHmtx(reader, numberOfHMetrics: 2, numGlyphs: 3);
        fail('expected FontParseException');
      } on FontParseException catch (e) {
        expect(e.offset, equals(0));
      }
    });

    test(
      'thrown FontParseException.offset reflects nonzero starting position',
      () {
        // Move the cursor before invoking parseHmtx; the reported offset should
        // match `reader.position` at entry.
        final BinaryReader reader = BinaryReader(Uint8List(10));
        reader.seek(3);
        try {
          parseHmtx(reader, numberOfHMetrics: 2, numGlyphs: 3);
          fail('expected FontParseException');
        } on FontParseException catch (e) {
          expect(e.offset, equals(3));
        }
      },
    );

    test('throws FontParseException when numberOfHMetrics is 0', () {
      // numberOfHMetrics = 0 is invalid per OpenType spec.
      final BinaryReader reader = BinaryReader(Uint8List(10));
      expect(
        () => parseHmtx(reader, numberOfHMetrics: 0, numGlyphs: 3),
        throwsA(isA<FontParseException>()),
      );
    });

    test('throws FontParseException when numberOfHMetrics is negative', () {
      final BinaryReader reader = BinaryReader(Uint8List(10));
      expect(
        () => parseHmtx(reader, numberOfHMetrics: -1, numGlyphs: 3),
        throwsA(isA<FontParseException>()),
      );
    });

    test('parses successfully when buffer is exactly the required length', () {
      // numberOfHMetrics = 2, numGlyphs = 3, requiredBytes = 10.
      // Build a buffer with deterministic values to assert parser output.
      final Uint8List bytes = Uint8List(10);
      final ByteData view = ByteData.sublistView(bytes);
      // long metric 0: advance=500, lsb=10
      view.setUint16(0, 500, Endian.big);
      view.setInt16(2, 10, Endian.big);
      // long metric 1: advance=600, lsb=20
      view.setUint16(4, 600, Endian.big);
      view.setInt16(6, 20, Endian.big);
      // glyph 2 lsb only: 30 (advance reuses last = 600)
      view.setInt16(8, 30, Endian.big);

      final BinaryReader reader = BinaryReader(bytes);
      final HmtxTable hmtx = parseHmtx(
        reader,
        numberOfHMetrics: 2,
        numGlyphs: 3,
      );
      expect(hmtx.advanceWidths, equals(<int>[500, 600, 600]));
      expect(hmtx.leftSideBearings, equals(<int>[10, 20, 30]));
    });
  });
}
