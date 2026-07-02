// Behaviour tests for ligature substitution via the public Font API.
// Covers the same logical scenarios as the former unit tests on the now-deleted
// `applyLigatures` function: longest-match priority, sequential substitutions,
// non-matching glyph pass-through, enabled=false, and empty input.
import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/font_parser.dart';
import 'package:glyph_path/src/path_commands.dart';

// ---------------------------------------------------------------------------
// Font builders
// ---------------------------------------------------------------------------

// Builds a 6-glyph TrueType ligature font.
//
// Glyph layout (unitsPerEm=1000, advance widths):
//   0: .notdef  advance=500
//   1: 'f'      advance=600
//   2: 'i'      advance=700
//   3: fi-lig   advance=400
//   4: ff-lig   advance=450
//   5: ffi-lig  advance=350
//
// GSUB liga rules (all keyed to firstGlyph=1 i.e. 'f'):
//   f + i       → fi-lig  (glyph 3)
//   f + f       → ff-lig  (glyph 4)
//   f + f + i   → ffi-lig (glyph 5)  [longest match]
Uint8List _buildLigatureTestFont() {
  // glyph 0 is empty; glyphs 1-5 are the same simple triangle (24 bytes each)
  final Uint8List triangle = _simpleTriangleGlyph();
  final Uint8List glyfData = Uint8List.fromList(
    List<List<int>>.generate(
      5,
      (_) => triangle.toList(),
    ).expand((List<int> x) => x).toList(),
  );

  // loca (short format): 7 entries for 6 glyphs
  // glyph 0 is empty (loca[0]==loca[1]), glyphs 1-5 are 24 bytes each
  final Uint8List loca = Uint8List(14);
  final ByteData lv = ByteData.sublistView(loca);
  lv.setUint16(0, 0, Endian.big); // glyph 0 start (byte 0 / 2)
  lv.setUint16(2, 0, Endian.big); // glyph 1 start (glyph 0 empty, same)
  lv.setUint16(4, 12, Endian.big); // glyph 2 start = byte 24 / 2
  lv.setUint16(6, 24, Endian.big); // glyph 3 start = byte 48 / 2
  lv.setUint16(8, 36, Endian.big); // glyph 4 start = byte 72 / 2
  lv.setUint16(10, 48, Endian.big); // glyph 5 start = byte 96 / 2
  lv.setUint16(12, 60, Endian.big); // end = byte 120 / 2

  final Uint8List gsub = _buildGsubTable(<int, List<(List<int>, int)>>{
    1: <(List<int>, int)>[
      (<int>[2], 3), // f + i   → fi-lig
      (<int>[1], 4), // f + f   → ff-lig
      (<int>[1, 2], 5), // f + f + i → ffi-lig
    ],
  });

  final Map<String, Uint8List> tables = <String, Uint8List>{
    'head': _headTable(1000),
    'hhea': _hheaTable(800, -200, 6),
    'maxp': _maxpTable(6),
    'cmap': _buildCmap(<(int, int)>[(0x66, 1), (0x69, 2)]),
    'hmtx': _hmtxTable(<int>[500, 600, 700, 400, 450, 350]),
    'glyf': glyfData,
    'loca': loca,
    'GSUB': gsub,
  };
  return _assembleFont(tables: tables, sfVersion: 0x00010000);
}

// Builds a simple 3-glyph font (.notdef, 'f', 'i') with no GSUB table.
Uint8List _buildFontWithoutGsub() {
  final Uint8List triangle = _simpleTriangleGlyph();
  final Uint8List glyfData = Uint8List.fromList(
    List<List<int>>.generate(
      2,
      (_) => triangle.toList(),
    ).expand((List<int> x) => x).toList(),
  );
  final Uint8List loca = Uint8List(8);
  final ByteData lv = ByteData.sublistView(loca);
  lv.setUint16(0, 0, Endian.big);
  lv.setUint16(2, 0, Endian.big); // glyph 0 empty
  lv.setUint16(4, 12, Endian.big); // glyph 1 = 24 bytes / 2
  lv.setUint16(6, 24, Endian.big); // glyph 2 end

  return _assembleFont(
    tables: <String, Uint8List>{
      'head': _headTable(1000),
      'hhea': _hheaTable(800, -200, 3),
      'maxp': _maxpTable(3),
      'cmap': _buildCmap(<(int, int)>[(0x66, 1), (0x69, 2)]),
      'hmtx': _hmtxTable(<int>[500, 600, 700]),
      'glyf': glyfData,
      'loca': loca,
    },
    sfVersion: 0x00010000,
  );
}

