/// Parser for the OpenType `hhea` (Horizontal Header) table.
library;

import '../binary_reader.dart';
import '../font_header.dart';

/// Parsed data from the OpenType `hhea` table.
class HheaTable {
  /// Creates an [HheaTable] with the given horizontal metric values.
  HheaTable({
    required this.ascender,
    required this.descender,
    required this.lineGap,
    required this.numberOfHMetrics,
  });

  /// Typographic ascender in design units.
  final int ascender;

  /// Typographic descender in design units (typically negative).
  final int descender;

  /// Typographic line gap in design units.
  final int lineGap;

  /// Number of advance-width entries in the `hmtx` table.
  final int numberOfHMetrics;
}

// hhea table layout (36 bytes):
//   0: version(4), 4: ascender(2), 6: descender(2), 8: lineGap(2),
//  10: advanceWidthMax(2), 12: minLeftSideBearing(2), 14: minRightSideBearing(2),
//  16: xMaxExtent(2), 18: caretSlopeRise(2), 20: caretSlopeRun(2),
//  22: caretOffset(2), 24: reserved*4(8), 32: metricDataFormat(2),
//  34: numberOfHMetrics(2)

/// Reads the `hhea` table from [reader] at its current position.
HheaTable parseHhea(BinaryReader reader) {
  final int base = reader.position;
  if (base + 36 > reader.length) {
    throw FontParseException('hhea table too short', offset: base);
  }
  final int ascender = reader.readInt16At(base + 4);
  final int descender = reader.readInt16At(base + 6);
  final int lineGap = reader.readInt16At(base + 8);
  final int numberOfHMetrics = reader.readUint16At(base + 34);
  reader.seek(base + 36);
  return HheaTable(
    ascender: ascender,
    descender: descender,
    lineGap: lineGap,
    numberOfHMetrics: numberOfHMetrics,
  );
}
