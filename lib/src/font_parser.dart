/// High-level font parser that converts TrueType/OpenType font bytes into path commands.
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
import 'ligature_substitution.dart';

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
class Font {
  Font._({
    required HeadTable head,
    required HheaTable hhea,
    required Map<int, int> charToGlyph,
    required HmtxTable hmtx,
    required int numGlyphs,
    required Map<int, int> kernPairs,
    GsubTable? gsubTable,
    List<int>? locaOffsets,
    Uint8List? glyfData,
    CffFont? cffFont,
    int maxCacheSize = 256,
  }) : _head = head,
       _hhea = hhea,
       _charToGlyph = charToGlyph,
       _hmtx = hmtx,
       _numGlyphs = numGlyphs,
       _kernPairs = kernPairs,
       _gsubTable = gsubTable,
       _locaOffsets = locaOffsets,
       _glyfData = glyfData,
       _cffFont = cffFont,
       _glyphCache = SimpleLRUCache<int, List<PathCommand>>(maxCacheSize),
       _shapeCache = SimpleLRUCache<(int, double, bool), _GlyphShape>(
         maxCacheSize,
       );

  final HeadTable _head;
  final HheaTable _hhea;
  final Map<int, int> _charToGlyph;
  final HmtxTable _hmtx;
  final int _numGlyphs;

  // Glyph outline cache: stores parsed commands in font units keyed by glyph ID.
  // Bounded by maxCacheSize with LRU eviction.
  final SimpleLRUCache<int, List<PathCommand>> _glyphCache;

  // Shape cache: maps (glyphId, scale, normalizeToCubic) → _GlyphShape.
  // Bounded by maxCacheSize with LRU eviction.
  final SimpleLRUCache<(int, double, bool), _GlyphShape> _shapeCache;

  int _debugScaleOffsetCallCount = 0;
  int _debugShapeCacheHitCount = 0;

  /// Number of times `_applyScaleOffset` has been called since the last reset.
  @visibleForTesting
  int get debugScaleOffsetCallCount => _debugScaleOffsetCallCount;

  /// Resets [debugScaleOffsetCallCount] to zero.
  @visibleForTesting
  void resetDebugScaleOffsetCallCount() => _debugScaleOffsetCallCount = 0;

  /// Number of shape cache hits since this instance was created (or since the last reset).
  @visibleForTesting
  int get debugShapeCacheHitCount => _debugShapeCacheHitCount;

  /// Resets [debugShapeCacheHitCount] to zero.
  @visibleForTesting
  void resetDebugShapeCacheHitCount() => _debugShapeCacheHitCount = 0;

  /// Number of entries currently in the glyph outline cache.
  @visibleForTesting
  int get debugGlyphCacheSize => _glyphCache.getKeys().length;

  /// Whether [glyphId] has an entry in the glyph outline cache (does not affect LRU order).
  @visibleForTesting
  bool debugGlyphCacheContains(int glyphId) =>
      _glyphCache.getKeys().contains(glyphId);

  /// Total number of entries currently in the shape cache.
  @visibleForTesting
  int get debugShapeCacheTotalSize => _shapeCache.getKeys().length;

  /// The capacity limit configured for all internal caches.
  @visibleForTesting
  int get debugMaxCacheSize => _glyphCache.maxSize;

  // TrueType outline data (null for CFF fonts)
  final List<int>? _locaOffsets;
  final Uint8List? _glyfData;

  // CFF outline data (null for TrueType fonts)
  final CffFont? _cffFont;

  // Kerning pairs: key = (leftGlyphId << 16) | rightGlyphId, value = kern amount in design units.
  final Map<int, int> _kernPairs;

  // GSUB ligature substitution data (null if font has no GSUB table or no liga feature).
  final GsubTable? _gsubTable;

