import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/font_header.dart';
import 'package:glyph_path/src/tables/cmap.dart';

/// Builds a minimal cmap format 12 subtable byte buffer.
///
/// [groups] is a list of (startCharCode, endCharCode, startGlyphID) tuples.
/// [overrideLength] overrides the length field when provided.
Uint8List _buildFormat12(List<(int, int, int)> groups, {int? overrideLength}) {
  final int numGroups = groups.length;
  final int realLength = 16 + 12 * numGroups;
  final int length = overrideLength ?? realLength;

  final Uint8List bytes = Uint8List(realLength);
  final ByteData v = ByteData.sublistView(bytes);

  v.setUint16(0, 12, Endian.big); // format
  v.setUint16(2, 0, Endian.big); // reserved
  v.setUint32(4, length, Endian.big); // length
  v.setUint32(8, 0, Endian.big); // language
  v.setUint32(12, numGroups, Endian.big); // numGroups

  for (int i = 0; i < numGroups; i++) {
    final int base = 16 + i * 12;
    v.setUint32(base, groups[i].$1, Endian.big); // startCharCode
    v.setUint32(base + 4, groups[i].$2, Endian.big); // endCharCode
    v.setUint32(base + 8, groups[i].$3, Endian.big); // startGlyphID
  }

  return bytes;
}

void main() {
  group('parseCmapFormat12: normal parse', () {
    test('single group maps 4 emoji code points to sequential glyph IDs', () {
      // startCharCode=0x1F600, endCharCode=0x1F603, startGlyphID=10
      // → {0x1F600: 10, 0x1F601: 11, 0x1F602: 12, 0x1F603: 13}
      final Uint8List bytes = _buildFormat12(<(int, int, int)>[
        (0x1F600, 0x1F603, 10),
      ]);
      final Map<int, int> result = parseCmapFormat12(BinaryReader(bytes));
      expect(result, <int, int>{
        0x1F600: 10,
        0x1F601: 11,
        0x1F602: 12,
        0x1F603: 13,
      });
    });
  });

  group('parseCmapFormat12: length validation', () {
    test('length < 16 + 12 * numGroups throws FontParseException', () {
      // numGroups=2 → required length=40; override to 39 → must throw.
      final Uint8List bytes = _buildFormat12(<(int, int, int)>[
        (0x41, 0x41, 1),
        (0x42, 0x42, 2),
      ], overrideLength: 39);
      expect(
        () => parseCmapFormat12(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });
  });

  group('parseCmapFormat12: empty groups', () {
    test('numGroups=0 returns empty map', () {
      final Uint8List bytes = _buildFormat12(<(int, int, int)>[]);
      final Map<int, int> result = parseCmapFormat12(BinaryReader(bytes));
      expect(result, isEmpty);
    });
  });
}
