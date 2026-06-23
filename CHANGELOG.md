# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-06-05

### Added

**Core parsing**
- **TrueType glyph parsing** — `glyf`/`loca` table support for `.ttf` files
- **CFF/OpenType glyph parsing** — compact font format outline support for `.otf` files, including flex drawing operators (`hflex`, `flex`, `hflex1`, `flex1`)
- **cmap format 4 & 12** — Unicode character-to-glyph mapping with priority-based subtable selection
- **OS/2 table parsing** — typographic metrics (`sTypoAscender`, `sTypoDescender`, `sTypoLineGap`) resolved from the `USE_TYPO_METRICS` flag when set, falling back to `hhea` values; exposed as `Font.ascender`, `Font.descender`, and `Font.lineGap`

**Layout & measurement**
- **`TextMeasurement` value class** — immutable result of `measureText()` with `width`, `ascent`, and `descent` (all in scaled pixels at the requested font size)
- **`measureText`** — returns a `TextMeasurement` without generating path data
- **`Font.metrics`** — returns a `FontMetrics` (`unitsPerEm`, `ascender`, `descender`) without generating paths
- **Kerning** — `kern` table (format 0) and GPOS pair-adjustment support
- **Ligature substitution** — GSUB `liga` feature (e.g. `fi` → fi-ligature)
- **Multi-line layout with word-wrap** — `TextLayout` wraps text at a configurable `maxWidth`; word-wrap decisions use full-string kerning measurement
- **Text alignment** — `TextAlign.left`, `TextAlign.center`, and `TextAlign.right`

**Path data**
- **Sealed `PathCommand` hierarchy** — `MoveTo`, `LineTo`, `QuadTo`, `CubicTo`, `ClosePath`
- **`normalizeToCubic`** — converts all `QuadTo` to `CubicTo` for uniform TTF/OTF output; enables cross-format glyph morphing
- **Per-glyph access** — `generateGlyphPaths()` returns one `GlyphPathResult` per rendered glyph with glyph-local `commands`, tight `bounds` (computed from Bézier curve extrema), `advanceWidth`, `positionX`, `contours`, and `sourceText`
- **`Font.generateRawGlyphPaths`** — returns `TextPathResult` in design-unit coordinates (scale = 1.0); intended for layout engines and morphing workflows
- **Contour decomposition** — `GlyphPathResult.contours` is a `List<Contour>` where each `Contour` holds its `commands`, `WindingDirection`, and `signedArea` (shoelace / 2)
- **`splitIntoContours`** — top-level function that splits any `List<PathCommand>` into `List<Contour>`, supporting both closed and open sub-paths

**Contour manipulation**
- **`Contour.flipY()`** — returns a new `Contour` with Y coordinates negated and `winding` flipped; use instead of `PathCommandListTransform.flipY()` to keep winding and signed area consistent
- **`Contour.reversed()`** — returns a new `Contour` tracing the same closed outline in the opposite direction; swaps `CubicTo` control points and flips `winding`
- **`Contour.rotated(int shift)`** — shifts the start vertex of a closed outline by `shift` on-curve vertices without changing shape or winding
- **`PathCommandListTransform`** — extension on `List<PathCommand>` exposing `translate(dx, dy)`, `scale(factor)`, and `flipY()`

**Export**
- **SVG path data** — `TextPathResult.toSvgPathData()` returns an SVG `d` attribute string
- **PDF content stream** — `TextPathResult.toPdfContentStream()` emits PDF path operators (PDF 1.7 §8.5.2); quadratic curves are automatically elevated to cubic
- **JSON** — `TextPathResult.toJson()` serialises all commands to `List<Map<String, dynamic>>`
- **Flutter `ui.Path`** — `TextPathResult.toUiPath()` via conditional export; stub provided for Pure Dart environments

**Caching**
- **Dual-cache with independent size controls** — glyph-outline cache (`maxGlyphCacheSize`, default 256) and shape cache (`maxShapeCacheSize`, default 256) backed by `cacherine` with LRU eviction; configured via `Font.parse(maxGlyphCacheSize: N, maxShapeCacheSize: M)`

**Examples**
- Six runnable examples covering basic usage, SVG, PDF, multi-line layout, JSON, and Flutter Canvas integration

**Fuzz testing**
- `test/fuzz/` — self-contained random-mutation fuzz harness with no external dependencies; targets the whole-font entry point (`Font.parse`) and nine isolated table parsers (cmap, glyf/loca, head, hmtx, kern, GPOS, GSUB, CFF)
- `test/fuzz/helpers.dart` — shared `runFuzzTarget` helper with `Stopwatch`-bounded loop, `FontParseException`-swallow policy, and automatic crash reproducer saving
- `test/fuzz/corpus/` — seed corpus derived from existing binary test fixtures; crash reproducers are written here and re-checked on every run
- `.github/workflows/fuzz.yml` — CI job running all fuzz targets (60 s on PR/push, 600 s on scheduled runs); uploads the corpus as an artifact on failure

### Fixed

