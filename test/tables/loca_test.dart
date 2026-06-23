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

  group('parseLoca – monotonic validation', () {
    Uint8List _buildShortLoca(List<int> halfOffsets) {
      final Uint8List bytes = Uint8List(halfOffsets.length * 2);
      final ByteData view = ByteData.sublistView(bytes);
      for (int i = 0; i < halfOffsets.length; i++) {
        view.setUint16(i * 2, halfOffsets[i], Endian.big);
      }
      return bytes;
    }

    Uint8List _buildLongLoca(List<int> offsets) {
      final Uint8List bytes = Uint8List(offsets.length * 4);
      final ByteData view = ByteData.sublistView(bytes);
      for (int i = 0; i < offsets.length; i++) {
        view.setUint32(i * 4, offsets[i], Endian.big);
      }
      return bytes;
    }

    test('short format: descending offsets throw FontParseException', () {
      // numGlyphs=2 → 3 entries: [0, 100, 50] — entry 2 < entry 1
      // short format stores half-offsets; 0,50,25 → actual 0,100,50
      final BinaryReader reader = BinaryReader(
        _buildShortLoca(<int>[0, 50, 25]),
      );
      expect(
        () => parseLoca(reader, numGlyphs: 2, indexToLocFormat: 0),
        throwsA(isA<FontParseException>()),
      );
    });

    test('long format: descending offsets throw FontParseException', () {
      // numGlyphs=2 → 3 entries: [0, 200, 100] — entry 2 < entry 1
      final BinaryReader reader = BinaryReader(
        _buildLongLoca(<int>[0, 200, 100]),
      );
      expect(
        () => parseLoca(reader, numGlyphs: 2, indexToLocFormat: 1),
        throwsA(isA<FontParseException>()),
      );
    });

    test('short format: non-decreasing offsets parse successfully', () {
      // [0, 10, 20] → actual offsets [0, 20, 40]
      final BinaryReader reader = BinaryReader(
        _buildShortLoca(<int>[0, 10, 20]),
      );
      final List<int> offsets = parseLoca(
        reader,
        numGlyphs: 2,
        indexToLocFormat: 0,
      );
      expect(offsets, equals(<int>[0, 20, 40]));
    });

    test(
      'long format: equal consecutive offsets (empty glyph) are allowed',
      () {
        // [0, 100, 100, 200] — glyph 1 has zero size (empty glyph)
        final BinaryReader reader = BinaryReader(
          _buildLongLoca(<int>[0, 100, 100, 200]),
        );
        final List<int> offsets = parseLoca(
          reader,
          numGlyphs: 3,
          indexToLocFormat: 1,
        );
        expect(offsets, equals(<int>[0, 100, 100, 200]));
      },
    );
  });
}