// ---------------------------------------------------------------------------
// Low-level font binary helpers (duplicated from generate_glyph_paths_test.dart
// and gsub_table_test.dart to keep this file self-contained)
// ---------------------------------------------------------------------------

Uint8List _simpleTriangleGlyph() => Uint8List.fromList(<int>[
  0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x03, 0xE8, 0x03, 0xE8, // header
  0x00, 0x02, // endPtsOfContours[0] = 2
  0x00, 0x00, // instructionLength = 0
  0x37, 0x37, 0x37, // flags (3 points, all on-curve)
  0x00, 0x64, 0x64, // x-coordinates
  0x00, 0x64, 0x00, // y-coordinates (last is 0 so needs padding)
  0x00, // padding to 26 bytes — align to 4: 26 → 28? no, 24 is the TT minimum
]);

Uint8List _headTable(int unitsPerEm) {
  final Uint8List b = Uint8List(54);
  ByteData.sublistView(b)
    ..setUint32(0, 0x00010000, Endian.big)
    ..setUint32(12, 0x5F0F3CF5, Endian.big)
    ..setUint16(18, unitsPerEm, Endian.big)
    ..setInt16(50, 0, Endian.big); // indexToLocFormat = 0 (short)
  return b;
}

Uint8List _hheaTable(int ascender, int descender, int numHMetrics) {
  final Uint8List b = Uint8List(36);
  ByteData.sublistView(b)
    ..setUint32(0, 0x00010000, Endian.big)
    ..setInt16(4, ascender, Endian.big)
    ..setInt16(6, descender, Endian.big)
    ..setUint16(34, numHMetrics, Endian.big);
  return b;
}

Uint8List _maxpTable(int numGlyphs) {
  final Uint8List b = Uint8List(6);
  ByteData.sublistView(b)
    ..setUint32(0, 0x00005000, Endian.big)
    ..setUint16(4, numGlyphs, Endian.big);
  return b;
}

Uint8List _hmtxTable(List<int> advances) {
  final Uint8List b = Uint8List(advances.length * 4);
  final ByteData v = ByteData.sublistView(b);
  for (int i = 0; i < advances.length; i++) {
    v.setUint16(i * 4, advances[i], Endian.big);
    v.setInt16(i * 4 + 2, 0, Endian.big);
  }
  return b;
}

