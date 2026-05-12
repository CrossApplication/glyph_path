# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-05-12

### Added

- **TrueType glyph parsing** — `glyf` and `loca` table support for `.ttf` files
- **CFF/OpenType glyph parsing** — compact font format outline support for `.otf` files
- **Kerning** — `kern` table (format 0) and GPOS pair-adjustment support
- **Ligature substitution** — GSUB `liga` feature (e.g. `fi` → fi-ligature)
- **Multi-line layout with word-wrap** — `TextLayout` wraps text at a configurable `maxWidth`
- **Text alignment** — `TextAlign.left`, `TextAlign.center`, and `TextAlign.right`
- **`measureText`** — returns the advance width of a string without generating path data
- **PDF content stream export** — `toPdfContentStream()` on `TextPathResult`
- **JSON export** — `toJson()` on `TextPathResult` returns JSON-encodable command maps
- **CJK / full Unicode support** — any code point present in the font's `cmap` is rendered
- **Sealed `PathCommand` hierarchy** — `MoveTo`, `LineTo`, `QuadTo`, `CubicTo`, `ClosePath`
- Six runnable examples in `example/` covering ASCII, CJK, kerning/ligatures, multi-line layout, PDF integration, and JSON export
- BSD 3-Clause License
