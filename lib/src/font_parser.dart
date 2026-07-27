/// High-level font parser that converts TrueType/OpenType font bytes into path commands.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cacherine/cacherine.dart';
import 'package:meta/meta.dart';

import 'binary_reader.dart';
import 'font_header.dart';
import 'path_commands.dart';
import 'resource_limits.dart';
import 'tables/head.dart';
import 'tables/hhea.dart';
import 'tables/maxp.dart';
import 'tables/cmap.dart';
import 'tables/loca.dart';
import 'tables/glyf.dart';
import 'tables/hmtx.dart';
import 'tables/cff.dart';
import 'tables/kern.dart';
import 'tables/gpos.dart';
import 'tables/gsub_table.dart';
import 'tables/os2.dart';
export 'font_header.dart' show FontParseException;

// Pre-computed shape data for a single glyph at one (scale, normalizeToCubic) pair.
typedef _GlyphShape = ({List<Contour> contours, GlyphBounds bounds});

/// Scaled typographic metrics for a measured text string.
///
/// All values are in scaled pixels at the requested font size.
class TextMeasurement {
  /// Creates a [TextMeasurement] with the given scaled metric values.
  const TextMeasurement({
    required this.width,
    required this.ascent,
    required this.descent,
  });

  /// Total advance width of the measured text in scaled pixels.
  final double width;

  /// Typographic ascender height in scaled pixels (positive value).
  final double ascent;

  /// Typographic descender depth in scaled pixels (typically negative value).
  final double descent;
}

/// Typographic metric values for a parsed font.
class FontMetrics {
  /// Creates a [FontMetrics] with the given typographic values.
  const FontMetrics({
    required this.unitsPerEm,
    required this.ascender,
    required this.descender,
  });

  /// Design units per em square.
  final double unitsPerEm;

  /// Typographic ascender height in design units.
  final double ascender;

  /// Typographic descender depth in design units (typically negative).
  final double descender;
}

