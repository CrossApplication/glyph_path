/// Parser for the OpenType `hmtx` (Horizontal Metrics) table.
library;

import '../binary_reader.dart';
import '../font_header.dart';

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

  /// Returns the advance width for [glyphId].
  ///
  /// If [glyphId] is out of range (negative, or >= [advanceWidths].length),
  /// returns `advanceWidths[0]` — the `.notdef` (glyph 0) advance width —
  /// matching the OpenType convention for unresolvable glyph IDs.
  int advanceWidthForGlyph(int glyphId) {
    if (glyphId >= 0 && glyphId < advanceWidths.length) {
      return advanceWidths[glyphId];
    }
    return advanceWidths[0];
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
  final int base = reader.position;
  if (numberOfHMetrics <= 0) {
    throw FontParseException(
      'hmtx requires numberOfHMetrics >= 1',
      offset: base,
    );
  }
  if (numberOfHMetrics > numGlyphs) {
    throw FontParseException(
      'hmtx: numberOfHMetrics ($numberOfHMetrics) exceeds numGlyphs ($numGlyphs)',
      offset: base,
    );
  }
  final int trailingLsbCount = numGlyphs > numberOfHMetrics
      ? numGlyphs - numberOfHMetrics
      : 0;
  final int requiredBytes = numberOfHMetrics * 4 + trailingLsbCount * 2;
  final int available = reader.length - base;
  if (available < requiredBytes) {
    throw FontParseException(
      'hmtx table too short: requires $requiredBytes bytes, got $available',
      offset: base,
    );
  }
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
