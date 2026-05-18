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

  group('parseLoca – buffer underflow', () {
    test(
      'short format (format 0): throws FontParseException when buffer is too small',
      () {
        // numGlyphs=2 → count=3, requiredBytes=6; provide only 4
        final BinaryReader reader = BinaryReader(Uint8List(4));
        expect(
          () => parseLoca(reader, numGlyphs: 2, indexToLocFormat: 0),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test(
      'long format (format 1): throws FontParseException when buffer is too small',
      () {
        // numGlyphs=2 → count=3, requiredBytes=12; provide only 8
        final BinaryReader reader = BinaryReader(Uint8List(8));
        expect(
          () => parseLoca(reader, numGlyphs: 2, indexToLocFormat: 1),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test(
      'short format: throws FontParseException when buffer is 1 byte short',
      () {
        // numGlyphs=2 → count=3, requiredBytes=6; provide 5 (=6-1)
        final BinaryReader reader = BinaryReader(Uint8List(5));
        expect(
          () => parseLoca(reader, numGlyphs: 2, indexToLocFormat: 0),
          throwsA(isA<FontParseException>()),
        );
      },
    );
  });
}