/// Parses a TrueType or OpenType font and generates vector path data for text strings.
///
/// Construct an instance via [Font.parse] (an expensive operation) and reuse
/// it for multiple [generateGlyphPaths] calls.
abstract class Font {
  /// Parses [fontBytes] and returns a [Font] ready to generate paths.
  ///
  /// Supports TrueType (`glyf`-based) and CFF (`CFF `-based) fonts.
  /// Throws [FontParseException] if the data is too short, the sfnt version is
  /// unsupported, a required table is missing, or neither outline format is present.
  ///
  /// [maxCacheSize] sets the maximum number of entries for each internal LRU cache
  /// (`_glyphCache`, `_shapeCache`). Defaults to 256. Entries are evicted in
  /// least-recently-used order when the limit is reached.
  factory Font.parse(
    Uint8List fontBytes, {
    int maxGlyphCacheSize = 256,
    int maxShapeCacheSize = 256,
  }) {
    if (maxGlyphCacheSize <= 0) {
      throw ArgumentError.value(
        maxGlyphCacheSize,
        'maxGlyphCacheSize',
        'must be greater than 0',
      );
    }
    if (maxShapeCacheSize <= 0) {
      throw ArgumentError.value(
        maxShapeCacheSize,
        'maxShapeCacheSize',
        'must be greater than 0',
      );
    }
    if (fontBytes.length < 12) {
      throw FontParseException(
        'Font data too short: ${fontBytes.length} bytes (minimum 12 required).',
      );
    }

    final BinaryReader reader = BinaryReader(fontBytes);
    final OffsetTable offsetTable = parseOffsetTable(reader);
    if (offsetTable.numTables == 0 ||
        offsetTable.numTables > ResourceLimits.maxTables) {
      throw FontParseException(
        'numTables ${offsetTable.numTables} is out of range '
        '(must be 1..${ResourceLimits.maxTables}).',
      );
    }
    final int tableDirectoryBytes = offsetTable.numTables * 16;
    if (reader.length - reader.position < tableDirectoryBytes) {
      throw FontParseException(
        'Font data too short for table directory: '
        'need $tableDirectoryBytes bytes, '
        'have ${reader.length - reader.position}.',
      );
    }
    final Map<String, TableEntry> tableDir = parseTableDirectory(
      reader,
      offsetTable.numTables,
    );

    for (final TableEntry entry in tableDir.values) {
      _validateTableRange(
        entry.tag,
        entry.offset,
        entry.length,
        fontBytes.length,
      );
    }

    TableEntry requireTable(String tag) {
      final TableEntry? entry = tableDir[tag];
      if (entry == null) {
        throw FontParseException('Required table "$tag" is missing from font.');
      }
      return entry;
    }

    // --- Table error-handling policy ---
    // Tables are classified as Fatal or Non-Fatal based on whether the font
    // remains renderable without them.
    //
    // Fatal tables (missing or corrupt → throws FontParseException):
    //   head, hhea, maxp, cmap, hmtx  — metrics and glyph mapping; without
    //     these no outline can be located or scaled.
    //   glyf + loca (TrueType), CFF (OpenType/CFF) — the outline data itself.
    //
    // Non-Fatal tables (missing or corrupt → feature silently disabled):
    //   kern   — missing: no kerning applied; parse error: same.
    //   GPOS   — missing: no GPOS kerning; parse error: GPOS values ignored.
    //   GSUB   — missing: no ligature substitution; parse error: ligatures off.
    //
    // When adding a new table parser, update this list and decide which policy
    // applies before implementing the parser.
    // ---

    final TableEntry headEntry = requireTable('head');
    final TableEntry hheaEntry = requireTable('hhea');
    final TableEntry maxpEntry = requireTable('maxp');
    final TableEntry cmapEntry = requireTable('cmap');
    final TableEntry hmtxEntry = requireTable('hmtx');

    final HeadTable head = parseHead(
      reader.slice(headEntry.offset, headEntry.length),
    );

    final HheaTable hhea = parseHhea(
      reader.slice(hheaEntry.offset, hheaEntry.length),
    );

    final MaxpTable maxp = parseMaxp(
      reader.slice(maxpEntry.offset, maxpEntry.length),
    );
    final int numGlyphs = maxp.numGlyphs;

    final Map<int, int> charToGlyph = parseCmapTable(
      reader.slice(cmapEntry.offset, cmapEntry.length),
    );

    final HmtxTable hmtx = parseHmtx(
      reader.slice(hmtxEntry.offset, hmtxEntry.length),
      numberOfHMetrics: hhea.numberOfHMetrics,
      numGlyphs: numGlyphs,
    );

    final TableEntry? kernEntry = tableDir['kern'];
    Map<int, int> kernPairs = <int, int>{};
    if (kernEntry != null) {
      try {
        kernPairs = parseKern(reader.slice(kernEntry.offset, kernEntry.length));
      } on FontParseException {
        // kern is Non-Fatal: a corrupt table silently disables kerning.
      } on RangeError {
        // kern is Non-Fatal: a truncated table silently disables kerning.
      }
    }

    // GPOS PairPos values take precedence over kern table values.
    final TableEntry? gposEntry = tableDir['GPOS'];
    if (gposEntry != null) {
      try {
        kernPairs.addAll(
          parseGpos(
            reader.slice(gposEntry.offset, gposEntry.length),
            numGlyphs: numGlyphs,
          ),
        );
      } on FontParseException {
        // GPOS is Non-Fatal: corrupt table silently disables GPOS kerning.
      } on RangeError {
        // GPOS is Non-Fatal: truncated table silently disables GPOS kerning.
      } on ArgumentError {
        // GPOS is Non-Fatal: discard.
      }
    }

    final TableEntry? gsubEntry = tableDir['GSUB'];
    GsubTable? gsubTable;
    if (gsubEntry != null) {
      try {
        gsubTable = parseGsub(reader.slice(gsubEntry.offset, gsubEntry.length));
      } on FontParseException catch (_) {
        // Best-effort: malformed GSUB silently disables ligatures (mirrors kern pattern).
      } on RangeError catch (_) {
        // Best-effort: out-of-bounds read in truncated GSUB silently disables ligatures.
      } on ArgumentError catch (_) {
        // Best-effort: mirrors the GPOS catch clause above. No current path inside
        // gsub_table.dart throws ArgumentError, but this keeps the Non-Fatal
        // boundary symmetric if one is introduced later.
      }
    }

    // OS/2 is Non-Fatal: corrupt or absent table → fall back to hhea values.
    Os2Metrics? os2Metrics;
    final TableEntry? os2Entry = tableDir['OS/2'];
    if (os2Entry != null) {
      try {
        os2Metrics = parseOs2(reader.slice(os2Entry.offset, os2Entry.length));
      } on FontParseException {
        // OS/2 is Non-Fatal: corrupt table → use hhea.
      } on RangeError {
        // OS/2 is Non-Fatal: truncated table → use hhea.
      }
    }

    final int resolvedAscender;
    final int resolvedDescender;
    final int resolvedLineGap;
    if (os2Metrics != null && os2Metrics.useTypoMetrics) {
      resolvedAscender = os2Metrics.sTypoAscender;
      resolvedDescender = os2Metrics.sTypoDescender;
      resolvedLineGap = os2Metrics.sTypoLineGap;
    } else {
      resolvedAscender = hhea.ascender;
      resolvedDescender = hhea.descender;
      resolvedLineGap = hhea.lineGap;
    }

    // Route to CFF or TrueType based on which outline table is present.
    if (tableDir.containsKey('CFF ')) {
      return _parseCffFont(
        reader: reader,
        cffEntry: tableDir['CFF ']!,
        head: head,
        hhea: hhea,
        charToGlyph: charToGlyph,
        hmtx: hmtx,
        numGlyphs: numGlyphs,
        kernPairs: kernPairs,
        gsubTable: gsubTable,
        resolvedAscender: resolvedAscender,
        resolvedDescender: resolvedDescender,
        resolvedLineGap: resolvedLineGap,
        maxGlyphCacheSize: maxGlyphCacheSize,
        maxShapeCacheSize: maxShapeCacheSize,
      );
    } else if (tableDir.containsKey('glyf') && tableDir.containsKey('loca')) {
      return _parseTrueTypeFont(
        fontBytes: fontBytes,
        reader: reader,
        glyfEntry: tableDir['glyf']!,
        locaEntry: tableDir['loca']!,
        head: head,
        hhea: hhea,
        charToGlyph: charToGlyph,
        hmtx: hmtx,
        numGlyphs: numGlyphs,
        kernPairs: kernPairs,
        gsubTable: gsubTable,
        resolvedAscender: resolvedAscender,
        resolvedDescender: resolvedDescender,
        resolvedLineGap: resolvedLineGap,
        maxGlyphCacheSize: maxGlyphCacheSize,
        maxShapeCacheSize: maxShapeCacheSize,
      );
    } else {
      throw FontParseException(
        'Font has no supported outline table: expected "glyf"+"loca" (TrueType) or "CFF " (OTF).',
      );
    }
  }
  Font._({
    required HeadTable head,
    required Map<int, int> charToGlyph,
    required HmtxTable hmtx,
    required int numGlyphs,
    required Map<int, int> kernPairs,
    required int resolvedAscender,
    required int resolvedDescender,
    required int resolvedLineGap,
    GsubTable? gsubTable,
    int maxGlyphCacheSize = 256,
    int maxShapeCacheSize = 256,
  }) : _head = head,
       _resolvedAscender = resolvedAscender,
       _resolvedDescender = resolvedDescender,
       _resolvedLineGap = resolvedLineGap,
       _charToGlyph = charToGlyph,
       _hmtx = hmtx,
       _numGlyphs = numGlyphs,
       _kernPairs = kernPairs,
       _gsubTable = gsubTable,
       _glyphCache = SimpleLRUCache<int, List<PathCommand>>(maxGlyphCacheSize),
       _shapeCache = SimpleLRUCache<(int, bool), _GlyphShape>(
         maxShapeCacheSize,
       );

  final HeadTable _head;
  final int _resolvedAscender;
  final int _resolvedDescender;
  final int _resolvedLineGap;
  final Map<int, int> _charToGlyph;
  final HmtxTable _hmtx;
  final int _numGlyphs;

  // Glyph outline cache: stores parsed commands in font units keyed by glyph ID.
  // Bounded by maxCacheSize with LRU eviction.
  final SimpleLRUCache<int, List<PathCommand>> _glyphCache;

