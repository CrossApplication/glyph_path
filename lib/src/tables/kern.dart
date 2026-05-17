/// Parser for the OpenType/TrueType `kern` table (format 0).
import '../binary_reader.dart';
import '../font_header.dart';

/// Parses the `kern` table at [tableOffset] and returns a kerning pair map.
///
/// Keys are packed as `(leftGlyphId << 16) | rightGlyphId`.
/// Values are signed kern amounts in font design units.
///
/// Only format 0 subtables (sorted pair list) are processed; unknown formats
/// are skipped silently. Returns an empty map if no format 0 subtables exist.
Map<int, int> parseKern(BinaryReader reader, int tableOffset) {
  reader.seek(tableOffset);
  final Map<int, int> result = <int, int>{};

  reader.readUint16(); // version
  final int nTables = reader.readUint16();

  for (int i = 0; i < nTables; i++) {
    final int subtableStart = reader.position;
    reader.readUint16(); // subtable version
    final int length = reader.readUint16();
    final int coverage = reader.readUint16();
    final int format = coverage >> 8;

    if (subtableStart + length > reader.length) {
      throw FontParseException(
        'kern subtable length exceeds buffer',
        offset: subtableStart,
      );
    }

    if (format == 0) {
      if (length < 14) {
        throw FontParseException(
          'kern format 0 subtable too short (length=$length, need 14)',
          offset: subtableStart,
        );
      }
      final int nPairs = reader.readUint16();
      if (subtableStart + 14 + nPairs * 6 > subtableStart + length) {
        throw FontParseException(
          'kern nPairs $nPairs exceeds subtable length $length',
          offset: subtableStart,
        );
      }
      reader.readUint16(); // searchRange
      reader.readUint16(); // entrySelector
      reader.readUint16(); // rangeShift

      for (int p = 0; p < nPairs; p++) {
        final int left = reader.readUint16();
        final int right = reader.readUint16();
        final int value = reader.readInt16();
        result[(left << 16) | right] = value;
      }
    }

    reader.seek(subtableStart + length);
  }

  return result;
}
