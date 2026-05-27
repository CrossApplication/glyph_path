import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/glyph_path.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/tables/head.dart';

Uint8List _buildHeadTable({required int unitsPerEm}) {
  final Uint8List bytes = Uint8List(54);
  final ByteData view = ByteData.sublistView(bytes);
  view.setUint16(18, unitsPerEm, Endian.big);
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
}