  // Tracks glyph IDs currently being fetched to detect composite cycles.
  final Set<int> _currentlyFetching = <int>{};

  // Shape cache: maps (glyphId, normalizeToCubic) → _GlyphShape in font-unit coords.
  // Bounded by maxCacheSize with LRU eviction.
  final SimpleLRUCache<(int, bool), _GlyphShape> _shapeCache;

  /// Number of entries currently in the glyph outline cache.
  @visibleForTesting
  int get debugGlyphCacheSize => _glyphCache.getKeys().length;

  /// Whether [glyphId] has an entry in the glyph outline cache (does not affect LRU order).
  @visibleForTesting
  bool debugGlyphCacheContains(int glyphId) => _glyphCache.containsKey(glyphId);

  /// Total number of entries currently in the shape cache.
  @visibleForTesting
  int get debugShapeCacheTotalSize => _shapeCache.getKeys().length;

  /// The capacity limit configured for all internal caches.
  @visibleForTesting
  int get debugMaxCacheSize => _glyphCache.maxSize;

  // Kerning pairs: key = (leftGlyphId << 16) | rightGlyphId, value = kern amount in design units.
  final Map<int, int> _kernPairs;

  // GSUB ligature substitution data (null if font has no GSUB table or no liga feature).
  final GsubTable? _gsubTable;

  // Returns font-unit commands for [glyphId] without caching.
  // Implemented by [_TrueTypeFont] and [_CffFont].
  List<PathCommand> _fetchRawCommands(int glyphId);

  // Cache check → cycle guard → _fetchRawCommands → cache write pipeline.
  List<PathCommand> _getOrFetchFontUnitCommands(int glyphId) {
    final List<PathCommand>? cached = _glyphCache.get(glyphId);
    if (cached != null) return cached;
    if (_currentlyFetching.contains(glyphId)) {
      throw FontParseException(
        'Composite glyph cycle detected: glyph $glyphId is already being fetched.',
      );
    }
    _currentlyFetching.add(glyphId);
    try {
      final List<PathCommand> cmds = _fetchRawCommands(glyphId);
      _glyphCache.set(glyphId, cmds);
      return cmds;
    } finally {
      _currentlyFetching.remove(glyphId);
    }
  }

  static _TrueTypeFont _parseTrueTypeFont({
    required Uint8List fontBytes,
    required BinaryReader reader,
    required TableEntry glyfEntry,
    required TableEntry locaEntry,
    required HeadTable head,
    required HheaTable hhea,
    required Map<int, int> charToGlyph,
    required HmtxTable hmtx,
    required int numGlyphs,
    required Map<int, int> kernPairs,
    required int resolvedAscender,
    required int resolvedDescender,
    required int resolvedLineGap,
    GsubTable? gsubTable,
    int maxGlyphCacheSize = 256,
    int maxShapeCacheSize = 256,
  }) {
    final List<int> locaOffsets = parseLoca(
      reader.slice(locaEntry.offset, locaEntry.length),
      numGlyphs: numGlyphs,
      indexToLocFormat: head.indexToLocFormat,
    );

    _validateTableRange(
      'glyf',
      glyfEntry.offset,
      glyfEntry.length,
      fontBytes.length,
    );
    final Uint8List glyfData = fontBytes.sublist(
      glyfEntry.offset,
      glyfEntry.offset + glyfEntry.length,
    );

    return _TrueTypeFont._(
      head: head,
      charToGlyph: charToGlyph,
      hmtx: hmtx,
      numGlyphs: numGlyphs,
      kernPairs: kernPairs,
      gsubTable: gsubTable,
      resolvedAscender: resolvedAscender,
      resolvedDescender: resolvedDescender,
      resolvedLineGap: resolvedLineGap,
      locaOffsets: locaOffsets,
      glyfData: glyfData,
      maxGlyphCacheSize: maxGlyphCacheSize,
      maxShapeCacheSize: maxShapeCacheSize,
    );
  }

  static _CffFont _parseCffFont({
    required BinaryReader reader,
    required TableEntry cffEntry,
    required HeadTable head,
    required HheaTable hhea,
    required Map<int, int> charToGlyph,
    required HmtxTable hmtx,
    required int numGlyphs,
    required Map<int, int> kernPairs,
    required int resolvedAscender,
    required int resolvedDescender,
    required int resolvedLineGap,
    GsubTable? gsubTable,
    int maxGlyphCacheSize = 256,
    int maxShapeCacheSize = 256,
  }) {
    final CffFont cffFont;
    try {
      cffFont = parseCff(reader.slice(cffEntry.offset, cffEntry.length));
    } on RangeError {
      throw FontParseException(
        'CFF table is truncated (declared length ${cffEntry.length} bytes is '
        'insufficient to read the CFF structure).',
      );
    }
    return _CffFont._(
      head: head,
      charToGlyph: charToGlyph,
      hmtx: hmtx,
      numGlyphs: numGlyphs,
      kernPairs: kernPairs,
      gsubTable: gsubTable,
      resolvedAscender: resolvedAscender,
      resolvedDescender: resolvedDescender,
      resolvedLineGap: resolvedLineGap,
      cffFont: cffFont,
      maxGlyphCacheSize: maxGlyphCacheSize,
      maxShapeCacheSize: maxShapeCacheSize,
    );
  }

  /// Number of design units per em square.
  double get unitsPerEm => _head.unitsPerEm.toDouble();

  /// Typographic ascender in design units.
  ///
  /// Reflects `OS/2.sTypoAscender` when the `USE_TYPO_METRICS` flag is set;
  /// falls back to `hhea.ascender` otherwise.
  double get ascender => _resolvedAscender.toDouble();

  /// Typographic descender in design units (typically negative).
  ///
  /// Reflects `OS/2.sTypoDescender` when the `USE_TYPO_METRICS` flag is set;
  /// falls back to `hhea.descender` otherwise.
  double get descender => _resolvedDescender.toDouble();

  /// Typographic line gap in design units.
  ///
  /// Reflects `OS/2.sTypoLineGap` when the `USE_TYPO_METRICS` flag is set;
  /// falls back to `hhea.lineGap` otherwise.
  double get lineGap => _resolvedLineGap.toDouble();

