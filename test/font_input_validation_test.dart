import 'dart:io';
import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/glyph_path.dart';

// Builds a 28-byte font binary (12-byte header + one 16-byte table entry) so
// that any offset or length value beyond the buffer can be tested in isolation.
Uint8List _buildFontWithOneTableEntry({
  required int tableOffset,
  required int tableLength,
}) {
  final Uint8List bytes = Uint8List(28);
  final ByteData v = ByteData.sublistView(bytes);
  v.setUint32(0, 0x00010000, Endian.big); // sfVersion TTF
  v.setUint16(4, 1, Endian.big); // numTables = 1
  bytes[12] = 0x68; // 'h'
  bytes[13] = 0x65; // 'e'
  bytes[14] = 0x61; // 'a'
  bytes[15] = 0x64; // 'd'
  v.setUint32(20, tableOffset, Endian.big);
  v.setUint32(24, tableLength, Endian.big);
  return bytes;
}

void main() {
  group('Font.parse – minimum size validation', () {
    test('empty byte array throws FontParseException', () {
      expect(
        () => Font.parse(Uint8List(0)),
        throwsA(isA<FontParseException>()),
      );
    });

    test('11-byte array throws FontParseException', () {
      expect(
        () => Font.parse(Uint8List(11)),
        throwsA(isA<FontParseException>()),
      );
    });

    test('valid font bytes continue parsing without throwing', () {
      final Uint8List bytes = File(
        'test/fixtures/NotoSans-Regular.ttf',
      ).readAsBytesSync();
      expect(() => Font.parse(bytes), returnsNormally);
    });
  });

  group('Font.parse – magic number validation', () {
    test('TrueType signature 0x00010000 is accepted', () {
      // A font with valid TTF magic but then only zeros will throw later for
      // missing tables, not for invalid magic.
      final Uint8List bytes = Uint8List(12);
      ByteData.sublistView(bytes).setUint32(0, 0x00010000, Endian.big);
      // numTables = 0 → throws FontParseException (not for magic number)
      expect(
        () => Font.parse(bytes),
        throwsA(
          isA<FontParseException>().having(
            (FontParseException e) => e.message,
            'message',
            isNot(contains('sfVersion')),
          ),
        ),
      );
    });

    test('OTTO signature 0x4F54544F is accepted', () {
      final Uint8List bytes = Uint8List(12);
      ByteData.sublistView(bytes).setUint32(0, 0x4F54544F, Endian.big);
      expect(
        () => Font.parse(bytes),
        throwsA(
          isA<FontParseException>().having(
            (FontParseException e) => e.message,
            'message',
            isNot(contains('sfVersion')),
          ),
        ),
      );
    });

    test('invalid signature 0xFFFFFFFF throws FontParseException', () {
      final Uint8List bytes = Uint8List(12);
      ByteData.sublistView(bytes).setUint32(0, 0xFFFFFFFF, Endian.big);
      expect(() => Font.parse(bytes), throwsA(isA<FontParseException>()));
    });

    test('PNG signature is rejected with FontParseException', () {
      // PNG: 0x89504E47
      final Uint8List bytes = Uint8List.fromList(<int>[
        0x89,
        0x50,
        0x4E,
        0x47,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
      ]);
      expect(() => Font.parse(bytes), throwsA(isA<FontParseException>()));
    });
  });

  group('Font.parse – numTables validation', () {
    test(
      'numTables exceeding ResourceLimits.maxTables throws FontParseException',
      () {
        final Uint8List bytes = Uint8List(12);
        ByteData.sublistView(bytes)
          ..setUint32(0, 0x00010000, Endian.big)
          ..setUint16(4, ResourceLimits.maxTables + 1, Endian.big);
        expect(() => Font.parse(bytes), throwsA(isA<FontParseException>()));
      },
    );

    test('numTables = 0 throws FontParseException', () {
      final Uint8List bytes = Uint8List(12);
      ByteData.sublistView(bytes)
        ..setUint32(0, 0x00010000, Endian.big)
        ..setUint16(4, 0, Endian.big);
      expect(() => Font.parse(bytes), throwsA(isA<FontParseException>()));
    });

    test('valid font with 15 tables continues parsing normally', () {
      final Uint8List bytes = File(
        'test/fixtures/NotoSans-Regular.ttf',
      ).readAsBytesSync();
      expect(() => Font.parse(bytes), returnsNormally);
    });
  });

  group('Font.parse – table entry bounds validation', () {
    test(
      'table entry offset alone exceeding buffer throws FontParseException',
      () {
        // offset=100 > buffer length 28 → should reject immediately
        expect(
          () => Font.parse(
            _buildFontWithOneTableEntry(tableOffset: 100, tableLength: 0),
          ),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test(
      'table entry offset + length exceeding buffer throws FontParseException',
      () {
        // offset=20, length=20 → 40 > 28
        expect(
          () => Font.parse(
            _buildFontWithOneTableEntry(tableOffset: 20, tableLength: 20),
          ),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test(
      'table entry offset >= 0x80000000 (large uint32) throws FontParseException',
      () {
        // 0x80000000 = 2^31, way beyond any real buffer
        expect(
          () => Font.parse(
            _buildFontWithOneTableEntry(
              tableOffset: 0x80000000,
              tableLength: 0,
            ),
          ),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test('valid table entries within buffer continue parsing normally', () {
      final Uint8List bytes = File(
        'test/fixtures/NotoSans-Regular.ttf',
      ).readAsBytesSync();
      expect(() => Font.parse(bytes), returnsNormally);
    });
  });

  group('Font – maxInputTextLength guard', () {
    late Font font;

    setUpAll(() {
      final Uint8List bytes = File(
        'test/fixtures/NotoSans-Regular.ttf',
      ).readAsBytesSync();
      font = Font.parse(bytes);
    });

    final String overLimit = 'a' * (ResourceLimits.maxInputTextLength + 1);
    final String atLimit = 'a' * ResourceLimits.maxInputTextLength;

    test(
      'generateGlyphPaths throws ArgumentError when text exceeds maxInputTextLength',
      () {
        expect(
          () => font.generateGlyphPaths(overLimit, fontSize: 16.0),
          throwsA(isA<ArgumentError>()),
        );
      },
    );

    test('generateGlyphPaths accepts text at exactly maxInputTextLength', () {
      expect(
        () => font.generateGlyphPaths(atLimit, fontSize: 16.0),
        returnsNormally,
      );
    });

    test(
      'generateRawGlyphPaths throws ArgumentError when text exceeds maxInputTextLength',
      () {
        expect(
          () => font.generateRawGlyphPaths(overLimit),
          throwsA(isA<ArgumentError>()),
        );
      },
    );

    test(
      'generateRawGlyphPaths accepts text at exactly maxInputTextLength',
      () {
        expect(() => font.generateRawGlyphPaths(atLimit), returnsNormally);
      },
    );

    test(
      'measureText throws ArgumentError when text exceeds maxInputTextLength',
      () {
        expect(
          () => font.measureText(overLimit, fontSize: 16.0),
          throwsA(isA<ArgumentError>()),
        );
      },
    );

    test('measureText accepts text at exactly maxInputTextLength', () {
      expect(() => font.measureText(atLimit, fontSize: 16.0), returnsNormally);
    });

    test('resolveGlyphIdsForLayout throws ArgumentError when text '
        'exceeds maxInputTextLength', () {
      expect(
        () => font.resolveGlyphIdsForLayout(overLimit),
        throwsA(isA<ArgumentError>()),
      );
    });

    test(
      'resolveGlyphIdsForLayout accepts text at exactly maxInputTextLength',
      () {
        expect(() => font.resolveGlyphIdsForLayout(atLimit), returnsNormally);
      },
    );
  });
}
