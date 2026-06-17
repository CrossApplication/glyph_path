# Security Policy

## Supported Versions

| Version | Supported |
| ------- | --------- |
| 1.x     | ✅ Yes    |

## Reporting a Vulnerability

Please report security vulnerabilities by opening a **private** GitHub Security Advisory at:
<https://github.com/CrossApplication/glyph_path/security/advisories/new>

Do **not** open a public issue for security vulnerabilities. We aim to acknowledge reports within 5 business days and publish a fix within 30 days.

## Dependency Audit

### Audited 2026-06-17 (post-v1.0.0)

| Package | Version | Status |
|---------|---------|--------|
| `cacherine` | 2.4.0 | ✅ No known advisories |
| `synchronized` | 3.4.0+1 (transitive via cacherine) | ✅ No known advisories |

Dev dependencies (`test`, `analyzer`, etc.) are not included in published builds and are therefore not in scope for end-user security.

Note: `dart pub audit` is not yet available in the SDK used by this project (Dart ≥3.8.0 <4.0.0). Advisories were verified manually against pub.dev at the versions above.

## Input Handling

This package parses binary font data (`.ttf` / `.otf`). Treat all font bytes as untrusted.

### Resource limits (`ResourceLimits`)

`ResourceLimits` defines hard `static const` caps enforced before or during every parsing
operation. Exceeding a limit raises `FontParseException` (fatal tables) or silently disables
the associated feature (non-fatal tables: `kern`, `GPOS`, `GSUB`):

| Limit | Value | Scope |
|---|---|---|
| `maxTables` | 64 | Font table directory |
| `maxGlyphs` | 65535 | cmap, hmtx, glyf/CFF |
| `maxCompositeDepth` | 8 | Composite glyph nesting |
| `maxCompositeComponents` | 64 | Components per composite glyph |
| `maxContoursPerGlyph` | 256 | TrueType glyph outlines |
| `maxPointsPerGlyph` | 32768 | TrueType glyph outlines |
| `maxCmapIterations` | 65536 | cmap format 4 segment expansion |
| `maxCmapGroups` | 10000 | cmap format 12 group count |
| `maxCmapFormat12Span` | 1114112 | cmap format 12 cumulative code-point span |
| `maxKernPairs` | 65535 | Cumulative across all kern subtables |
| `maxGposPairs` | 65535 | Cumulative across all GPOS PairPos subtables |
| `maxGposMatrixCells` | 65535 | Per GPOS PairPos Format 2 subtable |
| `maxCoverageGlyphs` | 65535 | GPOS Coverage Format 2 expansion |
| `maxClassDefEntries` | 65535 | GPOS ClassDef Format 2 expansion |
| `maxLigaRules` | 10000 | Cumulative GSUB ligature rules |
| `maxLigatureComponentCount` | 16 | Components per GSUB ligature record |
| `maxCffSubrDepth` | 10 | CFF Type 2 subroutine call nesting |
| `maxCffStackDepth` | 513 | CFF Type 2 charstring operand stack |
| `maxInputTextLength` | 4096 | UTF-16 code units per API call |

### Table isolation

Every table parser receives a `BinaryReader.slice()` scoped to the table's declared byte
range. This makes cross-table reads structurally impossible — a truncated or malformed
table cannot bleed into adjacent table bytes.

### Per-table bounds checks

**`head`** — minimum 54-byte length validated before any field read.

**`hhea`** — minimum 36-byte length validated; `numberOfHMetrics` checked against the
`hmtx` table size.

**`cmap`** — subtable offsets are validated against the `cmap` table's own declared size
(not the full font buffer), catching subtables that point into adjacent tables. Within
format 4, `segCountX2` is validated to be even and `length` is checked against
`16 + 8 × segCount` before any array read. Format 12 rejects tables whose group count
exceeds `maxCmapGroups` before allocating any group data.

**`kern`** — at least 4 bytes are required before reading the table header; each
subtable requires at least 6 bytes; any subtable with `length < 6` is rejected (prevents
backward seeks). The cumulative pair count is capped at `maxKernPairs`.

**`loca`** — every offset is validated to fall within the `glyf` table's byte range;
descending offsets (which would imply a negative glyph size) are rejected.

**`glyf`** — composite glyph nesting is checked against `maxCompositeDepth` and
`maxCompositeComponents` before recursion; cycle detection prevents infinite loops.

**`GPOS`** — Coverage Format 2 range expansion is capped at `maxCoverageGlyphs`;
ClassDef Format 2 expansion is capped at `maxClassDefEntries`; PairPos Format 2
matrix size (`class1Count × class2Count`) is checked against `maxGposMatrixCells`
before the nested loop executes.

**`GSUB`** — ligature `compCount` values of 0 (spec violation) or greater than
`maxLigatureComponentCount` are rejected. Cumulative rule count is capped at `maxLigaRules`.

**CFF** — `_skipIndex` validates that `offSize` is in [1, 4] before reading any INDEX
offsets. The charstring interpreter verifies that the byte position advances each
iteration (stalled iteration → `FontParseException`). Multi-byte number encodings
(byte 28 shortint, byte 255 fixed-point, bytes 247–254) are checked for sufficient
remaining bytes before reading. Subroutine call depth is capped at `maxCffSubrDepth`;
operand stack depth at `maxCffStackDepth`. FDSelect Format 3 sentinel handling rejects
malformed range boundaries.

### Exception model

All structural errors — `RangeError`, `ArgumentError`, or any parser-level violation —
are caught and re-raised as `FontParseException`. Callers always receive a single typed
exception with a descriptive `message` and an optional `offset` pointing to the
problematic byte position.
