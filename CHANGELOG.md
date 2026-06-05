# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-06-05

### Added

- **`TextMeasurement` value class** — new immutable class with `width`, `ascent`, and `descent` fields (all scaled pixels at the requested font size)
- **TrueType glyph parsing** — `glyf`/`loca` table support for `.ttf` files
- **CFF/OpenType glyph parsing** — compact font format outline support for `.otf` files
- **cmap format 4 & 12** — Unicode character-to-glyph mapping with priority-based subtable selection
- **Kerning** — `kern` table (format 0) and GPOS pair-adjustment support
- **Ligature substitution** — GSUB `liga` feature (e.g. `fi` → fi-ligature)
- **Multi-line layout with word-wrap** — `TextLayout` wraps text at a configurable `maxWidth`
- **Text alignment** — `TextAlign.left`, `TextAlign.center`, and `TextAlign.right`
- **`measureText`** — returns the advance width of a string without generating path data; result type is `TextMeasurement` with `width`, `ascent`, and `descent` (scaled pixels)
- **Sealed `PathCommand` hierarchy** — `MoveTo`, `LineTo`, `QuadTo`, `CubicTo`, `ClosePath`
- **`normalizeToCubic`** — converts all `QuadTo` to `CubicTo` for uniform TTF/OTF output
- **Per-glyph access** — `GlyphPathResult` with per-glyph commands, bounds, advance width, and `positionX`
- **Contour decomposition** — `splitIntoContours()` with `WindingDirection` and signed area via shoelace formula
- **Font metrics** — `Font.metrics` returns `FontMetrics` without generating paths
- **SVG path data export** — `TextPathResult.toSvgPathData()`
- **PDF content stream export** — `TextPathResult.toPdfContentStream()`
- **JSON export** — `TextPathResult.toJson()`
- **Flutter `ui.Path` export** — `TextPathResult.toUiPath()` via conditional export; stub provided for Pure Dart environments
- **Dual-cache with independent size controls** — glyph-outline cache (`maxGlyphCacheSize`, default 256) and shape cache (`maxShapeCacheSize`, default 256) backed by `cacherine` with LRU eviction; `Font.parse(maxGlyphCacheSize: N, maxShapeCacheSize: M)`
- **`Font.generateRawGlyphPaths`** — returns `TextPathResult` with `scale == 1.0` (design-unit coordinates); intended for layout engines and morphing workflows
- Six runnable examples covering ASCII, CJK, kerning/ligatures, multi-line layout, PDF, and JSON export

### Security

- `Font.parse()` validates the sfnt magic bytes and all required tables (`head`, `hhea`, `maxp`, `cmap`, `hmtx`) before any further parsing
- `ResourceLimits` defines hard upper bounds on table count, glyph count, composite nesting depth, contours per glyph, and points per glyph to prevent DoS from crafted fonts
- Every table parser receives a `BinaryReader.slice()` scoped to the table's declared byte range, making cross-table reads structurally impossible
- All structural errors (`RangeError`, `ArgumentError`) are caught and re-raised as `FontParseException`
- **cmap format 12 DoS guard** — `parseCmapFormat12` throws `FontParseException` if the cumulative `charToGlyph` map would exceed `ResourceLimits.maxGlyphs` (65535) entries; prevents over-1M entry allocation from a crafted font spanning the full Unicode range
- **cmap format 4 DoS guard** — same entry-count limit applied to `parseCmapFormat4` as defense-in-depth
- **CFF charstring bounds checks** — `interpretCharstring` throws `FontParseException` (not `RangeError`) when a multi-byte number encoding (byte 28 shortint, byte 255 fixed-point, bytes 247–254) appears at the end of a charstring with insufficient following bytes
- **CFF charstring progress guard** — charstring interpreter verifies the byte position advances each iteration; a stalled iteration throws `FontParseException`
- **kern pair count limit** — `parseKern` enforces `ResourceLimits.maxKernPairs` (65535) as a cumulative ceiling across all kern subtables
- **Dependency audit** — `cacherine 2.0.1` and `synchronized 3.4.0+1` confirmed to have no known CVEs as of 2026-05-26
- Added `SECURITY.md` with vulnerability reporting instructions and dependency audit record

[1.0.0]: https://github.com/CrossApplication/glyph_path/releases/tag/v1.0.0

