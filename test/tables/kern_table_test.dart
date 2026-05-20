import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/font_header.dart';
import 'package:glyph_path/src/tables/kern.dart';

/// Builds a kern table binary with a single format 0 subtable containing [pairs].
Uint8List _buildKernTable(List<(int left, int right, int value)> pairs) {
  // subtable: 6-byte header + 8-byte format-0 header + 6 bytes per pair
  final int subtableLength = 6 + 8 + pairs.length * 6;
  final Uint8List bytes = Uint8List(4 + subtableLength);
  final ByteData v = ByteData.sublistView(bytes);
  int pos = 0;

  // Table header
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // version = 0
  v.setUint16(pos, 1, Endian.big);
  pos += 2; // nTables = 1

  // Subtable header
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // subtable version
  v.setUint16(pos, subtableLength, Endian.big);
  pos += 2; // length
  v.setUint16(pos, 0x0001, Endian.big);
  pos += 2; // coverage: format=0, horizontal

  // Format 0 body
  v.setUint16(pos, pairs.length, Endian.big);
  pos += 2; // nPairs
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // searchRange
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // entrySelector
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // rangeShift

  for (final (int, int, int) p in pairs) {
    v.setUint16(pos, p.$1, Endian.big);
    pos += 2;
    v.setUint16(pos, p.$2, Endian.big);
    pos += 2;
    v.setInt16(pos, p.$3, Endian.big);
    pos += 2;
  }

  return bytes;
}

/// Builds a kern table with a single subtable whose coverage high-byte is [format].
Uint8List _buildKernTableWithFormat(int format) {
  // Just the 6-byte subtable header, no body (length = 6)
  final Uint8List bytes = Uint8List(4 + 6);
  final ByteData v = ByteData.sublistView(bytes);
  v.setUint16(0, 0, Endian.big); // table version
  v.setUint16(2, 1, Endian.big); // nTables = 1
  v.setUint16(4, 0, Endian.big); // subtable version
  v.setUint16(6, 6, Endian.big); // length = 6
  v.setUint16(8, format << 8, Endian.big); // coverage: high byte = format
  return bytes;
}

void main() {
  group('parseKern', () {
    test('parses format 0 pairs correctly', () {
      final Uint8List bytes = _buildKernTable(<(int, int, int)>[
        (1, 2, -80),
        (3, 4, 50),
      ]);
      final Map<int, int> result = parseKern(BinaryReader(bytes));
      expect(result[(1 << 16) | 2], equals(-80));
      expect(result[(3 << 16) | 4], equals(50));
      expect(result.length, equals(2));
    });

    test('empty format 0 subtable returns empty map', () {
      final Uint8List bytes = _buildKernTable(<(int, int, int)>[]);
      final Map<int, int> result = parseKern(BinaryReader(bytes));
      expect(result, isEmpty);
    });

    test('unknown subtable format is skipped without throwing', () {
      final Uint8List bytes = _buildKernTableWithFormat(
        2,
      ); // format 2 is unknown
      expect(() => parseKern(BinaryReader(bytes)), returnsNormally);
      final Map<int, int> result = parseKern(BinaryReader(bytes));
      expect(result, isEmpty);
    });

    test(
      'throws FontParseException when table header is truncated (< 4 bytes)',
      () {
        final Uint8List bytes = Uint8List(3);
        expect(
          () => parseKern(BinaryReader(bytes)),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test(
      'throws FontParseException when < 6 bytes remain for subtable header',
      () {
        // 4-byte table header with nTables=1, then only 5 bytes: not enough for
        // the 6-byte subtable header.
        final Uint8List bytes = Uint8List(9);
        final ByteData v = ByteData.sublistView(bytes);
        v.setUint16(0, 0, Endian.big); // version
        v.setUint16(2, 1, Endian.big); // nTables = 1
        expect(
          () => parseKern(BinaryReader(bytes)),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test('throws FontParseException when subtable length < 6', () {
      final Uint8List bytes = Uint8List(10); // 4 header + 6 subtable header
      final ByteData v = ByteData.sublistView(bytes);
      v.setUint16(0, 0, Endian.big); // version
      v.setUint16(2, 1, Endian.big); // nTables = 1
      v.setUint16(4, 0, Endian.big); // subtable version
      v.setUint16(6, 5, Endian.big); // length = 5 (too short)
      v.setUint16(8, 0x0200, Endian.big); // coverage: format = 2
      expect(
        () => parseKern(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });

    test('length == 6 unknown format subtable is skipped without throwing', () {
      final Uint8List bytes = _buildKernTableWithFormat(2); // length = 6
      expect(() => parseKern(BinaryReader(bytes)), returnsNormally);
      final Map<int, int> result = parseKern(BinaryReader(bytes));
      expect(result, isEmpty);
    });

    test('works when called with a pre-sliced reader', () {
      // Prepend 10 garbage bytes before the kern table
      final Uint8List kernBytes = _buildKernTable(<(int, int, int)>[
        (5, 6, -40),
      ]);
      final Uint8List bytes = Uint8List(10 + kernBytes.length);
      bytes.setRange(10, 10 + kernBytes.length, kernBytes);
      final Map<int, int> result = parseKern(
        BinaryReader(bytes).slice(10, kernBytes.length),
      );
      expect(result[(5 << 16) | 6], equals(-40));
    });
  });
}