  /// Returns the typographic metrics for this font.
  FontMetrics get metrics => FontMetrics(
    unitsPerEm: _head.unitsPerEm.toDouble(),
    ascender: _resolvedAscender.toDouble(),
    descender: _resolvedDescender.toDouble(),
  );

  /// Returns the total advance width for [glyphIds] at [scale] pixels per design unit.
  ///
  /// Accumulates advance widths from `hmtx` and, when [kerning] is `true`, adds
  /// kern pair adjustments from `kern`/`GPOS` data in a single O(N) pass.
  /// Produces the same numeric result as [measureText] for the same string and
  /// scale, but accepts pre-resolved glyph IDs to avoid repeated
  /// character-to-glyph resolution in tight loops such as word-wrap.
  ///
  /// Intended for use by [TextLayout] and tests; prefer [measureText] for
  /// general string width queries.
  double computeLineWidthForGlyphs(
    List<int> glyphIds,
    double scale, {
    required bool kerning,
  }) {
    double total = 0.0;
    for (int i = 0; i < glyphIds.length; i++) {
      final int glyphId = glyphIds[i];
      if (kerning && i > 0) {
        total += (_kernPairs[(glyphIds[i - 1] << 16) | glyphId] ?? 0) * scale;
      }
      total += _hmtx.advanceWidthForGlyph(glyphId) * scale;
    }
    return total;
  }

  /// Resolves [text] to glyph IDs with per-glyph source-text mapping.
  ///
  /// Applies ligature substitution when [ligatures] is `true`. Each element in
  /// the returned list carries the resolved glyph ID and the original source
  /// characters that produced it, allowing callers to map glyph spans back to
  /// token boundaries without re-parsing the string.
  ///
  /// Used internally by [TextLayout] for single-pass glyph resolution in the
  /// word-wrap algorithm.
  ///
  /// Throws [FontParseException] if GSUB ligature evaluation for [text]
  /// exceeds [ResourceLimits.maxLigatureEvalOps] — this can occur even for a
  /// well-formed font when combined with `text` that drives the font's
  /// ligature rule set past the per-call evaluation budget, and is not
  /// swallowed the way other GSUB parse failures are (see
  /// [SECURITY.md](https://github.com/CrossApplication/glyph_path/blob/main/SECURITY.md#exception-model)).
  List<({int glyphId, String sourceText})> resolveGlyphIdsForLayout(
    String text, {
    bool ligatures = true,
  }) {
    if (text.length > ResourceLimits.maxInputTextLength) {
      throw ArgumentError.value(
        text.length,
        'text',
        'must not exceed ${ResourceLimits.maxInputTextLength} UTF-16 code units',
      );
    }
    return _resolveGlyphIdsWithSource(text, ligatures: ligatures);
  }

  /// Returns the advance width and typographic metrics of [text] at [fontSize] points
  /// without emitting path commands.
  ///
  /// Useful for layout calculations such as line-width measurement before word-wrap.
  /// When [kerning] is `true` (the default), kern pair adjustments are included.
  /// When [ligatures] is `true` (the default), GSUB substitutions are applied before measuring.
  ///
  /// Throws [FontParseException] if GSUB ligature evaluation for [text]
  /// exceeds [ResourceLimits.maxLigatureEvalOps] — this can occur even for a
  /// well-formed font when combined with `text` that drives the font's
  /// ligature rule set past the per-call evaluation budget, and is not
  /// swallowed the way other GSUB parse failures are (see
  /// [SECURITY.md](https://github.com/CrossApplication/glyph_path/blob/main/SECURITY.md#exception-model)).
  TextMeasurement measureText(
    String text, {
    required double fontSize,
    bool kerning = true,
    bool ligatures = true,
  }) {
    if (text.length > ResourceLimits.maxInputTextLength) {
      throw ArgumentError.value(
        text.length,
        'text',
        'must not exceed ${ResourceLimits.maxInputTextLength} UTF-16 code units',
      );
    }
    if (!fontSize.isFinite ||
        fontSize <= 0.0 ||
        fontSize > ResourceLimits.maxFontSize) {
      throw ArgumentError.value(
        fontSize,
        'fontSize',
        'must be finite, positive, and not exceed '
            '${ResourceLimits.maxFontSize}',
      );
    }
    final double scale = fontSize / _head.unitsPerEm.toDouble();
    final double ascent = _resolvedAscender * scale;
    final double descent = _resolvedDescender * scale;
    if (text.isEmpty) {
      return TextMeasurement(width: 0.0, ascent: ascent, descent: descent);
    }
    double totalWidth = 0.0;

    final List<({int glyphId, String sourceText})> glyphs =
        _resolveGlyphIdsWithSource(text, ligatures: ligatures);
    for (int i = 0; i < glyphs.length; i++) {
      final int glyphId = glyphs[i].glyphId;
      if (kerning && i > 0) {
        final int prevGlyphId = glyphs[i - 1].glyphId;
        final int kernValue = _kernPairs[(prevGlyphId << 16) | glyphId] ?? 0;
        totalWidth += kernValue * scale;
      }
      totalWidth += _hmtx.advanceWidthForGlyph(glyphId) * scale;
    }

    return TextMeasurement(width: totalWidth, ascent: ascent, descent: descent);
  }