  /// Parses [fontBytes] and returns a [Font] ready to generate paths.
  ///
  /// Supports TrueType (`glyf`-based) and CFF (`CFF `-based) fonts.
  /// Throws [FontParseException] if the data is too short, the sfnt version is
  /// unsupported, a required table is missing, or neither outline format is present.
  ///
  /// [maxCacheSize] sets the maximum number of entries for each internal LRU cache
  /// (`_glyphCache`, `_shapeCache`). Defaults to 256. Entries are evicted in
  /// least-recently-used order when the limit is reached.
  static Font parse(Uint8List fontBytes, {int maxCacheSize = 256}) {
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

    final Map<int, int> charToGlyph = _parseCmapTable(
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
      }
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
        maxCacheSize: maxCacheSize,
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
        maxCacheSize: maxCacheSize,
      );
    } else {
      throw FontParseException(
        'Font has no supported outline table: expected "glyf"+"loca" (TrueType) or "CFF " (OTF).',
      );
    }
  }

  static Font _parseTrueTypeFont({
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
    GsubTable? gsubTable,
    int maxCacheSize = 256,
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

    return Font._(
      head: head,
      hhea: hhea,
      charToGlyph: charToGlyph,
      hmtx: hmtx,
      numGlyphs: numGlyphs,
      kernPairs: kernPairs,
      gsubTable: gsubTable,
      locaOffsets: locaOffsets,
      glyfData: glyfData,
      maxCacheSize: maxCacheSize,
    );
  }

  static Font _parseCffFont({
    required BinaryReader reader,
    required TableEntry cffEntry,
    required HeadTable head,
    required HheaTable hhea,
    required Map<int, int> charToGlyph,
    required HmtxTable hmtx,
    required int numGlyphs,
    required Map<int, int> kernPairs,
    GsubTable? gsubTable,
    int maxCacheSize = 256,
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
    return Font._(
      head: head,
      hhea: hhea,
      charToGlyph: charToGlyph,
      hmtx: hmtx,
      numGlyphs: numGlyphs,
      kernPairs: kernPairs,
      gsubTable: gsubTable,
      cffFont: cffFont,
      maxCacheSize: maxCacheSize,
    );
  }

  // [reader] must already be sliced to the cmap table's declared length.
  // All offsets used here are table-relative.
  // Throws [FontParseException] when reader.length < 4 (preflight), when a
  // mandatory field cannot be read, or when no supported subtable is found
  // and numSubtables > 0. Returns an empty map when numSubtables == 0.
  //
  // Selection priority (highest first):
  //   1. platform 3 / encoding 10 / format 12  (Windows Full Unicode)
  //   2. platform 0               / format 12  (Unicode Full)
  //   3. platform 3 / encoding 1  / format 4   (Windows BMP Unicode)
  //   4. platform 0               / format 4   (Unicode BMP)
  static Map<int, int> _parseCmapTable(BinaryReader reader) {
    if (reader.length < 4) {
      throw FontParseException(
        'cmap table too short: need 4 bytes for version and numSubtables, '
        'got ${reader.length}.',
      );
    }
    reader.readUint16(); // version
    final int numSubtables = reader.readUint16();

    if (reader.length < 4 + numSubtables * 8) {
      throw FontParseException(
        'cmap table too short for $numSubtables encoding records: '
        'need ${4 + numSubtables * 8} bytes, have ${reader.length}.',
      );
    }

    // Priority slots: index 0 = highest priority, 3 = lowest.
    // Each slot stores an offset once a candidate is found.
    final List<int?> best = <int?>[null, null, null, null];

    for (int i = 0; i < numSubtables; i++) {
      final int platformId = reader.readUint16();
      final int encodingId = reader.readUint16();
      final int subtableOffset = reader.readUint32();

      // Skip out-of-bounds offsets — a corrupt record shouldn't abort the scan.
      if (subtableOffset + 2 > reader.length) continue;

      // Peek at the format number before committing to this subtable.
      final int format = reader.readUint16At(subtableOffset);
      if (format != 4 && format != 12) continue;

      // Assign to the appropriate priority slot (keep first match per slot).
      if (platformId == 3 && encodingId == 10 && format == 12) {
        best[0] ??= subtableOffset;
      } else if (platformId == 0 && format == 12) {
        best[1] ??= subtableOffset;
      } else if (platformId == 3 && encodingId == 1 && format == 4) {
        best[2] ??= subtableOffset;
      } else if (platformId == 0 && format == 4) {
        best[3] ??= subtableOffset;
      }
    }

    // Pick the highest-priority candidate.
    int? selectedOffset;
    int? selectedFormat;
    for (int slot = 0; slot < best.length; slot++) {
      if (best[slot] != null) {
        selectedOffset = best[slot];
        selectedFormat = slot < 2 ? 12 : 4;
        break;
      }
    }

    if (selectedOffset == null) {
      if (numSubtables == 0) return <int, int>{};
      throw FontParseException(
        'No supported cmap subtable found '
        '(need format 4 or 12 on platform 0 or 3).',
      );
    }

    reader.seek(selectedOffset);
    if (selectedFormat == 4) {
      return parseCmapFormat4(reader);
    } else {
      return parseCmapFormat12(reader);
    }
  }

  /// Number of design units per em square.
  double get unitsPerEm => _head.unitsPerEm.toDouble();

  /// Typographic ascender in design units.
  double get ascender => _hhea.ascender.toDouble();

  /// Typographic descender in design units (typically negative).
  double get descender => _hhea.descender.toDouble();

  /// Typographic line gap in design units.
  double get lineGap => _hhea.lineGap.toDouble();

  /// Returns the typographic metrics for this font.
  FontMetrics get metrics => FontMetrics(
    unitsPerEm: _head.unitsPerEm.toDouble(),
    ascender: _hhea.ascender.toDouble(),
    descender: _hhea.descender.toDouble(),
  );

  /// Returns the advance width and typographic metrics of [text] at [fontSize] points
  /// without emitting path commands.
  ///
  /// Useful for layout calculations such as line-width measurement before word-wrap.
  /// When [kerning] is `true` (the default), kern pair adjustments are included.
  /// When [ligatures] is `true` (the default), GSUB substitutions are applied before measuring.
  TextMeasurement measureText(
    String text, {
    required double fontSize,
    bool kerning = true,
    bool ligatures = true,
  }) {
    if (!fontSize.isFinite || fontSize <= 0.0) {
      throw ArgumentError.value(
        fontSize,
        'fontSize',
        'must be finite and positive',
      );
    }
    final double scale = fontSize / _head.unitsPerEm.toDouble();
    final double ascent = _hhea.ascender * scale;
    final double descent = _hhea.descender * scale;
    if (text.isEmpty) {
      return TextMeasurement(width: 0.0, ascent: ascent, descent: descent);
    }
    double totalWidth = 0.0;

    final List<int> glyphIds = _resolveGlyphIds(text, ligatures: ligatures);
    for (int i = 0; i < glyphIds.length; i++) {
      final int glyphId = glyphIds[i];
      if (kerning && i > 0) {
        final int prevGlyphId = glyphIds[i - 1];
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
  /// Ligature glyphs (e.g. "fi" → one entry) have a [GlyphPathResult.sourceText]
  /// spanning all substituted characters.
  ///
  /// Commands are in glyph-local coordinates (origin at 0, 0 per glyph).
  /// Use [GlyphPathResult.positionX] to obtain each glyph's absolute offset in
  /// the text line, or access the pre-composed [TextPathResult.commands] getter.
  ///
  /// **fontSize behaviour:**
  /// - When [fontSize] is a non-null `double`, all coordinate values
  ///   (commands, [GlyphPathResult.positionX], [GlyphPathResult.advanceWidth],
  ///   [GlyphPathResult.bounds]) are multiplied by `fontSize / unitsPerEm`.
  /// - When [fontSize] is `null`, coordinates are returned in raw font design
  ///   units (scale factor = 1.0). This is intended for layout engines and
  ///   morphing workflows that need scale-independent shape data.
  /// - Passing `fontSize: 1.0` yields em-normalized (0..1) coordinates because
  ///   the scale factor equals `1.0 / unitsPerEm`.
  ///
  /// When [normalizeToCubic] is `true` (the default), all [QuadTo] commands are
  /// converted to geometrically equivalent [CubicTo] commands using the
  /// 2/3-interpolation formula, making TrueType and CFF output type-uniform.
  /// Pass `normalizeToCubic: false` to retain the original quadratic commands.
  TextPathResult generateGlyphPaths(
    String text, {
    double? fontSize,
    bool kerning = true,
    bool ligatures = true,
    bool normalizeToCubic = true,
  }) {
    if (fontSize != null && (!fontSize.isFinite || fontSize <= 0.0)) {
      throw ArgumentError.value(
        fontSize,
        'fontSize',
        'must be finite and positive',
      );
    }
    final double scale = fontSize != null
        ? fontSize / _head.unitsPerEm.toDouble()
        : 1.0;

    if (text.isEmpty) {
      return TextPathResult(
        glyphs: const <GlyphPathResult>[],
        unitsPerEm: _head.unitsPerEm.toDouble(),
        ascender: _hhea.ascender.toDouble(),
        descender: _hhea.descender.toDouble(),
        scale: scale,
      );
    }
    final List<GlyphPathResult> results = <GlyphPathResult>[];
    double cursorX = 0.0;

    final List<({int glyphId, String sourceText})> glyphsWithSource =
        _resolveGlyphIdsWithSource(text, ligatures: ligatures);

    final Uint8List? glyfData = _glyfData;
    final BinaryReader? sharedReader = glyfData != null
        ? BinaryReader(glyfData)
        : null;

    for (int i = 0; i < glyphsWithSource.length; i++) {
      final int glyphId = glyphsWithSource[i].glyphId;
      final String sourceText = glyphsWithSource[i].sourceText;

      int kernValue = 0;
      if (kerning && i > 0) {
        final int prevGlyphId = glyphsWithSource[i - 1].glyphId;
        kernValue = _kernPairs[(prevGlyphId << 16) | glyphId] ?? 0;
        cursorX += kernValue * scale;
      }

      final List<Contour> contours;
      final GlyphBounds bounds;

      final _GlyphShape? cached = _lookupShapeCache(
        glyphId,
        scale,
        normalizeToCubic,
      );
      if (cached != null) {
        _debugShapeCacheHitCount++;
        contours = cached.contours;
        bounds = cached.bounds;
      } else {
        final List<PathCommand> rawCommands = _buildRawScaledCommands(
          glyphId,
          scale,
          sharedReader,
        );

        final _GlyphShape built = _buildGlyphShape(
          rawCommands,
          normalizeToCubic,
        );
        contours = built.contours;
        bounds = built.bounds;
        _writeShapeCache(glyphId, scale, normalizeToCubic, (
          contours: contours,
          bounds: bounds,
        ));
      }

      final double glyphAdvance = _hmtx.advanceWidthForGlyph(glyphId) * scale;
      final double advanceWidth = glyphAdvance;

      results.add(
        GlyphPathResult(
          contours: contours,
          positionX: cursorX,
          advanceWidth: advanceWidth,
          bounds: bounds,
          sourceText: sourceText,
        ),
      );

      cursorX += glyphAdvance;
    }

    return TextPathResult(
      glyphs: results,
      unitsPerEm: _head.unitsPerEm.toDouble(),
      ascender: _hhea.ascender.toDouble(),
      descender: _hhea.descender.toDouble(),
      scale: scale,
    );
  }

  _GlyphShape? _lookupShapeCache(int glyphId, double scale, bool normalize) =>
      _shapeCache.get((glyphId, scale, normalize));

  void _writeShapeCache(
    int glyphId,
    double scale,
    bool normalize,
    _GlyphShape shape,
  ) {
    _shapeCache.set((glyphId, scale, normalize), shape);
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

    // Inline shoelace tracking for winding + signedArea.
    double? firstX, firstY, prevX, prevY;
    double shoelaceSum = 0.0;
    double curX = 0.0, curY = 0.0;

    void addToShoelace(double x, double y) {
      if (prevX != null) {
        shoelaceSum += prevX! * y - x * prevY!;
      }
      prevX = x;
      prevY = y;
    }

    void flushContour() {
      if (current.isEmpty || current.first is! MoveTo) {
        current = <PathCommand>[];
        firstX = null;
        firstY = null;
        prevX = null;
        prevY = null;
        shoelaceSum = 0.0;
        return;
      }
      if (prevX != null && firstX != null) {
        shoelaceSum += prevX! * firstY! - firstX! * prevY!;
      }
      final double area = shoelaceSum / 2.0;
      contours.add(
        Contour(
          commands: List<PathCommand>.unmodifiable(current),
          winding: shoelaceSum >= 0
              ? WindingDirection.clockwise
              : WindingDirection.counterClockwise,
          signedArea: area,
        ),
      );
      current = <PathCommand>[];
      firstX = null;
      firstY = null;
      prevX = null;
      prevY = null;
      shoelaceSum = 0.0;
    }

    for (final PathCommand cmd in rawCommands) {
      if (cmd is MoveTo) {
        if (current.isNotEmpty) {
          flushContour();
        }
        current.add(cmd);
        updateBounds(cmd.x, cmd.y);
        firstX = cmd.x;
        firstY = cmd.y;
        prevX = cmd.x;
        prevY = cmd.y;
        curX = cmd.x;
        curY = cmd.y;
      } else if (cmd is LineTo) {
        current.add(cmd);
        updateBounds(cmd.x, cmd.y);
        addToShoelace(cmd.x, cmd.y);
        curX = cmd.x;
        curY = cmd.y;
      } else if (cmd is QuadTo) {
        if (normalizeToCubic) {
          final double c1x = curX + 2.0 * (cmd.controlX - curX) / 3.0;
          final double c1y = curY + 2.0 * (cmd.controlY - curY) / 3.0;
          final double c2x = cmd.x + 2.0 * (cmd.controlX - cmd.x) / 3.0;
          final double c2y = cmd.y + 2.0 * (cmd.controlY - cmd.y) / 3.0;
          current.add(CubicTo(c1x, c1y, c2x, c2y, cmd.x, cmd.y));
          updateBounds(c1x, c1y);
          updateBounds(c2x, c2y);
        } else {
          current.add(cmd);
          updateBounds(cmd.controlX, cmd.controlY);
        }
        updateBounds(cmd.x, cmd.y);
        addToShoelace(cmd.x, cmd.y);
        curX = cmd.x;
        curY = cmd.y;
      } else if (cmd is CubicTo) {
        current.add(cmd);
        updateBounds(cmd.control1X, cmd.control1Y);
        updateBounds(cmd.control2X, cmd.control2Y);
        updateBounds(cmd.x, cmd.y);
        addToShoelace(cmd.x, cmd.y);
        curX = cmd.x;
        curY = cmd.y;
      } else if (cmd is ClosePath) {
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

  List<int> _resolveGlyphIds(String text, {required bool ligatures}) {
    final List<int> runes = text.runes.toList();
    final List<int> glyphIds = runes
        .map((int r) => _charToGlyph[r] ?? 0)
        .toList();
    return applyLigatures(glyphIds, _gsubTable, enabled: ligatures);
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
    while (i < glyphIds.length) {
      final int firstGlyph = glyphIds[i];
      int? replacementGlyph;
      int matchLength = 1;

      for (final GsubLookup lookup in gsub.lookups) {
        final List<LigatureRule>? rules = lookup.ligatureSets[firstGlyph];
        if (rules == null) continue;
        for (final LigatureRule rule in rules) {
          final int totalLength = 1 + rule.components.length;
          if (totalLength <= matchLength) continue;
          if (i + totalLength > glyphIds.length) continue;
          bool matches = true;
          for (int c = 0; c < rule.components.length; c++) {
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

  List<PathCommand> _buildRawScaledCommands(
    int glyphId,
    double scale,
    BinaryReader? reader,
  ) {
    if (glyphId >= _numGlyphs) return const <PathCommand>[];

    final CffFont? cff = _cffFont;
    if (cff != null) {
      if (glyphId >= cff.charstrings.length) return const <PathCommand>[];

      List<PathCommand> fontUnitCmds;
      final List<PathCommand>? cachedFontUnit = _glyphCache.get(glyphId);
      if (cachedFontUnit != null) {
        fontUnitCmds = cachedFontUnit;
      } else {
        final List<int> cs = cff.charstrings[glyphId];
        fontUnitCmds = interpretCharstring(
          cs,
          1.0,
          0.0,
          globalSubrs: cff.globalSubrs,
          localSubrs: cff.localSubrsForGlyph(glyphId),
          defaultWidthX: cff.defaultWidthXForGlyph(glyphId),
          nominalWidthX: cff.nominalWidthXForGlyph(glyphId),
        );
        _glyphCache.set(glyphId, fontUnitCmds);
      }
      return _applyScaleOffset(fontUnitCmds, scale, 0.0);
    } else {
      final List<PathCommand> cmds = <PathCommand>[];
      _renderTrueTypeGlyph(
        commands: cmds,
        reader: reader!,
        glyphId: glyphId,
        offsetX: 0.0,
        scale: scale,
        a: 1.0,
        b: 0.0,
        c: 0.0,
        d: 1.0,
        dx: 0.0,
        dy: 0.0,
        visited: <int>{},
        depth: 0,
      );
      return cmds;
    }
  }

  void _renderTrueTypeGlyph({
    required List<PathCommand> commands,
    required BinaryReader reader,
    required int glyphId,
    required double offsetX,
    required double scale,
    required double a,
    required double b,
    required double c,
    required double d,
    required double dx,
    required double dy,
    required Set<int> visited,
    int depth = 0,
  }) {
    if (depth > ResourceLimits.maxCompositeDepth) {
      throw FontParseException(
        'Composite glyph nesting depth $depth exceeds maximum of '
        '${ResourceLimits.maxCompositeDepth}.',
      );
    }
    if (visited.contains(glyphId) || glyphId >= _numGlyphs) return;
    visited.add(glyphId);

    final List<int> locaOffsets = _locaOffsets!;
    final int start = locaOffsets[glyphId];
    final int end = locaOffsets[glyphId + 1];
    if (start == end) {
      visited.remove(glyphId);
      return;
    }
    if (start > end) {
      throw FontParseException(
        'Glyph $glyphId: loca offset range is descending (start=$start > end=$end), '
        'indicating corrupt font data.',
      );
    }

    if (start > reader.length || end > reader.length) {
      throw FontParseException(
        'Glyph $glyphId: loca offset range $start..$end exceeds glyf '
        'data length ${reader.length}.',
      );
    }

    final List<PathCommand>? fontUnitCached = _glyphCache.get(glyphId);
    if (fontUnitCached != null) {
      commands.addAll(
        _applyScaleOffset(
          fontUnitCached,
          scale,
          offsetX,
          a: a,
          b: b,
          c: c,
          d: d,
          dx: dx,
          dy: dy,
        ),
      );
      visited.remove(glyphId);
      return;
    }

    final GlyphData glyph;
    try {
      glyph = parseGlyph(reader.slice(start, end - start));
    } on RangeError {
      throw FontParseException(
        'Glyph $glyphId: data extends past declared loca range $start..$end.',
      );
    }

    if (glyph is SimpleGlyph) {
      final List<PathCommand> fontUnitCmds = _parseSimpleGlyphToFontUnits(
        glyph,
      );
      _glyphCache.set(glyphId, fontUnitCmds);
      commands.addAll(
        _applyScaleOffset(
          fontUnitCmds,
          scale,
          offsetX,
          a: a,
          b: b,
          c: c,
          d: d,
          dx: dx,
          dy: dy,
        ),
      );
    } else if (glyph is CompositeGlyph) {
      // Skip caching for composite glyphs; components are cached independently.
      for (final CompositeComponent comp in glyph.components) {
        // Compose current accumulated transform with component's transform.
        // Matrix multiplication: current × comp
        final double newA = a * comp.a + c * comp.b;
        final double newB = b * comp.a + d * comp.b;
        final double newC = a * comp.c + c * comp.d;
        final double newD = b * comp.c + d * comp.d;
        // Apply current matrix to component's translation offset
        final double newDx = dx + a * comp.dx + c * comp.dy;
        final double newDy = dy + b * comp.dx + d * comp.dy;

        _renderTrueTypeGlyph(
          commands: commands,
          reader: reader,
          glyphId: comp.glyphIndex,
          offsetX: offsetX,
          scale: scale,
          a: newA,
          b: newB,
          c: newC,
          d: newD,
          dx: newDx,
          dy: newDy,
          visited: visited,
          depth: depth + 1,
        );
      }
    }

    visited.remove(glyphId);
  }

  // Contour-to-command conversion in font units (scale=1, offsetX=0, identity matrix).
  List<PathCommand> _parseSimpleGlyphToFontUnits(SimpleGlyph glyph) {
    final List<PathCommand> cmds = <PathCommand>[];
    for (final List<GlyphPoint> contour in glyph.contours) {
      _contourToCommands(cmds, contour, 0.0, 1.0);
    }
    return cmds;
  }

  // Transforms font-unit commands to render coordinates.
  // Applies composite matrix (a,b,c,d,dx,dy) followed by scale and offsetX.
  // For CFF (no matrix) call with defaults; for TrueType pass the component matrix.
  List<PathCommand> _applyScaleOffset(
    List<PathCommand> cmds,
    double scale,
    double offsetX, {
    double a = 1.0,
    double b = 0.0,
    double c = 0.0,
    double d = 1.0,
    double dx = 0.0,
    double dy = 0.0,
  }) {
    _debugScaleOffsetCallCount++;
    return cmds.map((PathCommand cmd) {
      if (cmd is MoveTo) {
        final double nx = a * cmd.x + c * cmd.y + dx;
        final double ny = b * cmd.x + d * cmd.y + dy;
        return MoveTo(offsetX + nx * scale, ny * scale);
      } else if (cmd is LineTo) {
        final double nx = a * cmd.x + c * cmd.y + dx;
        final double ny = b * cmd.x + d * cmd.y + dy;
        return LineTo(offsetX + nx * scale, ny * scale);
      } else if (cmd is QuadTo) {
        final double ncx = a * cmd.controlX + c * cmd.controlY + dx;
        final double ncy = b * cmd.controlX + d * cmd.controlY + dy;
        final double nx = a * cmd.x + c * cmd.y + dx;
        final double ny = b * cmd.x + d * cmd.y + dy;
        return QuadTo(
          offsetX + ncx * scale,
          ncy * scale,
          offsetX + nx * scale,
          ny * scale,
        );
      } else if (cmd is CubicTo) {
        final double nc1x = a * cmd.control1X + c * cmd.control1Y + dx;
        final double nc1y = b * cmd.control1X + d * cmd.control1Y + dy;
        final double nc2x = a * cmd.control2X + c * cmd.control2Y + dx;
        final double nc2y = b * cmd.control2X + d * cmd.control2Y + dy;
        final double nx = a * cmd.x + c * cmd.y + dx;
        final double ny = b * cmd.x + d * cmd.y + dy;
        return CubicTo(
          offsetX + nc1x * scale,
          nc1y * scale,
          offsetX + nc2x * scale,
          nc2y * scale,
          offsetX + nx * scale,
          ny * scale,
        );
      }
      return cmd; // ClosePath has no coordinates
    }).toList();
  }

  void _contourToCommands(
    List<PathCommand> commands,
    List<GlyphPoint> contour,
    double offsetX,
    double scale,
  ) {
    if (contour.isEmpty) return;

    // TrueType quadratic curve decomposition:
    // - on-curve points are actual endpoints
    // - consecutive off-curve points have implicit on-curve midpoints between them
    final List<GlyphPoint> points = _expandImplicitOnCurve(contour);
    if (points.isEmpty) return;

    // Find first on-curve point as starting point
    int firstOn = points.indexWhere((GlyphPoint p) => p.onCurve);
    if (firstOn == -1) {
      // All off-curve: use midpoint of first two as start
      firstOn = 0;
    }

    final GlyphPoint start = points[firstOn];
    commands.add(MoveTo(offsetX + start.x * scale, start.y * scale));

    int i = (firstOn + 1) % points.length;
    int count = 0;
    while (count < points.length) {
      final GlyphPoint p = points[i];
      if (p.onCurve) {
        commands.add(LineTo(offsetX + p.x * scale, p.y * scale));
        i = (i + 1) % points.length;
        count++;
      } else {
        // Quadratic curve: collect off-curve points
        final GlyphPoint ctrl = p;
        i = (i + 1) % points.length;
        count++;
        final GlyphPoint next = points[i];
        if (next.onCurve) {
          commands.add(
            QuadTo(
              offsetX + ctrl.x * scale,
              ctrl.y * scale,
              offsetX + next.x * scale,
              next.y * scale,
            ),
          );
          i = (i + 1) % points.length;
          count++;
        } else {
          // Implicit on-curve between two off-curve points
          final double midX = (ctrl.x + next.x) / 2.0;
          final double midY = (ctrl.y + next.y) / 2.0;
          commands.add(
            QuadTo(
              offsetX + ctrl.x * scale,
              ctrl.y * scale,
              offsetX + midX * scale,
              midY * scale,
            ),
          );
          // next will be processed as control in next iteration
        }
      }
      if (i == firstOn) break;
    }

    commands.add(ClosePath());
  }

  // Validates that [offset]..[offset+length] lies within [bufferLength].
  // Throws [FontParseException] if the range is out of bounds.
  static void _validateTableRange(
    String tag,
    int offset,
    int length,
    int bufferLength,
  ) {
    if (offset > bufferLength || offset + length > bufferLength) {
      throw FontParseException(
        'Table "$tag": offset $offset + length $length exceeds font buffer '
        'size $bufferLength.',
      );
    }
  }

  List<GlyphPoint> _expandImplicitOnCurve(List<GlyphPoint> contour) {
    if (contour.isEmpty) return <GlyphPoint>[];
    final List<GlyphPoint> result = <GlyphPoint>[];
    for (int i = 0; i < contour.length; i++) {
      final GlyphPoint curr = contour[i];
      final GlyphPoint next = contour[(i + 1) % contour.length];
      result.add(curr);
      if (!curr.onCurve && !next.onCurve) {
        // Insert implicit on-curve midpoint
        result.add(
          GlyphPoint((curr.x + next.x) / 2, (curr.y + next.y) / 2, true),
        );
      }
    }
    return result;
  }
}
