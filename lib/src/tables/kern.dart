/// Parser for the OpenType/TrueType `kern` table (format 0).
library;

import '../binary_reader.dart';
import '../font_header.dart';
import '../resource_limits.dart';

/// Parses a `kern` table from [reader] and returns a kerning pair map.
///
/// [reader] must be pre-sliced to the kern table's declared length by the caller.
/// Keys are packed as `(leftGlyphId << 16) | rightGlyphId`.
/// Values are signed kern amounts in font design units.
///
/// Only format 0 subtables (sorted pair list) are processed; unknown formats
/// are skipped silently. Returns an empty map if no format 0 subtables exist.
Map<int, int> parseKern(BinaryReader reader) {
  final Map<int, int> result = <int, int>{};

  if (reader.length - reader.position < 4) {
    throw FontParseException(
      'kern table header truncated: need 4 bytes, have ${reader.length - reader.position}',
      offset: reader.position,
    );
  }

  // Apple's kern table version is a Fixed 0x00010000 (4 bytes) followed by a
  // uint32 nTables, entirely unlike the Microsoft/OpenType uint16 version +
  // uint16 nTables header this parser implements. Because the low 16 bits of
  // the Apple version field are always zero, reading it as the Microsoft
  // header happens to yield nTables=0 (and thus an empty result) today — but
  // that safety is incidental, not intentional. Detect it explicitly so the
  // "no kerning" outcome for Apple-format fonts does not depend on that
  // coincidence surviving future changes to this function.
  if (reader.readUint32At(reader.position) == 0x00010000) {
    return result;
  }

  reader.readUint16(); // version
  final int nTables = reader.readUint16();

  int parsedPairCount = 0;

  for (int i = 0; i < nTables; i++) {
    final int subtableStart = reader.position;
    if (reader.length - reader.position < 6) {
      throw FontParseException(
        'kern subtable header truncated: need 6 bytes, have ${reader.length - reader.position}',
        offset: subtableStart,
      );
    }
    reader.readUint16(); // subtable version
    final int length = reader.readUint16();
    final int coverage = reader.readUint16();
    if (length < 6) {
      throw FontParseException(
        'kern subtable length $length < 6 (minimum header size)',
        offset: subtableStart,
      );
    }
    final int format = coverage >> 8;

    if (subtableStart + length > reader.length) {
      throw FontParseException(
        'kern subtable length exceeds buffer',
        offset: subtableStart,
      );
    }

    if (format == 0) {
      // coverage low byte: bit 0 = horizontal, bit 1 = minimum values, bit 2 = cross-stream
      final int coverageFlags = coverage & 0xFF;
      final bool isHorizontal = (coverageFlags & 0x01) != 0;
      final bool isMinimumValues = (coverageFlags & 0x02) != 0;
      final bool isCrossStream = (coverageFlags & 0x04) != 0;
      if (!isHorizontal || isMinimumValues || isCrossStream) {
        reader.seek(subtableStart + length);
        continue;
      }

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
        if (parsedPairCount >= ResourceLimits.maxKernPairs) {
          throw FontParseException(
            'kern table cumulative pair count exceeded '
            'ResourceLimits.maxKernPairs (${ResourceLimits.maxKernPairs})',
            offset: subtableStart,
          );
        }
        parsedPairCount++;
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
