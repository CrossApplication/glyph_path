/// Tests for glyf resource limit validation.
///
/// Verifies that `parseGlyph()` throws `FontParseException` when
/// `numberOfContours` or `numPoints` exceeds the limits defined in
/// `ResourceLimits`.
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/font_header.dart';
import 'package:glyph_path/src/tables/glyf.dart';

void main() {
  group('glyf resource limit validation', () {
    test(
      'throws FontParseException when numberOfContours exceeds maxContoursPerGlyph',
      () {
        // numberOfContours = 257 > ResourceLimits.maxContoursPerGlyph (256)
        final Uint8List bytes = Uint8List(10);
        ByteData.sublistView(bytes).setInt16(0, 257, Endian.big);
        final BinaryReader reader = BinaryReader(bytes);
        expect(() => parseGlyph(reader), throwsA(isA<FontParseException>()));
      },
    );

    test(
      'throws FontParseException when numPoints exceeds maxPointsPerGlyph',
      () {
        // numberOfContours = 1, endPtsOfContours[0] = 32768
        // → numPoints = 32769 > ResourceLimits.maxPointsPerGlyph (32768)
        final Uint8List bytes = Uint8List(12);
        final ByteData bd = ByteData.sublistView(bytes);
        bd.setInt16(0, 1, Endian.big); // numberOfContours = 1
        // xMin, yMin, xMax, yMax = 0 (bytes 2–9)
        bd.setUint16(10, 32768, Endian.big); // endPtsOfContours[0] = 32768
        final BinaryReader reader = BinaryReader(bytes);
        expect(() => parseGlyph(reader), throwsA(isA<FontParseException>()));
      },
    );
  });
}
