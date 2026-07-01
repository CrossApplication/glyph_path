/// Upper bounds for font resource counts used during parsing.
///
/// All constants are intentionally conservative to prevent memory exhaustion
/// or stack overflow when processing malformed or malicious font data.
///
/// ### Relationship to the Fatal / Non-Fatal table policy
///
/// Whether a limit violation throws or silently degrades depends on which
/// table the limit belongs to:
///
/// - **Fatal tables** (`head`, `hhea`, `maxp`, `cmap`, `hmtx`, `glyf`/`loca`,
///   `CFF `): a limit violation throws [FontParseException], because the font
///   cannot be rendered without correct data from these tables.
/// - **Non-Fatal tables** (`kern`, `GPOS`, `GSUB`): a limit violation disables
///   the associated feature (kerning, GPOS kerning, ligatures) and parsing
///   continues, because the font remains renderable without these tables.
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

  /// Maximum total GPOS kern pairs accumulated across all PairPos Format 2
  /// subtables during GPOS parsing.
  ///
  /// Mirrors [maxKernPairs] to provide symmetric protection against crafted
  /// fonts that abuse the class-0 expansion in PairPosFormat 2.
  static const int maxGposPairs = 65535;

  /// Maximum number of matrix cells (`class1Count × class2Count`) allowed in a
  /// single GPOS PairPos Format 2 subtable before the nested loop is entered.
  ///
  /// Equals [maxGlyphs] because no valid font can have more meaningful kerning
  /// cell combinations than it has glyph pairs. A subtable whose product
  /// exceeds this limit throws [FontParseException], which the GPOS Non-Fatal
  /// boundary then swallows.
  static const int maxGposMatrixCells = 65535;

  /// Maximum number of components allowed in a single composite glyph.
  ///
  /// Real-world fonts with complex flag emoji peak at 20–30 components; 64
  /// provides 2× headroom while keeping the cap well below the thousands that
  /// would exhaust memory. Exceeding this limit inside `_parseCompositeGlyph`
  /// throws [FontParseException] (Fatal: composite parsing is part of the
  /// `glyf` table).
  static const int maxCompositeComponents = 64;

  /// Maximum total [PathCommand] count allowed when expanding a single composite
  /// glyph (including all recursively expanded sub-components).
  ///
  /// The pre-check `cmds.length + childCmds.length > maxCompositeOutputCommands`
  /// fires inside `TrueTypeFont._fetchRawCommands` before each `addAll`, so the
  /// large temporary allocation is never made. 65 535 equals roughly one
  /// maximally-dense simple glyph (≈ 32 768 points × ~2 commands/point), which
  /// is more than sufficient for any legitimate CJK composite. Exceeding the
  /// limit throws [FontParseException] (Fatal: part of the `glyf` table).
  static const int maxCompositeOutputCommands = 65535;

  /// Maximum valid Unicode scalar value (U+10FFFF).
  ///
  /// Used to clamp cmap format-12 group end codes so that code points outside
  /// the Unicode scalar range are never iterated or inserted into the glyph map.
  static const int maxUnicodeCodePoint = 0x10FFFF;

  /// Maximum total iterations allowed across all cmap format 4 segments.
  ///
  /// Equals the number of code points in the Unicode BMP (U+0000–U+FFFF).
  /// Any subtable whose non-terminal segment ranges sum to more than this value
  /// is rejected before the character-mapping loop executes, preventing
  /// CPU-exhaustion from crafted segments with enormous declared ranges.
  static const int maxCmapIterations = 65536;

  /// Maximum number of groups allowed in a cmap format 12 subtable.
  ///
  /// Unicode has 17 planes with various block structures. Legitimate fonts
  /// rarely exceed a few hundred groups; 10,000 provides headroom for
  /// synthetic/CJK fonts while bounding the O(numGroups) pre-read allocation
  /// before any span check can fire. Exceeding this limit throws
  /// [FontParseException] immediately after reading [numGroups], before any
  /// group data is allocated or iterated (Fatal: cmap is a required table).
  static const int maxCmapGroups = 10000;

  /// Maximum cumulative code-point span across all groups in a cmap format 12 table.
  ///
  /// Equals [maxUnicodeCodePoint] + 1 (the total count of valid Unicode scalar
  /// values, U+0000–U+10FFFF). A format 12 table whose group spans sum to more
  /// than this is rejected before any inner-loop iteration, preventing
  /// CPU-exhaustion from crafted fonts with overlapping or redundant groups.
  static const int maxCmapFormat12Span = maxUnicodeCodePoint + 1;

  /// Maximum CFF Type 2 subroutine call nesting depth.
  ///
  /// Real-world fonts rarely exceed 3–5 levels. This limit provides ample
  /// headroom while preventing stack overflow from crafted fonts with infinite
  /// subroutine recursion.
  static const int maxCffSubrDepth = 10;

  /// Maximum cumulative `callsubr`/`callgsubr` invocations allowed during a
  /// single CFF glyph interpretation.
  ///
  /// Prevents CPU exhaustion from wide subroutine call trees (fanout DoS).
  /// Real-world fonts rarely exceed ~50 total subroutine calls per glyph;
  /// 10 000 provides ample headroom while blocking B^10 explosion attacks.
  static const int maxCffTotalSubrCalls = 10000;

  /// Maximum total [PathCommand] objects that may be appended to the output
  /// list during a single CFF glyph interpretation.
  ///
  /// Mirrors [maxPointsPerGlyph] to prevent memory exhaustion from wide
  /// subroutine trees that each emit path commands. Complex CJK glyphs
  /// rarely exceed ~2 000 commands; 32 768 provides ample headroom.
  static const int maxCffOutputCommands = 32768;

  /// Maximum CFF Type 2 charstring operand stack depth.
  ///
  /// Matches the stack limit defined in CFF Type 2 Charstring Format §3.
  static const int maxCffStackDepth = 513;

  /// Maximum cumulative stem hint count (`hstem`/`vstem`/`hintmask`/`cntrmask`
  /// pairs) allowed during a single CFF Type 2 charstring interpretation.
  ///
  /// Matches the implementation limit conventionally used by OpenType
  /// rasterizers. `hintmask`/`cntrmask` skip `(stemCount + 7) ~/ 8` bytes, so
  /// an unbounded `stemCount` driven by attacker-controlled stack contents
  /// would let a crafted charstring skip arbitrarily far ahead and silently
  /// truncate path output.
  static const int maxCffStemCount = 96;

  /// Maximum number of glyph→class mapping entries produced by a single
  /// ClassDef Format 2 expansion in the GPOS table.
  ///
  /// Equals [maxGlyphs] because no valid font can have more glyph→class
  /// mappings than it has glyphs.
  static const int maxClassDefEntries = maxGlyphs;

  /// Maximum number of glyph ID entries expanded from a single GPOS Coverage
  /// Format 2 table.
  ///
  /// Coverage Format 2 encodes ranges; a crafted table can declare thousands of
  /// ranges spanning the full BMP, producing hundreds of millions of entries
  /// from a tiny buffer. This cap bounds allocation to the maximum number of
  /// distinct glyph IDs in any valid font. Exceeding this limit throws
  /// [FontParseException] (Fatal: GPOS is Non-Fatal overall, but an unbounded
  /// expansion inside it is treated as a structural error).
  static const int maxCoverageGlyphs = 65535;

  /// Maximum total [PathCommand] objects accumulated across all recursive
  /// composite-glyph expansions for a single root glyph fetch.
  ///
  /// Tracked via [TrueTypeFontParser._expandedCmdCount], which resets when
  /// the root call starts (`_fetchDepth == 0`) and increments by the number
  /// of commands added at each composite level. A value of `maxPointsPerGlyph
  /// × 4` provides ample headroom for any legitimate composite while blocking
  /// multi-level fan-out attacks that individually satisfy the per-level
  /// [maxCompositeOutputCommands] limit.
  static const int maxPathCommandsPerGlyph = 131072;

  /// Maximum cumulative rule-visit and component-comparison operations
  /// allowed during GSUB ligature evaluation for a single text string.
  ///
  /// Counted by [Font._resolveGlyphIdsWithSource]: once per candidate
  /// ligature rule visited (at the top of the `for rule in rules` loop) and
  /// once more per component comparison in the innermost `for c` loop. The
  /// per-rule count is required because a rule can be skipped before the
  /// component loop ever runs (e.g. a degenerate 0-component rule, or one
  /// whose length never exceeds the current match) — without it, such rules
  /// would cost nothing against the budget no matter how many a crafted font
  /// declares. Prevents CPU exhaustion from crafted GSUB tables that combine
  /// large LigatureSet rule counts with long input strings. Exceeding this
  /// limit throws [FontParseException] (Fatal: the full evaluation cannot
  /// complete safely).
  static const int maxLigatureEvalOps = 1000000;

  /// Maximum total ligature rules accumulated across all LigatureSet lookups
  /// during GSUB table parsing.
  ///
  /// Real-world fonts typically have fewer than 200 ligature rules. This limit
  /// prevents O(N²) CPU exhaustion caused by crafted GSUB tables with large
  /// LigatureSet × Coverage cross-products. Exceeding the limit throws inside
  /// [_parseLookupList]; since [parseGsub] is wrapped in [catch (_)], the
  /// exception disables ligatures without propagating to the caller (Non-Fatal).
  static const int maxLigaRules = 10000;

  /// Maximum number of range records allowed in a single Coverage Format 2
  /// table scan (`_glyphAtCoverageIndex`).
  ///
  /// `rangeCount` is a uint16 field (max 65535), so this cap is meaningfully
  /// smaller than the field's own ceiling. Real-world Coverage tables rarely
  /// exceed a few hundred ranges; 20 000 provides ample headroom while
  /// bounding the cost of any single linear scan over range records.
  static const int maxCoverageRangeRecords = 20000;

  /// Maximum cumulative Coverage Format 2 range-record comparisons allowed
  /// while resolving first-glyphs for all LigatureSets in a single GSUB
  /// `_parseLookupList` call.
  ///
  /// `_glyphAtCoverageIndex` is invoked once per LigatureSet (`ligSetCount`
  /// iterations), and a Format 2 Coverage scan costs up to `rangeCount`
  /// comparisons per call. Neither value alone is unbounded (both are
  /// uint16 fields), but their product can reach billions of comparisons.
  /// This cumulative cap bounds the combined cost; exceeding it throws
  /// [FontParseException], which the GSUB Non-Fatal boundary then swallows.
  static const int maxGsubCoverageScanSteps = 1000000;

  /// Maximum cumulative LigatureSet visits allowed while walking Lookup Type 4
  /// subtables across a single GSUB `_parseLookupList` call.
  ///
  /// `_parseLookupList` visits every LigatureSet in every subtable of every
  /// `liga` lookup: the total visit count is the product of the number of
  /// distinct `liga` lookup indices (bounded separately by
  /// [maxGsubFeatureLookupRefs]), `subtableCount` per lookup (bounded by
  /// [maxGsubSubtablesPerLookup]), and `ligSetCount` per subtable (a uint16
  /// field, max 65535). Each factor alone is bounded, but their product is
  /// not: a crafted font can reuse the same physical subtable and LigatureSet
  /// bytes across every offset entry, so a binary of a few tens of kilobytes
  /// can declare hundreds of billions of LigatureSet visits. This is
  /// independent of [maxGsubCoverageScanSteps], which only bounds the cost of
  /// the Coverage Format 2 scan *inside* each visit — a Coverage Format 1
  /// table (or a Format 2 table with few ranges) makes each visit itself O(1)
  /// while leaving the visit count unbounded. Exceeding this limit throws
  /// [FontParseException] (Non-Fatal: ligatures are silently disabled).
  static const int maxGsubLigSetVisits = 1000000;

  /// Maximum cumulative lookup-index references accumulated while scanning
  /// `liga` features in the GSUB FeatureList.
  ///
  /// `_collectLigaLookupIndices` iterates `featureCount` features and, for
  /// each `liga`-tagged feature, `lookupIndexCount` lookup-index entries.
  /// Both are independent uint16 fields (max 65535 each), so a crafted font
  /// with thousands of `liga` features each declaring thousands of lookup
  /// indices could otherwise drive ~4.3 billion reads. This cap bounds the
  /// cumulative total across all features; exceeding it throws
  /// [FontParseException] (Non-Fatal: ligatures are silently disabled).
  static const int maxGsubFeatureLookupRefs = 65535;

  /// Maximum cumulative lookup-index references accumulated while scanning
  /// `kern` features in the GPOS FeatureList.
  ///
  /// Mirrors [maxGsubFeatureLookupRefs]. The `kern`-feature collection loop
  /// in `parseGpos` iterates `featureCount` features and, for each
  /// `kern`-tagged feature, `lookupIndexCount` lookup-index entries. Both are
  /// independent uint16 fields (max 65535 each); a crafted font with
  /// thousands of `kern` features sharing one FeatureTable offset can drive
  /// hundreds of millions of reads from a buffer of a few hundred kilobytes
  /// without this cap. Exceeding this limit throws [FontParseException]
  /// (Non-Fatal: GPOS is swallowed by the caller, disabling GPOS kerning).
  static const int maxGposFeatureLookupRefs = 65535;

  /// Maximum number of subtables allowed in a single GSUB Lookup table.
  ///
  /// Real-world fonts rarely declare more than a handful of subtables per
  /// lookup. 64 provides ample headroom while bounding the cost of iterating
  /// a crafted `subtableCount` (a uint16 field, max 65535) before any
  /// subtable-level limit (e.g. [maxLigaRules]) has a chance to fire.
  static const int maxGsubSubtablesPerLookup = 64;

  /// Maximum number of UTF-16 code units (`String.length`) accepted by the
  /// public text-processing API.
  ///
  /// Dart's [String.length] counts UTF-16 code units, not Unicode scalar values.
  /// Characters in the supplementary planes (emoji, some CJK extensions) occupy
  /// 2 code units each, so the effective character limit for such text is lower
  /// than this value. Callers that need to render longer strings must split the
  /// input into chunks and call the API once per chunk.
  ///
  /// Exceeding this limit causes [ArgumentError] to be thrown before any
  /// parsing or glyph-resolution work begins (DoS guard).
  static const int maxInputTextLength = 4096;

  /// Maximum number of glyphs (including the first glyph) that a single GSUB
  /// ligature record may declare via its `compCount` field.
  ///
  /// CFF spec defines `compCount` as the total number of glyphs in the
  /// ligature sequence (the first glyph from the coverage table plus the
  /// remaining component glyphs). A value of `0` is a spec violation; a value
  /// larger than this limit is rejected as a potential OOM vector.
  /// Violations throw [FontParseException] inside [parseGsub], which the
  /// Non-Fatal boundary then swallows (ligatures silently disabled).
  static const int maxLigatureComponentCount = 16;

  /// Maximum `fontSize` value accepted by the public text-rendering API
  /// (`Font.generateGlyphPaths`, `Font.measureText`, `TextLayout.layout`).
  ///
  /// A `fontSize` value that is finite and positive can still be large enough
  /// that `fontSize / unitsPerEm` scaling pushes glyph coordinates to literal
  /// `Infinity` (an IEEE 754 double overflow) or into scientific notation,
  /// corrupting SVG/PDF export syntax (PDF numeric operands do not support
  /// exponents). `1e6` provides enormous headroom over any legitimate
  /// rendering use case while keeping the maximum possible scaled coordinate
  /// many orders of magnitude below both the `double` overflow threshold and
  /// the point (~1e21) at which `double.toStringAsFixed` switches to
  /// scientific notation. Exceeding this limit throws [ArgumentError] before
  /// any parsing or glyph-resolution work begins (DoS/output-corruption
  /// guard).
  static const double maxFontSize = 1e6;
}
