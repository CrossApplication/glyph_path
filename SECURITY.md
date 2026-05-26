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

### Audited 2026-05-26 (v1.0.0)

| Package | Version | Status |
|---------|---------|--------|
| `cacherine` | 2.0.1 (latest) | ✅ No known advisories |
| `synchronized` | 3.4.0+1 | ✅ No known advisories (transitive via cacherine) |

Dev dependencies (`test`, `analyzer`, etc.) are not included in published builds and therefore not in scope for end-user security.

Note: `dart pub audit` is not yet available in the SDK used by this project (Dart ≥3.8.0 <4.0.0). Advisories were verified manually against pub.dev at the versions above.

## Input Handling

This package parses binary font data (`.ttf` / `.otf`). Treat all font bytes as untrusted:

- `FontParser.parse()` validates the sfnt magic bytes and all required table headers before any further parsing.
- `ResourceLimits` enforces hard upper bounds on table count, glyph count, cmap entry count, kern pair count, composite nesting depth, and glyph geometry to prevent memory exhaustion or denial of service from crafted fonts.
- Every table parser receives a `BinaryReader.slice()` scoped to the table's declared byte range, making cross-table reads structurally impossible.
- All structural parse errors (`RangeError`, `ArgumentError`) are caught and re-raised as `FontParseException` so callers receive a typed, actionable error.
