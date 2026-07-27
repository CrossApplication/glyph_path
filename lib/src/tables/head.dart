/// Parser for the OpenType `head` (Font Header) table.
library;

import '../binary_reader.dart';
import '../font_header.dart';

/// Parsed data from the OpenType `head` table.
class HeadTable {
  /// Creates a [HeadTable] with the given font-wide metric values.
  HeadTable({
    required this.unitsPerEm,
    required this.indexToLocFormat,
    required this.xMin,
    required this.yMin,
    required this.xMax,
    required this.yMax,
  });

  /// Number of design units per em square; used to scale all coordinates.
  final int unitsPerEm;

  /// Loca table format: 0 for short offsets (×2), 1 for long offsets.
  final int indexToLocFormat;

  /// Minimum x coordinate across all glyph bounding boxes in design units.
  final int xMin;

  /// Minimum y coordinate across all glyph bounding boxes in design units.
  final int yMin;

  /// Maximum x coordinate across all glyph bounding boxes in design units.
  final int xMax;

  /// Maximum y coordinate across all glyph bounding boxes in design units.
  final int yMax;
}

// head table layout (54 bytes):
//   0: version(4), 4: fontRevision(4), 8: checkSumAdjustment(4, not validated),
//  12: magicNumber(4), 16: flags(2), 18: unitsPerEm(2),
//  20: created(8), 28: modified(8), 36: xMin(2), 38: yMin(2),
//  40: xMax(2), 42: yMax(2), 44: macStyle(2), 46: lowestRecPPEM(2),
//  48: fontDirectionHint(2), 50: indexToLocFormat(2), 52: glyphDataFormat(2)

const int _kHeadMagicNumber = 0x5F0F3CF5;

/// Reads the `head` table from [reader] at its current position.
HeadTable parseHead(BinaryReader reader) {
  final int base = reader.position;
  if (base + 54 > reader.length) {
    throw FontParseException('head table too short', offset: base);
  }
  final int magicNumber = reader.readUint32At(base + 12);
  if (magicNumber != _kHeadMagicNumber) {
    throw FontParseException(
      'head table magic number is 0x${magicNumber.toRadixString(16).toUpperCase().padLeft(8, '0')}, '
      'expected 0x5F0F3CF5',
      offset: base + 12,
    );
  }
  final int unitsPerEm = reader.readUint16At(base + 18);
  if (unitsPerEm < 16 || unitsPerEm > 16384) {
    throw FontParseException(
      'unitsPerEm $unitsPerEm is outside the valid range 16–16384',
      offset: base + 18,
    );
  }
  final int xMin = reader.readInt16At(base + 36);
  final int yMin = reader.readInt16At(base + 38);
  final int xMax = reader.readInt16At(base + 40);
  final int yMax = reader.readInt16At(base + 42);
  if (xMin > xMax) {
    throw FontParseException(
      'head table bounding box xMin ($xMin) > xMax ($xMax)',
      offset: base + 36,
    );
  }
  if (yMin > yMax) {
    throw FontParseException(
      'head table bounding box yMin ($yMin) > yMax ($yMax)',
      offset: base + 38,
    );
  }
  final int indexToLocFormat = reader.readInt16At(base + 50);
  reader.seek(base + 54);
  return HeadTable(
    unitsPerEm: unitsPerEm,
    indexToLocFormat: indexToLocFormat,
    xMin: xMin,
    yMin: yMin,
    xMax: xMax,
    yMax: yMax,
  );
}