  /// Generates per-glyph path data for [text] at [fontSize] points.
  ///
  /// Returns a [TextPathResult] containing one [GlyphPathResult] per rendered
  /// glyph in [TextPathResult.glyphs] (in visual left-to-right order), plus
  /// font metrics and a derived [TextPathResult.commands] getter.
  ///
  /// All coordinate values (commands, [GlyphPathResult.positionX],
  /// [GlyphPathResult.advanceWidth], [GlyphPathResult.bounds]) are in pixel
  /// units scaled by `fontSize / unitsPerEm`.
  ///
  /// When [normalizeToCubic] is `true` (the default), all [QuadTo] commands are
  /// converted to geometrically equivalent [CubicTo] commands using the
  /// 2/3-interpolation formula, making TrueType and CFF output type-uniform.
  /// Pass `normalizeToCubic: false` to retain the original quadratic commands.
  ///
  /// For design-unit (scale-independent) output use [generateRawGlyphPaths].
  ///
  /// Throws [FontParseException] if a composite glyph in [text] contains a
  /// circular reference in the font binary data, or if GSUB ligature
  /// evaluation for [text] exceeds [ResourceLimits.maxLigatureEvalOps] — the
  /// latter can occur even for a well-formed font when combined with `text`
  /// that drives the font's ligature rule set past the per-call evaluation
  /// budget, and is not swallowed the way other GSUB parse failures are (see
  /// [SECURITY.md](https://github.com/CrossApplication/glyph_path/blob/main/SECURITY.md#exception-model)).
  TextPathResult generateGlyphPaths(
    String text, {
    required double fontSize,
    bool kerning = true,
    bool ligatures = true,
    bool normalizeToCubic = true,
  }) {
    if (text.length > ResourceLimits.maxInputTextLength) {
      throw ArgumentError.value(
        text.length,
        'text',
        'must not exceed ${ResourceLimits.maxInputTextLength} UTF-16 code units',
      );
    }
    if (!fontSize.isFinite ||
        fontSize <= 0.0 ||
        fontSize > ResourceLimits.maxFontSize) {
      throw ArgumentError.value(
        fontSize,
        'fontSize',
        'must be finite, positive, and not exceed '
            '${ResourceLimits.maxFontSize}',
      );
    }
    return _generatePaths(
      text,
      fontSize / _head.unitsPerEm.toDouble(),
      kerning: kerning,
      ligatures: ligatures,
      normalizeToCubic: normalizeToCubic,
    );
  }

  /// Generates per-glyph path data for [text] in raw font design units.
  ///
  /// Returns a [TextPathResult] with [TextPathResult.scale] == `1.0` and all
  /// coordinate values in unscaled design units. Intended for layout engines
  /// and morphing workflows that need scale-independent shape data.
  ///
  /// Throws [FontParseException] if a composite glyph in [text] contains a
  /// circular reference in the font binary data, or if GSUB ligature
  /// evaluation for [text] exceeds [ResourceLimits.maxLigatureEvalOps] — the
  /// latter can occur even for a well-formed font when combined with `text`
  /// that drives the font's ligature rule set past the per-call evaluation
  /// budget, and is not swallowed the way other GSUB parse failures are (see
  /// [SECURITY.md](https://github.com/CrossApplication/glyph_path/blob/main/SECURITY.md#exception-model)).
  TextPathResult generateRawGlyphPaths(
    String text, {
    bool kerning = true,
    bool ligatures = true,
    bool normalizeToCubic = true,
  }) {
    if (text.length > ResourceLimits.maxInputTextLength) {
      throw ArgumentError.value(
        text.length,
        'text',
        'must not exceed ${ResourceLimits.maxInputTextLength} UTF-16 code units',
      );
    }
    return _generatePaths(
      text,
      1.0,
      kerning: kerning,
      ligatures: ligatures,
      normalizeToCubic: normalizeToCubic,
    );
  }

  TextPathResult _generatePaths(
    String text,
    double scale, {
    required bool kerning,
    required bool ligatures,
    required bool normalizeToCubic,
  }) {
    if (text.isEmpty) {
      return TextPathResult(
        glyphs: const <GlyphPathResult>[],
        unitsPerEm: _head.unitsPerEm.toDouble(),
        ascender: _resolvedAscender.toDouble(),
        descender: _resolvedDescender.toDouble(),
        scale: scale,
      );
    }
    final List<GlyphPathResult> results = <GlyphPathResult>[];
    double cursorX = 0.0;

    final List<({int glyphId, String sourceText})> glyphsWithSource =
        _resolveGlyphIdsWithSource(text, ligatures: ligatures);

    for (int i = 0; i < glyphsWithSource.length; i++) {
      final int glyphId = glyphsWithSource[i].glyphId;
      final String sourceText = glyphsWithSource[i].sourceText;

      int kernValue = 0;
      if (kerning && i > 0) {
        final int prevGlyphId = glyphsWithSource[i - 1].glyphId;
        kernValue = _kernPairs[(prevGlyphId << 16) | glyphId] ?? 0;
        cursorX += kernValue * scale;
      }

      final _GlyphShape? cached = _lookupShapeCache(glyphId, normalizeToCubic);
      final _GlyphShape fontUnitShape;
      if (cached != null) {
        fontUnitShape = cached;
      } else {
        final List<PathCommand> fontUnitCmds = _getOrFetchFontUnitCommands(
          glyphId,
        );
        final _GlyphShape built = _buildGlyphShape(
          fontUnitCmds,
          normalizeToCubic,
        );
        _writeShapeCache(glyphId, normalizeToCubic, built);
        fontUnitShape = built;
      }

      // Apply pixel scale to the font-unit shape at result-construction time.
      final List<Contour> contours = fontUnitShape.contours
          .map(
            (Contour c) => Contour(
              commands: c.commands.scale(scale),
              winding: c.winding,
              signedArea: c.signedArea * scale * scale,
            ),
          )
          .toList();
      final GlyphBounds bounds = fontUnitShape.bounds.scale(scale);

      final double glyphAdvance = _hmtx.advanceWidthForGlyph(glyphId) * scale;

      results.add(
        GlyphPathResult(
          contours: contours,
          positionX: cursorX,
          advanceWidth: glyphAdvance,
          bounds: bounds,
          sourceText: sourceText,
        ),
      );

      cursorX += glyphAdvance;
    }

    return TextPathResult(
      glyphs: results,
      unitsPerEm: _head.unitsPerEm.toDouble(),
      ascender: _resolvedAscender.toDouble(),
      descender: _resolvedDescender.toDouble(),
      scale: scale,
    );
  }

  _GlyphShape? _lookupShapeCache(int glyphId, bool normalize) =>
      _shapeCache.get((glyphId, normalize));

  void _writeShapeCache(int glyphId, bool normalize, _GlyphShape shape) {
    _shapeCache.set((glyphId, normalize), shape);
  }

