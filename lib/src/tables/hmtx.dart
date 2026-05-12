/// Parser for the OpenType `hmtx` (Horizontal Metrics) table.
import '../binary_reader.dart';

/// Parsed data from the OpenType `hmtx` table.
class HmtxTable {

  /// Creates an [HmtxTable] with the given advance widths and left side bearings.
  HmtxTable({required this.advanceWidths, required this.leftSideBearings});
  /// Advance widths in design units, one entry per glyph.
  ///
  /// Glyphs beyond [numberOfHMetrics] reuse the last entry (monospaced fallback).
  final List<int> advanceWidths;

  /// Left side bearings in design units, one entry per glyph.
  final List<int> leftSideBearings;

  /// Returns the advance width for [glyphId], falling back to the last entry if out of range.
  int advanceWidthForGlyph(int glyphId) {
    if (glyphId < advanceWidths.length) return advanceWidths[glyphId];
    return advanceWidths.last;
  }
}

/// Reads the `hmtx` table from [reader] at its current position.
///
/// [numberOfHMetrics] is read from the `hhea` table; [numGlyphs] from `maxp`.
HmtxTable parseHmtx(
    BinaryReader reader, {
    required int numberOfHMetrics,
    required int numGlyphs,
  }) {
  final List<int> advanceWidths = <int>[];
  final List<int> lsbs = <int>[];

  for (int i = 0; i < numberOfHMetrics; i++) {
    advanceWidths.add(reader.readUint16());
    lsbs.add(reader.readInt16());
  }

  // Remaining glyphs reuse the last advance width (monospaced or fallback)
  final int lastAdvance = advanceWidths.isNotEmpty ? advanceWidths.last : 0;
  for (int i = numberOfHMetrics; i < numGlyphs; i++) {
    advanceWidths.add(lastAdvance);
    lsbs.add(reader.readInt16());
  }

  return HmtxTable(advanceWidths: advanceWidths, leftSideBearings: lsbs);
}
