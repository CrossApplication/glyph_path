import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/font_header.dart';
import 'package:glyph_path/src/tables/loca.dart';

void main() {
  group('parseLoca – invalid indexToLocFormat', () {
    test('throws FontParseException when indexToLocFormat is 2', () {
      final BinaryReader reader = BinaryReader(Uint8List(12));
      expect(
        () => parseLoca(reader, numGlyphs: 2, indexToLocFormat: 2),
        throwsA(isA<FontParseException>()),
      );
    });

    test('throws FontParseException when indexToLocFormat is -1', () {
      final BinaryReader reader = BinaryReader(Uint8List(12));
      expect(
        () => parseLoca(reader, numGlyphs: 2, indexToLocFormat: -1),
        throwsA(isA<FontParseException>()),
      );
    });

    test('error message includes the actual invalid value', () {
      final BinaryReader reader = BinaryReader(Uint8List(12));
      expect(
        () => parseLoca(reader, numGlyphs: 2, indexToLocFormat: 255),
        throwsA(
          isA<FontParseException>().having(
            (FontParseException e) => e.toString(),
            'message',
            contains('255'),
          ),
        ),
      );
    });
  });
}