  // Converts rawCommands into a _GlyphShape in a single pass.
  // Performs QuadTo→CubicTo conversion (when normalizeToCubic is true),
  // contour splitting, shoelace-based winding computation, and BBox tracking
  // simultaneously, eliminating the prior three sequential passes.
  static _GlyphShape _buildGlyphShape(
    List<PathCommand> rawCommands,
    bool normalizeToCubic,
  ) {
    final List<Contour> contours = <Contour>[];
    List<PathCommand> current = <PathCommand>[];

    double minX = double.infinity, minY = double.infinity;
    double maxX = double.negativeInfinity, maxY = double.negativeInfinity;
    bool hasPoints = false;

    void updateBounds(double x, double y) {
      hasPoints = true;
      if (x < minX) minX = x;
      if (y < minY) minY = y;
      if (x > maxX) maxX = x;
      if (y > maxY) maxY = y;
    }

    void updateBoundsX(double x) {
      hasPoints = true;
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
    }

    void updateBoundsY(double y) {
      hasPoints = true;
      if (y < minY) minY = y;
      if (y > maxY) maxY = y;
    }

    // Evaluates cubic Bézier B(t) for one axis and updates the corresponding bound.
    // p0=current, p1=ctrl1, p2=ctrl2, p3=endpoint. Solves B'(t)=0 via quadratic.
    void updateCubicExtrema(
      double p0,
      double p1,
      double p2,
      double p3,
      void Function(double) updateAxis,
    ) {
      const double eps = 1e-10;
      final double a = -p0 + 3 * p1 - 3 * p2 + p3;
      final double b = 2 * (p0 - 2 * p1 + p2);
      final double c = -p0 + p1;
      if (a.abs() < eps) {
        if (b.abs() >= eps) {
          final double t = -c / b;
          if (t > 0 && t < 1) {
            final double mt = 1 - t;
            updateAxis(
              mt * mt * mt * p0 +
                  3 * mt * mt * t * p1 +
                  3 * mt * t * t * p2 +
                  t * t * t * p3,
            );
          }
        }
      } else {
        final double disc = b * b - 4 * a * c;
        if (disc >= 0) {
          final double sq = math.sqrt(disc);
          for (final double t in <double>[
            (-b + sq) / (2 * a),
            (-b - sq) / (2 * a),
          ]) {
            if (t > 0 && t < 1) {
              final double mt = 1 - t;
              updateAxis(
                mt * mt * mt * p0 +
                    3 * mt * mt * t * p1 +
                    3 * mt * t * t * p2 +
                    t * t * t * p3,
              );
            }
          }
        }
      }
    }

    // Evaluates quadratic Bézier B(t) for one axis and updates the bound.
    // p0=current, ctrl=control, p2=endpoint. Solves B'(t)=0 analytically.
    void updateQuadraticExtremum(
      double p0,
      double ctrl,
      double p2,
      void Function(double) updateAxis,
    ) {
      const double eps = 1e-10;
      final double denom = p0 - 2 * ctrl + p2;
      if (denom.abs() < eps) return;
      final double t = (p0 - ctrl) / denom;
      if (t > 0 && t < 1) {
        final double mt = 1 - t;
        updateAxis(mt * mt * p0 + 2 * mt * t * ctrl + t * t * p2);
      }
    }

    double curX = 0.0, curY = 0.0;

    void flushContour() {
      if (current.isEmpty || current.first is! MoveTo) {
        current = <PathCommand>[];
        return;
      }
      final ({WindingDirection winding, double signedArea}) wResult =
          computeWindingResult(current);
      contours.add(
        Contour(
          commands: List<PathCommand>.unmodifiable(current),
          winding: wResult.winding,
          signedArea: wResult.signedArea,
        ),
      );
      current = <PathCommand>[];
    }

    for (final PathCommand cmd in rawCommands) {
      switch (cmd) {
        case MoveTo():
          if (current.isNotEmpty) {
            flushContour();
          }
          current.add(cmd);
          updateBounds(cmd.x, cmd.y);
          curX = cmd.x;
          curY = cmd.y;
        case LineTo():
          current.add(cmd);
          updateBounds(cmd.x, cmd.y);
          curX = cmd.x;
          curY = cmd.y;
        case QuadTo():
          if (normalizeToCubic) {
            final double c1x = curX + 2.0 * (cmd.controlX - curX) / 3.0;
            final double c1y = curY + 2.0 * (cmd.controlY - curY) / 3.0;
            final double c2x = cmd.x + 2.0 * (cmd.controlX - cmd.x) / 3.0;
            final double c2y = cmd.y + 2.0 * (cmd.controlY - cmd.y) / 3.0;
            current.add(CubicTo(c1x, c1y, c2x, c2y, cmd.x, cmd.y));
            updateCubicExtrema(curX, c1x, c2x, cmd.x, updateBoundsX);
            updateCubicExtrema(curY, c1y, c2y, cmd.y, updateBoundsY);
          } else {
            current.add(cmd);
            updateQuadraticExtremum(curX, cmd.controlX, cmd.x, updateBoundsX);
            updateQuadraticExtremum(curY, cmd.controlY, cmd.y, updateBoundsY);
          }
          updateBounds(cmd.x, cmd.y);
          curX = cmd.x;
          curY = cmd.y;
        case CubicTo():
          current.add(cmd);
          updateCubicExtrema(
            curX,
            cmd.control1X,
            cmd.control2X,
            cmd.x,
            updateBoundsX,
          );
          updateCubicExtrema(
            curY,
            cmd.control1Y,
            cmd.control2Y,
            cmd.y,
            updateBoundsY,
          );
          updateBounds(cmd.x, cmd.y);
          curX = cmd.x;
          curY = cmd.y;
        case ClosePath():
          current.add(cmd);
          flushContour();
      }
    }
    if (current.isNotEmpty) {
      flushContour();
    }

    return (
      contours: contours,
      bounds: hasPoints
          ? GlyphBounds(minX, minY, maxX, maxY)
          : const GlyphBounds.zero(),
    );
  }