Uint8List _buildCmap(List<(int, int)> mappings) {
  final List<(int, int)> sorted = <(int, int)>[...mappings]
    ..sort(((int, int) a, (int, int) b) => a.$1.compareTo(b.$1));
  final List<(int, int, int)> segs = <(int, int, int)>[];
  if (sorted.isNotEmpty) {
    int s = sorted[0].$1, e = sorted[0].$1, d = sorted[0].$2 - sorted[0].$1;
    for (int i = 1; i < sorted.length; i++) {
      if (sorted[i].$1 == e + 1 && sorted[i].$2 == e + d + 1) {
        e = sorted[i].$1;
      } else {
        segs.add((s, e, d));
        s = sorted[i].$1;
        e = sorted[i].$1;
        d = sorted[i].$2 - sorted[i].$1;
      }
    }
    segs.add((s, e, d));
  }
  segs.add((0xFFFF, 0xFFFF, 1));
  final int segCount = segs.length;
  const int headerSize = 14;
  final int subtableLength = headerSize + (segCount * 4 + 1) * 2;
  const int cmapHeaderSize = 12;
  final Uint8List b = Uint8List(cmapHeaderSize + subtableLength);
  final ByteData v = ByteData.sublistView(b);
  int pos = 0;
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // version
  v.setUint16(pos, 1, Endian.big);
  pos += 2; // numSubtables
  v.setUint16(pos, 3, Endian.big);
  pos += 2; // platformId
  v.setUint16(pos, 1, Endian.big);
  pos += 2; // encodingId
  v.setUint32(pos, cmapHeaderSize, Endian.big);
  pos += 4; // offset
  v.setUint16(pos, 4, Endian.big);
  pos += 2; // format
  v.setUint16(pos, subtableLength, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // language
  v.setUint16(pos, segCount * 2, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  for (final (int, int, int) s in segs) {
    v.setUint16(pos, s.$2, Endian.big);
    pos += 2;
  }
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  for (final (int, int, int) s in segs) {
    v.setUint16(pos, s.$1, Endian.big);
    pos += 2;
  }
  for (final (int, int, int) s in segs) {
    v.setInt16(pos, s.$3, Endian.big);
    pos += 2;
  }
  for (int i = 0; i < segCount; i++) {
    v.setUint16(pos, 0, Endian.big);
    pos += 2;
  }
  return b;
}

Uint8List _assembleFont({
  required Map<String, Uint8List> tables,
  required int sfVersion,
}) {
  final List<String> names = tables.keys.toList()..sort();
  final int numTables = names.length;
  final int dirOffset = 12 + numTables * 16;
  final Map<String, int> offsets = <String, int>{};
  int cur = dirOffset;
  for (final String n in names) {
    offsets[n] = cur;
    cur += tables[n]!.length;
    if (cur % 4 != 0) cur += 4 - cur % 4;
  }
  final Uint8List font = Uint8List(cur);
  final ByteData fv = ByteData.sublistView(font);
  fv.setUint32(0, sfVersion, Endian.big);
  fv.setUint16(4, numTables, Endian.big);
  int dp = 12;
  for (final String n in names) {
    final List<int> nb = n.codeUnits;
    font[dp] = nb[0];
    font[dp + 1] = nb[1];
    font[dp + 2] = nb[2];
    font[dp + 3] = nb[3];
    fv.setUint32(dp + 4, 0, Endian.big);
    fv.setUint32(dp + 8, offsets[n]!, Endian.big);
    fv.setUint32(dp + 12, tables[n]!.length, Endian.big);
    dp += 16;
  }
  for (final String n in names) {
    final int off = offsets[n]!;
    font.setRange(off, off + tables[n]!.length, tables[n]!);
  }
  return font;
}

// Builds a minimal GSUB table with one liga lookup.
// [ligatureSets] maps firstGlyphId to (components, ligGlyph) pairs.
// Duplicated from test/tables/gsub_table_test.dart for self-containment.
Uint8List _buildGsubTable(Map<int, List<(List<int>, int)>> ligatureSets) {
  final List<int> firstGlyphs = ligatureSets.keys.toList()..sort();
  final Map<int, List<int>> recordSizes = <int, List<int>>{};
  for (final int fg in firstGlyphs) {
    recordSizes[fg] = ligatureSets[fg]!
        .map(((List<int>, int) r) => 4 + r.$1.length * 2)
        .toList();
  }
  final List<int> ligSetSizes = <int>[];
  for (final int fg in firstGlyphs) {
    final List<int> recs = recordSizes[fg]!;
    ligSetSizes.add(
      2 + 2 * ligatureSets[fg]!.length + recs.reduce((int a, int b) => a + b),
    );
  }
  final int coverageSize = 4 + firstGlyphs.length * 2;
  final int ligSetCount = firstGlyphs.length;
  final int subtableHeaderSize = 6 + 2 * ligSetCount;
  final int coverageOffset = subtableHeaderSize;
  int ligSetBase = coverageOffset + coverageSize;
  final List<int> ligSetOffsets = <int>[];
  for (int i = 0; i < ligSetCount; i++) {
    ligSetOffsets.add(ligSetBase);
    ligSetBase += ligSetSizes[i];
  }
  final int subtableSize = ligSetBase;
  const int lookupSize = 8;
  const int lookupListSize = 4;
  const int featureTableSize = 6;
  const int featureListSize = 8;
  const int scriptListSize = 2;
  const int headerSize = 10;
  const int scriptListAbs = headerSize;
  const int featureListAbs = scriptListAbs + scriptListSize;
  const int featureTableAbs = featureListAbs + featureListSize;
  const int lookupListAbs = featureTableAbs + featureTableSize;
  const int lookupTableAbs = lookupListAbs + lookupListSize;
  const int subtableAbs = lookupTableAbs + lookupSize;
  final int total = subtableAbs + subtableSize;
  final Uint8List bytes = Uint8List(total);
  final ByteData v = ByteData.sublistView(bytes);
  int pos = 0;
  // Header
  v.setUint16(pos, 1, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, scriptListAbs, Endian.big);
  pos += 2;
  v.setUint16(pos, featureListAbs, Endian.big);
  pos += 2;
  v.setUint16(pos, lookupListAbs, Endian.big);
  pos += 2;
  // ScriptList (empty)
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  // FeatureList
  v.setUint16(pos, 1, Endian.big);
  pos += 2;
  bytes[pos] = 0x6c;
  bytes[pos + 1] = 0x69;
  bytes[pos + 2] = 0x67;
  bytes[pos + 3] = 0x61;
  pos += 4;
  v.setUint16(pos, featureTableAbs - featureListAbs, Endian.big);
  pos += 2;
  // FeatureTable
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, 1, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  // LookupList
  v.setUint16(pos, 1, Endian.big);
  pos += 2;
  v.setUint16(pos, lookupTableAbs - lookupListAbs, Endian.big);
  pos += 2;
  // LookupTable
  v.setUint16(pos, 4, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, 1, Endian.big);
  pos += 2;
  v.setUint16(pos, subtableAbs - lookupTableAbs, Endian.big);
  pos += 2;
  // Subtable
  final int subtableStart = pos;
  v.setUint16(pos, 1, Endian.big);
  pos += 2; // substFormat
  v.setUint16(pos, coverageOffset, Endian.big);
  pos += 2;
  v.setUint16(pos, ligSetCount, Endian.big);
  pos += 2;
  for (final int off in ligSetOffsets) {
    v.setUint16(pos, off, Endian.big);
    pos += 2;
  }
  // Coverage (Format 1)
  assert(pos == subtableStart + coverageOffset);
  v.setUint16(pos, 1, Endian.big);
  pos += 2;
  v.setUint16(pos, firstGlyphs.length, Endian.big);
  pos += 2;
  for (final int fg in firstGlyphs) {
    v.setUint16(pos, fg, Endian.big);
    pos += 2;
  }
  // LigatureSets
  for (int i = 0; i < firstGlyphs.length; i++) {
    final int fg = firstGlyphs[i];
    final List<(List<int>, int)> rules = ligatureSets[fg]!;
    assert(pos == subtableStart + ligSetOffsets[i]);
    v.setUint16(pos, rules.length, Endian.big);
    pos += 2;
    int recOff = 2 + 2 * rules.length;
    for (final (List<int>, int) rule in rules) {
      v.setUint16(pos, recOff, Endian.big);
      pos += 2;
      recOff += 4 + rule.$1.length * 2;
    }
    for (final (List<int>, int) rule in rules) {
      v.setUint16(pos, rule.$2, Endian.big);
      pos += 2; // ligGlyph
      v.setUint16(pos, rule.$1.length + 1, Endian.big);
      pos += 2; // componentCount
      for (final int c in rule.$1) {
        v.setUint16(pos, c, Endian.big);
        pos += 2;
      }
    }
  }
  return bytes;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  // Using fontSize == unitsPerEm (1000) gives scale = 1.0,
  // so widths == advance widths in design units.
  const double fontSize = 1000.0;

  group('Ligature substitution (via Font.measureText)', () {
    late Font font;

    setUpAll(() => font = Font.parse(_buildLigatureTestFont()));

    test('substitutes a 2-glyph sequence (fi → fi-lig)', () {
      // fi-lig has advance 400; without substitution: f(600) + i(700) = 1300
      final TextMeasurement m = font.measureText('fi', fontSize: fontSize);
      expect(m.width, closeTo(400.0, 0.01));
    });

    test('returns individual widths when ligatures=false', () {
      final TextMeasurement m = font.measureText(
        'fi',
        fontSize: fontSize,
        ligatures: false,
      );
      expect(m.width, closeTo(1300.0, 0.01));
    });

    test('prioritises longest match (ffi over ff + i)', () {
      // ffi-lig(350) beats ff-lig(450)+i(700)=1150
      final TextMeasurement m = font.measureText('ffi', fontSize: fontSize);
      expect(m.width, closeTo(350.0, 0.01));
    });

    test('applies substitutions sequentially (fifi → fi-lig + fi-lig)', () {
      // 400 + 400 = 800
      final TextMeasurement m = font.measureText('fifi', fontSize: fontSize);
      expect(m.width, closeTo(800.0, 0.01));
    });

    test('non-ligating trailing glyph passes through unchanged', () {
      // "fii": fi→lig(400) + i(700) = 1100
      final TextMeasurement m = font.measureText('fii', fontSize: fontSize);
      expect(m.width, closeTo(1100.0, 0.01));
    });

    test('non-ligating leading glyph passes through unchanged', () {
      // "ifi": i(700) + fi-lig(400) = 1100
      final TextMeasurement m = font.measureText('ifi', fontSize: fontSize);
      expect(m.width, closeTo(1100.0, 0.01));
    });

    test('returns zero width for empty string', () {
      final TextMeasurement m = font.measureText('', fontSize: fontSize);
      expect(m.width, closeTo(0.0, 0.01));
    });

    test('no ligature substitution when font has no GSUB table', () {
      final Font noGsub = Font.parse(_buildFontWithoutGsub());
      // f(600) + i(700) = 1300 regardless of ligatures flag
      final TextMeasurement m = noGsub.measureText('fi', fontSize: fontSize);
      expect(m.width, closeTo(1300.0, 0.01));
    });
  });

  group('Ligature substitution (via Font.generateGlyphPaths)', () {
    late Font font;

    setUpAll(() => font = Font.parse(_buildLigatureTestFont()));

    test('2-glyph ligature produces one GlyphPathResult', () {
      final List<GlyphPathResult> glyphs = font
          .generateGlyphPaths('fi', fontSize: fontSize)
          .glyphs;
      expect(glyphs.length, equals(1));
      expect(glyphs[0].sourceText, equals('fi'));
    });

    test('ligatures=false produces two separate GlyphPathResults', () {
      final List<GlyphPathResult> glyphs = font
          .generateGlyphPaths('fi', fontSize: fontSize, ligatures: false)
          .glyphs;
      expect(glyphs.length, equals(2));
      expect(glyphs[0].sourceText, equals('f'));
      expect(glyphs[1].sourceText, equals('i'));
    });

    test('ffi longest-match produces one GlyphPathResult', () {
      final List<GlyphPathResult> glyphs = font
          .generateGlyphPaths('ffi', fontSize: fontSize)
          .glyphs;
      expect(glyphs.length, equals(1));
      expect(glyphs[0].sourceText, equals('ffi'));
    });

    test('sequential ligatures each produce one GlyphPathResult', () {
      final List<GlyphPathResult> glyphs = font
          .generateGlyphPaths('fifi', fontSize: fontSize)
          .glyphs;
      expect(glyphs.length, equals(2));
      expect(glyphs[0].sourceText, equals('fi'));
      expect(glyphs[1].sourceText, equals('fi'));
    });

    test('partial match keeps trailing glyph', () {
      // "fii": fi-lig + i
      final List<GlyphPathResult> glyphs = font
          .generateGlyphPaths('fii', fontSize: fontSize)
          .glyphs;
      expect(glyphs.length, equals(2));
      expect(glyphs[0].sourceText, equals('fi'));
      expect(glyphs[1].sourceText, equals('i'));
    });
  });
}
