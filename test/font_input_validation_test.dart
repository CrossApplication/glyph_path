import 'dart:io';
import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/glyph_path.dart';

void main() {
  group('FontParser.parse – minimum size validation', () {
    test('empty byte array throws FontParseException', () {
      expect(
        () => FontParser.parse(Uint8List(0)),
        throwsA(isA<FontParseException>()),
      );
    });

    test('11-byte array throws FontParseException', () {
      expect(
        () => FontParser.parse(Uint8List(11)),
        throwsA(isA<FontParseException>()),
      );
    });

    test('valid font bytes continue parsing without throwing', () {
      final Uint8List bytes = File('test/fixtures/Ahem.ttf').readAsBytesSync();
      expect(() => FontParser.parse(bytes), returnsNormally);
    });
  });

  group('FontParser.parse – magic number validation', () {
    test('TrueType signature 0x00010000 is accepted', () {
      // A font with valid TTF magic but then only zeros will throw later for
      // missing tables, not for invalid magic.
      final Uint8List bytes = Uint8List(12);
      ByteData.sublistView(bytes).setUint32(0, 0x00010000, Endian.big);
      // numTables = 0 → throws FontParseException (not for magic number)
      expect(
        () => FontParser.parse(bytes),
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
        () => FontParser.parse(bytes),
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
      expect(() => FontParser.parse(bytes), throwsA(isA<FontParseException>()));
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
      expect(() => FontParser.parse(bytes), throwsA(isA<FontParseException>()));
    });
  });

  group('FontParser.parse – numTables validation', () {
    test(
      'numTables exceeding ResourceLimits.maxTables throws FontParseException',
      () {
        final Uint8List bytes = Uint8List(12);
        ByteData.sublistView(bytes)
          ..setUint32(0, 0x00010000, Endian.big)
          ..setUint16(4, ResourceLimits.maxTables + 1, Endian.big);
        expect(
          () => FontParser.parse(bytes),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test('numTables = 0 throws FontParseException', () {
      final Uint8List bytes = Uint8List(12);
      ByteData.sublistView(bytes)
        ..setUint32(0, 0x00010000, Endian.big)
        ..setUint16(4, 0, Endian.big);
      expect(() => FontParser.parse(bytes), throwsA(isA<FontParseException>()));
    });

    test('valid font with 15 tables continues parsing normally', () {
      final Uint8List bytes = File('test/fixtures/Ahem.ttf').readAsBytesSync();
      expect(() => FontParser.parse(bytes), returnsNormally);
    });
  });
}