  // Resolves glyphs with source text mapping, applying ligature substitution
  // while tracking which input runes map to each output glyph.
  List<({int glyphId, String sourceText})> _resolveGlyphIdsWithSource(
    String text, {
    required bool ligatures,
  }) {
    final List<int> runes = text.runes.toList();
    final List<int> glyphIds = runes
        .map((int r) => _charToGlyph[r] ?? 0)
        .toList();

    final GsubTable? gsub = _gsubTable;
    if (!ligatures || gsub == null || gsub.lookups.isEmpty) {
      return <({int glyphId, String sourceText})>[
        for (int i = 0; i < glyphIds.length; i++)
          (glyphId: glyphIds[i], sourceText: String.fromCharCode(runes[i])),
      ];
    }

    final List<({int glyphId, String sourceText})> result =
        <({int glyphId, String sourceText})>[];
    int i = 0;
    int evalOps = 0;
    while (i < glyphIds.length) {
      final int firstGlyph = glyphIds[i];
      int? replacementGlyph;
      int matchLength = 1;

      for (final GsubLookup lookup in gsub.lookups) {
        final List<LigatureRule>? rules = lookup.ligatureSets[firstGlyph];
        if (rules == null) continue;
        for (final LigatureRule rule in rules) {
          // Count every candidate rule visited, not only the component
          // comparisons below — a rule that never reaches the inner loop
          // (e.g. a degenerate 0-component rule, or one whose totalLength
          // never exceeds matchLength) would otherwise cost nothing against
          // the budget regardless of how many such rules a crafted font
          // declares or how long the input text is.
          if (++evalOps > ResourceLimits.maxLigatureEvalOps) {
            throw FontParseException(
              'GSUB ligature evaluation exceeded maxLigatureEvalOps '
              '(${ResourceLimits.maxLigatureEvalOps}).',
            );
          }
          final int totalLength = 1 + rule.components.length;
          if (totalLength <= matchLength) continue;
          if (i + totalLength > glyphIds.length) continue;
          bool matches = true;
          for (int c = 0; c < rule.components.length; c++) {
            if (++evalOps > ResourceLimits.maxLigatureEvalOps) {
              throw FontParseException(
                'GSUB ligature evaluation exceeded maxLigatureEvalOps '
                '(${ResourceLimits.maxLigatureEvalOps}).',
              );
            }
            if (glyphIds[i + 1 + c] != rule.components[c]) {
              matches = false;
              break;
            }
          }
          if (matches) {
            replacementGlyph = rule.ligGlyph;
            matchLength = totalLength;
          }
        }
      }

      final String sourceText = String.fromCharCodes(
        runes.sublist(i, i + matchLength),
      );
      result.add((
        glyphId: replacementGlyph ?? firstGlyph,
        sourceText: sourceText,
      ));
      i += matchLength;
    }
    return result;
  }

  // Applies a composite affine transform (a,b,c,d,dx,dy) to font-unit commands.
  // Does NOT apply pixel scale; used by TrueTypeFont for component matrix composition.
  static List<PathCommand> _applyCompositeTransform(
    List<PathCommand> cmds,
    double a,
    double b,
    double c,
    double d,
    double dx,
    double dy,
  ) => cmds.map((PathCommand cmd) {
    return switch (cmd) {
      MoveTo() => MoveTo(
        a * cmd.x + c * cmd.y + dx,
        b * cmd.x + d * cmd.y + dy,
      ),
      LineTo() => LineTo(
        a * cmd.x + c * cmd.y + dx,
        b * cmd.x + d * cmd.y + dy,
      ),
      QuadTo() => QuadTo(
        a * cmd.controlX + c * cmd.controlY + dx,
        b * cmd.controlX + d * cmd.controlY + dy,
        a * cmd.x + c * cmd.y + dx,
        b * cmd.x + d * cmd.y + dy,
      ),
      CubicTo() => CubicTo(
        a * cmd.control1X + c * cmd.control1Y + dx,
        b * cmd.control1X + d * cmd.control1Y + dy,
        a * cmd.control2X + c * cmd.control2Y + dx,
        b * cmd.control2X + d * cmd.control2Y + dy,
        a * cmd.x + c * cmd.y + dx,
        b * cmd.x + d * cmd.y + dy,
      ),
      ClosePath() => cmd,
    };
  }).toList();

  // Validates that [offset]..[offset+length] lies within [bufferLength].
  // Throws [FontParseException] if the range is out of bounds.
  static void _validateTableRange(
    String tag,
    int offset,
    int length,
    int bufferLength,
  ) {
    if (offset < 0 ||
        length < 0 ||
        offset > bufferLength ||
        offset + length > bufferLength) {
      throw FontParseException(
        'Table "$tag": offset $offset + length $length exceeds font buffer '
        'size $bufferLength.',
      );
    }
  }
}

// TrueType (`glyf`-based) font implementation.
class _TrueTypeFont extends Font {
  _TrueTypeFont._({
    required List<int> locaOffsets,
    required Uint8List glyfData,
    required super.head,
    required super.charToGlyph,
    required super.hmtx,
    required super.numGlyphs,
    required super.kernPairs,
    required super.resolvedAscender,
    required super.resolvedDescender,
    required super.resolvedLineGap,
    super.gsubTable,
    super.maxGlyphCacheSize,
    super.maxShapeCacheSize,
  }) : _locaOffsets = locaOffsets,
       _glyfData = glyfData,
       super._();

  final List<int> _locaOffsets;
  final Uint8List _glyfData;

  // Tracks nesting depth for composite-glyph recursion limit. Cycle detection
  // is handled by the base class _getOrFetchFontUnitCommands via _currentlyFetching.
  int _fetchDepth = 0;

  // Cumulative PathCommand count across all recursive expansions for one root
  // glyph fetch.  Reset when a root call begins (_fetchDepth == 0 before the
  // increment) and checked after each cmds.addAll() in the composite branch.
  int _expandedCmdCount = 0;