- **`GlyphBounds` now computed from Bézier curve extrema** — previously the bounding box was derived from raw control points, which overestimates bounds for curves that bulge beyond their endpoints
- **`TextLayout` ascender and descender scaling** — both values are now correctly scaled to pixel units at the requested font size; previously they were returned in raw design units
- **CFF `hhcurveto`/`vvcurveto` multi-group sequences** — loop unification corrects rendering of multi-group sequences that start with a leading delta value
- **GSUB shared-reference bug** — mutating one glyph's ligature set via `ifAbsent` no longer corrupts ligature sets for other glyphs that share the same underlying list
- **`advanceWidthForGlyph` out-of-range fallback** — glyph IDs beyond `numberOfHMetrics` now correctly fall back to the `.notdef` advance width as specified by the OpenType spec
- **GPOS PairPos Format 2 `cellSize = 0` guard** — a subtable whose value-record size is zero no longer causes a division-by-zero during matrix iteration

### Security

- **`Font.parse()` preflight** — validates the sfnt magic bytes and all required tables (`head`, `hhea`, `maxp`, `cmap`, `hmtx`) before any further parsing; unsupported sfnt versions are rejected immediately
- **`BinaryReader.slice()`** — every table parser receives a reader scoped to the table's declared byte range, making cross-table reads structurally impossible
- **`FontParseException`** — all structural errors (`RangeError`, `ArgumentError`) are caught and re-raised as a single typed exception with a descriptive message and optional byte offset
- **`ResourceLimits`** — abstract class of `static const` hard caps enforced throughout parsing:
  - `maxTables` (64), `maxGlyphs` (65535)
  - `maxCompositeDepth` (8), `maxCompositeComponents` (64) — composite glyph nesting and component count
  - `maxContoursPerGlyph` (256), `maxPointsPerGlyph` (32768) — TrueType outline geometry
  - `maxCmapIterations` (65536) — format 4 segment expansion
  - `maxCmapGroups` (10000), `maxCmapFormat12Span` (1114112) — format 12 group count and cumulative code-point span
  - `maxKernPairs` (65535), `maxGposPairs` (65535), `maxGposMatrixCells` (65535) — kern and GPOS pair data
  - `maxCoverageGlyphs` (65535), `maxClassDefEntries` (65535) — GPOS Coverage/ClassDef expansion
  - `maxLigaRules` (10000), `maxLigatureComponentCount` (16) — GSUB ligature table size
  - `maxCffSubrDepth` (10), `maxCffStackDepth` (513) — CFF Type 2 subroutine nesting and operand stack
  - `maxInputTextLength` (4096 UTF-16 code units) — throws `ArgumentError` before any parsing on oversized input
- **Composite glyph cycle detection** — `Font` detects circular component references during composite glyph resolution and throws `FontParseException`; previously a crafted font could cause infinite recursion
- **cmap format 4 DoS guard** — `segCountX2` validated to be even; `length` checked against the minimum size for the four segment arrays before any read; cumulative iteration count bounded by `maxCmapIterations`
- **cmap format 12 DoS guard** — group count bounded by `maxCmapGroups` before allocation; cumulative code-point span bounded by `maxCmapFormat12Span` (prevents CPU exhaustion from overlapping groups); total character map entries bounded by `maxGlyphs`
- **CFF INDEX validation** — `offSize` validated to be in [1, 4] before reading any INDEX data; offsets using the invalid 1-based encoding are rejected
- **CFF FDSelect Format 3 sentinel** — range boundaries are validated for strict monotonic order; a non-monotonic sentinel triggers `FontParseException`
- **CFF charstring interpreter** — multi-byte number encodings (byte 28, byte 255, bytes 247–254) checked for sufficient remaining bytes; byte position verified to advance each iteration (stalled iteration → `FontParseException`); subroutine call depth capped at `maxCffSubrDepth`; operand stack depth capped at `maxCffStackDepth`
- **GPOS Non-Fatal boundary** — all GPOS parse errors are caught and swallowed; GPOS kerning is silently disabled on malformed data rather than aborting font load
- **GSUB Non-Fatal boundary** — GSUB parse failures disable ligatures without propagating to the caller; only `FontParseException` and `RangeError` are caught (other exceptions propagate)
- **kern table bounds** — at least 4 bytes required before reading the table header; each subtable requires at least 6 bytes; subtables with `length < 6` are rejected; cumulative pair count bounded by `maxKernPairs`
- **loca offset validation** — every offset is checked to fall within the `glyf` table's byte range; descending offsets (negative glyph size) are rejected
- **glyf SimpleGlyph flag consistency** — flag array length and on-curve point consistency validated during outline parsing
- **Dependency audit** — `cacherine 2.4.0` and its transitive dependency `synchronized 3.4.0+1` have no known advisories as of 2026-06-17; see [SECURITY.md](SECURITY.md)
- **`SECURITY.md`** added — vulnerability reporting instructions and full dependency audit record

[1.0.0]: https://github.com/CrossApplication/glyph_path/releases/tag/v1.0.0
