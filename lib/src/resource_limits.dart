/// Upper bounds for font resource counts used during parsing.
///
/// All constants are intentionally conservative to prevent memory exhaustion
/// or stack overflow when processing malformed or malicious font data.
abstract final class ResourceLimits {
  /// Maximum number of tables allowed in the font table directory.
  static const int maxTables = 64;

  /// Maximum number of glyphs allowed in a font (OpenType uint16 maximum).
  static const int maxGlyphs = 65535;

  /// Maximum composite glyph nesting depth before throwing [FontParseException].
  static const int maxCompositeDepth = 8;

  /// Maximum number of contours per glyph.
  static const int maxContoursPerGlyph = 256;

  /// Maximum number of points per glyph.
  static const int maxPointsPerGlyph = 32768;

  /// Maximum total kern pairs accumulated across all subtables in a kern table.
  ///
  /// A kern table subtable can declare at most 65535 pairs (uint16 nPairs field).
  /// With multiple subtables, the cumulative total is capped here to prevent
  /// excessive memory allocation from crafted fonts.
  static const int maxKernPairs = 65535;
}