  @override
  List<PathCommand> _fetchRawCommands(int glyphId) {
    if (_fetchDepth > ResourceLimits.maxCompositeDepth) {
      throw FontParseException(
        'Composite glyph nesting depth $_fetchDepth exceeds maximum of '
        '${ResourceLimits.maxCompositeDepth}.',
      );
    }
    if (glyphId >= _numGlyphs) return const <PathCommand>[];

    final int start = _locaOffsets[glyphId];
    final int end = _locaOffsets[glyphId + 1];
    if (start == end) return const <PathCommand>[];
    if (start > end) {
      throw FontParseException(
        'Glyph $glyphId: loca offset range is descending (start=$start > end=$end), '
        'indicating corrupt font data.',
      );
    }

    // A new BinaryReader is created per call for re-entrant safety during composite recursion.
    final BinaryReader reader = BinaryReader(_glyfData);
    if (start > reader.length || end > reader.length) {
      throw FontParseException(
        'Glyph $glyphId: loca offset range $start..$end exceeds glyf '
        'data length ${reader.length}.',
      );
    }

    if (_fetchDepth == 0) {
      _expandedCmdCount = 0;
    }
    _fetchDepth++;
    try {
      final GlyphData glyph;
      try {
        glyph = parseGlyph(reader.slice(start, end - start));
      } on RangeError {
        throw FontParseException(
          'Glyph $glyphId: data extends past declared loca range $start..$end.',
        );
      }

      if (glyph is SimpleGlyph) {
        return _parseSimpleGlyphToFontUnits(glyph);
      } else if (glyph is CompositeGlyph) {
        final List<PathCommand> cmds = <PathCommand>[];
        for (final CompositeComponent comp in glyph.components) {
          // Mutual recursion through base-class cache for shared-component reuse.
          final List<PathCommand> compCmds = _getOrFetchFontUnitCommands(
            comp.glyphIndex,
          );
          if (cmds.length + compCmds.length >
              ResourceLimits.maxCompositeOutputCommands) {
            throw FontParseException(
              'Composite glyph output exceeds maxCompositeOutputCommands '
              '(${ResourceLimits.maxCompositeOutputCommands}).',
            );
          }
          cmds.addAll(
            Font._applyCompositeTransform(
              compCmds,
              comp.a,
              comp.b,
              comp.c,
              comp.d,
              comp.dx,
              comp.dy,
            ),
          );
          _expandedCmdCount += compCmds.length;
          if (_expandedCmdCount > ResourceLimits.maxPathCommandsPerGlyph) {
            throw FontParseException(
              'Composite glyph expansion exceeds maxPathCommandsPerGlyph '
              '(${ResourceLimits.maxPathCommandsPerGlyph}).',
            );
          }
        }
        return cmds;
      }
      return const <PathCommand>[];
    } finally {
      _fetchDepth--;
    }
  }

  List<PathCommand> _parseSimpleGlyphToFontUnits(SimpleGlyph glyph) {
    final List<PathCommand> cmds = <PathCommand>[];
    for (final List<GlyphPoint> contour in glyph.contours) {
      _contourToCommands(cmds, contour);
    }
    return cmds;
  }

  void _contourToCommands(
    List<PathCommand> commands,
    List<GlyphPoint> contour,
  ) {
    if (contour.isEmpty) return;

    // TrueType quadratic curve decomposition:
    // - on-curve points are actual endpoints
    // - consecutive off-curve points have implicit on-curve midpoints between them
    final bool allOriginalOffCurve = contour.every(
      (GlyphPoint p) => !p.onCurve,
    );
    final List<GlyphPoint> points = _expandImplicitOnCurve(contour);
    if (points.isEmpty) return;

    // When all original points are off-curve, the wrap midpoint (last element after
    // expansion = midpoint(contour.last, contour.first)) is the TrueType-spec starting point.
    int firstOn = allOriginalOffCurve
        ? points.length - 1
        : points.indexWhere((GlyphPoint p) => p.onCurve);
    if (firstOn == -1) {
      firstOn = 0;
    }

    final GlyphPoint start = points[firstOn];
    commands.add(MoveTo(start.x, start.y));

    int i = (firstOn + 1) % points.length;
    int count = 0;
    while (count < points.length) {
      final GlyphPoint p = points[i];
      if (p.onCurve) {
        commands.add(LineTo(p.x, p.y));
        i = (i + 1) % points.length;
        count++;
      } else {
        final GlyphPoint ctrl = p;
        i = (i + 1) % points.length;
        count++;
        final GlyphPoint next = points[i];
        if (next.onCurve) {
          commands.add(QuadTo(ctrl.x, ctrl.y, next.x, next.y));
          i = (i + 1) % points.length;
          count++;
        } else {
          final double midX = (ctrl.x + next.x) / 2.0;
          final double midY = (ctrl.y + next.y) / 2.0;
          commands.add(QuadTo(ctrl.x, ctrl.y, midX, midY));
          // next will be processed as control in next iteration
        }
      }
      if (i == firstOn) break;
    }

    commands.add(ClosePath());
  }

  List<GlyphPoint> _expandImplicitOnCurve(List<GlyphPoint> contour) {
    if (contour.isEmpty) return <GlyphPoint>[];
    final List<GlyphPoint> result = <GlyphPoint>[];
    for (int i = 0; i < contour.length; i++) {
      final GlyphPoint curr = contour[i];
      final GlyphPoint next = contour[(i + 1) % contour.length];
      result.add(curr);
      if (!curr.onCurve && !next.onCurve) {
        result.add(
          GlyphPoint((curr.x + next.x) / 2, (curr.y + next.y) / 2, true),
        );
      }
    }
    return result;
  }
}

// CFF (`CFF `-based) font implementation.
class _CffFont extends Font {
  _CffFont._({
    required CffFont cffFont,
    required super.head,
    required super.charToGlyph,
    required super.hmtx,
    required super.numGlyphs,
    required super.kernPairs,
    required super.resolvedAscender,
    required super.resolvedDescender,
    required super.resolvedLineGap,
    super.gsubTable,
    super.maxGlyphCacheSize,
    super.maxShapeCacheSize,
  }) : _cffFont = cffFont,
       super._();

  final CffFont _cffFont;

  @override
  List<PathCommand> _fetchRawCommands(int glyphId) {
    if (glyphId >= _numGlyphs) return const <PathCommand>[];
    if (glyphId >= _cffFont.charstrings.length) return const <PathCommand>[];
    final List<int> cs = _cffFont.charstrings[glyphId];
    return interpretCharstring(
      cs,
      1.0,
      0.0,
      globalSubrs: _cffFont.globalSubrs,
      localSubrs: _cffFont.localSubrsForGlyph(glyphId),
      defaultWidthX: _cffFont.defaultWidthXForGlyph(glyphId),
      nominalWidthX: _cffFont.nominalWidthXForGlyph(glyphId),
    );
  }
}
