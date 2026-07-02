import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/glyph_path.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/tables/head.dart';

const int _kValidMagic = 0x5F0F3CF5;

Uint8List _buildHeadTable({
  required int unitsPerEm,
  int magicNumber = _kValidMagic,
  int xMin = 0,
  int yMin = 0,
  int xMax = 0,
  int yMax = 0,
}) {
  final Uint8List bytes = Uint8List(54);
  final ByteData view = ByteData.sublistView(bytes);
  view.setUint32(12, magicNumber, Endian.big);
  view.setUint16(18, unitsPerEm, Endian.big);
  view.setInt16(36, xMin, Endian.big);
  view.setInt16(38, yMin, Endian.big);
  view.setInt16(40, xMax, Endian.big);
  view.setInt16(42, yMax, Endian.big);
  view.setInt16(50, 0, Endian.big); // indexToLocFormat
  return bytes;
}

void main() {
  group('parseHead: unitsPerEm validation', () {
    test('unitsPerEm = 0 throws FontParseException', () {
      final BinaryReader reader = BinaryReader(_buildHeadTable(unitsPerEm: 0));
      expect(() => parseHead(reader), throwsA(isA<FontParseException>()));
    });

    test('unitsPerEm = 15 (below lower bound) throws FontParseException', () {
      final BinaryReader reader = BinaryReader(_buildHeadTable(unitsPerEm: 15));
      expect(() => parseHead(reader), throwsA(isA<FontParseException>()));
    });

    test(
      'unitsPerEm = 16385 (above upper bound) throws FontParseException',
      () {
        final BinaryReader reader = BinaryReader(
          _buildHeadTable(unitsPerEm: 16385),
        );
        expect(() => parseHead(reader), throwsA(isA<FontParseException>()));
      },
    );

    test('unitsPerEm = 16 (lower bound) parses successfully', () {
      final BinaryReader reader = BinaryReader(_buildHeadTable(unitsPerEm: 16));
      final HeadTable head = parseHead(reader);
      expect(head.unitsPerEm, equals(16));
    });

    test('unitsPerEm = 16384 (upper bound) parses successfully', () {
      final BinaryReader reader = BinaryReader(
        _buildHeadTable(unitsPerEm: 16384),
      );
      final HeadTable head = parseHead(reader);
      expect(head.unitsPerEm, equals(16384));
    });
  });

  group('parseHead: magic number validation', () {
    test('wrong magic number throws FontParseException', () {
      final BinaryReader reader = BinaryReader(
        _buildHeadTable(unitsPerEm: 1000, magicNumber: 0x00000000),
      );
      expect(() => parseHead(reader), throwsA(isA<FontParseException>()));
    });

    test('off-by-one magic number throws FontParseException', () {
      final BinaryReader reader = BinaryReader(
        _buildHeadTable(unitsPerEm: 1000, magicNumber: _kValidMagic + 1),
      );
      expect(() => parseHead(reader), throwsA(isA<FontParseException>()));
    });

    test('correct magic number parses successfully', () {
      final BinaryReader reader = BinaryReader(
        _buildHeadTable(unitsPerEm: 1000, magicNumber: _kValidMagic),
      );
      expect(() => parseHead(reader), returnsNormally);
    });
  });

  group('parseHead: bounding box consistency', () {
    test('xMin > xMax throws FontParseException', () {
      final BinaryReader reader = BinaryReader(
        _buildHeadTable(unitsPerEm: 1000, xMin: 100, xMax: 50),
      );
      expect(() => parseHead(reader), throwsA(isA<FontParseException>()));
    });

    test('yMin > yMax throws FontParseException', () {
      final BinaryReader reader = BinaryReader(
        _buildHeadTable(unitsPerEm: 1000, yMin: 200, yMax: 100),
      );
      expect(() => parseHead(reader), throwsA(isA<FontParseException>()));
    });

    test('xMin == xMax is allowed (empty glyph width)', () {
      final BinaryReader reader = BinaryReader(
        _buildHeadTable(unitsPerEm: 1000, xMin: 50, xMax: 50),
      );
      expect(() => parseHead(reader), returnsNormally);
    });

    test('yMin == yMax is allowed (zero-height glyph)', () {
      final BinaryReader reader = BinaryReader(
        _buildHeadTable(unitsPerEm: 1000, yMin: -100, yMax: -100),
      );
      expect(() => parseHead(reader), returnsNormally);
    });

    test('valid bounds parse successfully', () {
      final BinaryReader reader = BinaryReader(
        _buildHeadTable(
          unitsPerEm: 1000,
          xMin: -200,
          yMin: -300,
          xMax: 1200,
          yMax: 800,
        ),
      );
      final HeadTable head = parseHead(reader);
      expect(head.xMin, equals(-200));
      expect(head.yMin, equals(-300));
      expect(head.xMax, equals(1200));
      expect(head.yMax, equals(800));
    });
  });
}
