/// Parser for the OpenType `maxp` (Maximum Profile) table.
library;

import '../binary_reader.dart';
import '../font_header.dart';
import '../resource_limits.dart';

/// Parsed data from the OpenType `maxp` table.
class MaxpTable {
  /// Creates a [MaxpTable] with the given glyph count.
  MaxpTable({required this.numGlyphs});

  /// Total number of glyphs in the font.
  final int numGlyphs;
}

// maxp version 0.5: version(4) + numGlyphs(2) = 6 bytes
// maxp version 1.0: version(4) + numGlyphs(2) + more fields = 32 bytes

/// Reads the `maxp` table from [reader] at its current position.
///
/// Throws [FontParseException] if [numGlyphs] is 0 or exceeds [ResourceLimits.maxGlyphs].
MaxpTable parseMaxp(BinaryReader reader) {
  final int base = reader.position;
  if (base + 6 > reader.length) {
    throw FontParseException('maxp table too short (< 6 bytes)', offset: base);
  }
  final int versionRaw = reader.readUint32At(base);
  if (versionRaw != 0x00005000 && versionRaw != 0x00010000) {
    throw FontParseException(
      'Unknown maxp version: 0x${versionRaw.toRadixString(16).padLeft(8, '0')}',
      offset: base,
    );
  }
  if (versionRaw == 0x00010000 && base + 32 > reader.length) {
    throw FontParseException(
      'maxp v1.0 table too short (< 32 bytes)',
      offset: base,
    );
  }
  final int numGlyphs = reader.readUint16At(base + 4);
  reader.seek(base + 6);
  if (numGlyphs == 0 || numGlyphs > ResourceLimits.maxGlyphs) {
    throw FontParseException(
      'numGlyphs $numGlyphs is out of range (1..${ResourceLimits.maxGlyphs}).',
    );
  }
  return MaxpTable(numGlyphs: numGlyphs);
}
