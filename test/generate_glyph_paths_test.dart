import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/font_parser.dart';
import 'package:glyph_path/src/path_commands.dart';
import 'package:glyph_path/src/resource_limits.dart';

// ---------------------------------------------------------------------------
// Font builders
// ---------------------------------------------------------------------------

// Builds a minimal TrueType font where glyph 1 ('A') is a quadratic arc:
//   on-curve (0,0) → off-curve (50,100) → on-curve (100,0)
// Produces: MoveTo(0,0), QuadTo(50,100, 100,0), ClosePath at scale=1.
// unitsPerEm=1000, glyph 1 advance=600.
Uint8List _buildCurvedFont() {
  // Glyph 1: 3 points, 1 contour (23 bytes, padded to 24)
  final Uint8List glyph1 = Uint8List.fromList(<int>[
    0x00, 0x01, // numberOfContours = 1
    0x00, 0x00, // xMin = 0
    0x00, 0x00, // yMin = 0
    0x00, 0x64, // xMax = 100
    0x00, 0x64, // yMax = 100
    0x00, 0x02, // endPtsOfContours[0] = 2
    0x00, 0x00, // instructionLength = 0
    // flags: on+x-short+y-short+x-pos+y-pos, off+same, on+x-short+y-short+x-pos+y-neg
    0x37, 0x36, 0x17,
    // x-deltas: 0, 50, 50
    0x00, 0x32, 0x32,
    // y-deltas: 0, +100, 100 (negative because flag bit5 clear on pt2)
    0x00, 0x64, 0x64,
    0x00, // padding
  ]);

  return _assembleSimpleFont(
    glyphData: glyph1,
    charCode: 0x41, // 'A'
    glyphAdvance: 600,
    unitsPerEm: 1000,
  );
}

// Builds a TrueType font where glyph 1 ('A') has two consecutive QuadTo segments:
//   (0,0) on → (50,100) off → (100,0) on → (150,100) off → (200,0) on
// Produces: MoveTo, QuadTo, QuadTo, ClosePath at scale=1.
Uint8List _buildDoubleQuadFont() {
  final Uint8List glyph1 = Uint8List.fromList(<int>[
    0x00, 0x01, // numberOfContours = 1
    0x00, 0x00, // xMin = 0
    0x00, 0x00, // yMin = 0
    0x00, 0xC8, // xMax = 200
    0x00, 0x64, // yMax = 100
    0x00, 0x04, // endPtsOfContours[0] = 4 (5 points, last index 4)
    0x00, 0x00, // instructionLength = 0
    // flags: 5 points
    0x37, // pt0: on+x-short+y-short+x-pos+y-pos
    0x36, // pt1: off+x-short+y-short+x-pos+y-pos
    0x17, // pt2: on+x-short+y-short+x-pos+y-neg
    0x36, // pt3: off+x-short+y-short+x-pos+y-pos
    0x17, // pt4: on+x-short+y-short+x-pos+y-neg
    // x-deltas: 0, 50, 50, 50, 50
    0x00, 0x32, 0x32, 0x32, 0x32,
    // y-deltas: 0, +100, -100, +100, -100
    0x00, 0x64, 0x64, 0x64, 0x64,
    0x00, // padding
  ]);

  return _assembleSimpleFont(
    glyphData: glyph1,
    charCode: 0x41,
    glyphAdvance: 600,
    unitsPerEm: 1000,
  );
}

// Builds a minimal CFF (OTF) font where glyph 1 ('A') is a triangle via cubic curves.
// This is the same CFF binary used in font_parser_test.dart.
Uint8List _buildCffFont() {
  final Map<String, Uint8List> tables = <String, Uint8List>{};

  // head
  final Uint8List head = Uint8List(54);
  ByteData.sublistView(head)
    ..setUint32(0, 0x00010000, Endian.big)
    ..setUint32(12, 0x5F0F3CF5, Endian.big)
    ..setUint16(18, 1000, Endian.big);
  tables['head'] = head;

  // hhea
  final Uint8List hhea = Uint8List(36);
  ByteData.sublistView(hhea)
    ..setUint32(0, 0x00010000, Endian.big)
    ..setInt16(4, 800, Endian.big)
    ..setInt16(6, -200, Endian.big)
    ..setUint16(34, 2, Endian.big);
  tables['hhea'] = hhea;

  // maxp
  final Uint8List maxp = Uint8List(6);
  ByteData.sublistView(maxp)
    ..setUint32(0, 0x00005000, Endian.big)
    ..setUint16(4, 2, Endian.big);
  tables['maxp'] = maxp;

  // cmap: U+0041 ('A') → glyph 1
  tables['cmap'] = _buildCmap(<(int, int)>[(0x41, 1)]);

  // hmtx: glyph 0 = 500, glyph 1 = 600
  final Uint8List hmtx = Uint8List(8);
  ByteData.sublistView(hmtx)
    ..setUint16(0, 500, Endian.big)
    ..setUint16(4, 600, Endian.big);
  tables['hmtx'] = hmtx;

  // CFF: same as font_parser_test.dart _buildMinimalOtfFont
  tables['CFF '] = Uint8List.fromList(<int>[
    0x01,
    0x00,
    0x04,
    0x01,
    0x00,
    0x01,
    0x01,
    0x01,
    0x05,
    0x54,
    0x65,
    0x73,
    0x74,
    0x00,
    0x01,
    0x01,
    0x01,
    0x0C,
    0x1C,
    0x00,
    0x21,
    0x0F,
    0x1C,
    0x00,
    0x24,
    0x11,
    0x8B,
    0x8B,
    0x12,
    0x00,
    0x00,
    0x00,
    0x00,
    0x00,
    0x00,
    0x24,
    0x00,
    0x02,
    0x01,
    0x01,
    0x02,
    0x0C,
    0x0E,
    0x8B,
    0x8B,
    0x15,
    0xEF,
    0x8B,
    0x05,
    0x8B,
    0xEF,
    0x05,
    0x0E,
  ]);

  return _assembleFont(tables: tables, sfVersion: 0x4F54544F);
}

// Builds a TrueType font with glyphs 1='f', 2='i', and 3=fi-ligature (glyph 3).
// GSUB liga rule: glyph 1 + glyph 2 → glyph 3.
Uint8List _buildLigatureFont() {
  final Uint8List simpleGlyph = _simpleTriangleGlyph();
  // 4 glyphs (0..3), each is the same triangle, each 24 bytes
  final Uint8List glyfData = Uint8List.fromList(
    List<List<int>>.generate(
      4,
      (_) => simpleGlyph.toList(),
    ).expand((List<int> x) => x).toList(),
  );

  final Uint8List loca = Uint8List(10); // 5 entries for 4 glyphs
  final ByteData lv = ByteData.sublistView(loca);
  lv.setUint16(0, 0, Endian.big); // glyph 0 start byte/2
  lv.setUint16(2, 0, Endian.big); // glyph 1 start (glyph 0 empty: same as 1)
  lv.setUint16(4, 12, Endian.big); // glyph 2 start: byte 24 / 2
  lv.setUint16(6, 24, Endian.big); // glyph 3 start: byte 48 / 2
  lv.setUint16(8, 36, Endian.big); // end: byte 72 / 2

  final Map<String, Uint8List> tables = <String, Uint8List>{
    'head': _headTable(1000),
    'hhea': _hheaTable(800, -200, 4),
    'maxp': _maxpTable(4),
    'cmap': _buildCmap(<(int, int)>[(0x66, 1), (0x69, 2)]), // 'f'→1, 'i'→2
    'hmtx': _hmtxTable(4, 600),
    'glyf': glyfData,
    'loca': loca,
    'GSUB': _buildGsubBytes(firstGlyph: 1, components: <int>[2], ligGlyph: 3),
  };

  return _assembleFont(tables: tables, sfVersion: 0x00010000);
}

// ---------------------------------------------------------------------------
// Low-level helpers
// ---------------------------------------------------------------------------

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

Uint8List _hmtxTable(int numGlyphs, int advancePerGlyph) {
  final Uint8List b = Uint8List(numGlyphs * 4);
  final ByteData v = ByteData.sublistView(b);
  for (int i = 0; i < numGlyphs; i++) {
    v.setUint16(i * 4, advancePerGlyph, Endian.big);
    v.setInt16(i * 4 + 2, 0, Endian.big);
  }
  return b;
}

// A simple on-curve triangle: (0,0), (100,100), (200,100). 24 bytes (padded).
Uint8List _simpleTriangleGlyph() => Uint8List.fromList(<int>[
  0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x03, 0xE8, 0x03, 0xE8,
  0x00, 0x02, 0x00, 0x00,
  0x37, 0x37, 0x37,
  0x00, 0x64, 0x64,
  0x00, 0x64, 0x00,
  0x00, // padding
]);

// Builds a format-4 cmap for the given (codepoint, glyphId) mappings.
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
  pos += 2;
  v.setUint16(pos, 1, Endian.big);
  pos += 2;
  v.setUint16(pos, 3, Endian.big);
  pos += 2;
  v.setUint16(pos, 1, Endian.big);
  pos += 2;
  v.setUint32(pos, cmapHeaderSize, Endian.big);
  pos += 4;
  v.setUint16(pos, 4, Endian.big);
  pos += 2;
  v.setUint16(pos, subtableLength, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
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

// Assembles a complete font binary from a table map.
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

// Assembles a 2-glyph TrueType font: glyph 0 = notdef (empty), glyph 1 = [glyphData].
Uint8List _assembleSimpleFont({
  required Uint8List glyphData,
  required int charCode,
  required int glyphAdvance,
  required int unitsPerEm,
}) {
  // Pad to even length
  final Uint8List padded = glyphData.length % 2 == 0
      ? glyphData
      : Uint8List.fromList(<int>[...glyphData, 0]);

  // loca (short format): 3 entries for 2 glyphs
  // glyph 0 empty (loca[0]==loca[1]), glyph 1 at offset 0, ends at padded.length
  final Uint8List loca = Uint8List(6);
  final ByteData lv = ByteData.sublistView(loca);
  lv.setUint16(0, 0, Endian.big); // glyph 0 start
  lv.setUint16(2, 0, Endian.big); // glyph 1 start (glyph 0 empty)
  lv.setUint16(4, padded.length ~/ 2, Endian.big); // end

  final Uint8List hmtx = Uint8List(8);
  final ByteData hv = ByteData.sublistView(hmtx);
  hv.setUint16(0, 500, Endian.big); // glyph 0 advance
  hv.setUint16(4, glyphAdvance, Endian.big); // glyph 1 advance

  final Map<String, Uint8List> tables = <String, Uint8List>{
    'head': _headTable(unitsPerEm),
    'hhea': _hheaTable(800, -200, 2),
    'maxp': _maxpTable(2),
    'cmap': _buildCmap(<(int, int)>[(charCode, 1)]),
    'hmtx': hmtx,
    'glyf': padded,
    'loca': loca,
  };
  return _assembleFont(tables: tables, sfVersion: 0x00010000);
}

// Builds GSUB bytes for a single liga rule: [firstGlyph] + [components] → [ligGlyph].
Uint8List _buildGsubBytes({
  required int firstGlyph,
  required List<int> components,
  required int ligGlyph,
}) {
  final int ligRecSize = 4 + components.length * 2;
  final int ligSetSize = 4 + ligRecSize;
  const int coverageSize = 6;
  const int subtableHeaderSize = 8;
  final int subtableSize = subtableHeaderSize + coverageSize + ligSetSize;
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
  const int coverageAbs = subtableAbs + subtableHeaderSize;
  const int ligSetAbs = coverageAbs + coverageSize;
  const int ligRecAbs = ligSetAbs + 4;
  final int totalSize = subtableAbs + subtableSize;

  final Uint8List bytes = Uint8List(totalSize);
  final ByteData v = ByteData.sublistView(bytes);
  v.setUint16(0, 1, Endian.big);
  v.setUint16(2, 0, Endian.big);
  v.setUint16(4, scriptListAbs, Endian.big);
  v.setUint16(6, featureListAbs, Endian.big);
  v.setUint16(8, lookupListAbs, Endian.big);
  v.setUint16(scriptListAbs, 0, Endian.big);
  v.setUint16(featureListAbs, 1, Endian.big);
  bytes[featureListAbs + 2] = 0x6c;
  bytes[featureListAbs + 3] = 0x69;
  bytes[featureListAbs + 4] = 0x67;
  bytes[featureListAbs + 5] = 0x61; // 'liga'
  v.setUint16(featureListAbs + 6, featureTableAbs - featureListAbs, Endian.big);
  v.setUint16(featureTableAbs, 0, Endian.big);
  v.setUint16(featureTableAbs + 2, 1, Endian.big);
  v.setUint16(featureTableAbs + 4, 0, Endian.big);
  v.setUint16(lookupListAbs, 1, Endian.big);
  v.setUint16(lookupListAbs + 2, lookupTableAbs - lookupListAbs, Endian.big);
  v.setUint16(lookupTableAbs, 4, Endian.big);
  v.setUint16(lookupTableAbs + 2, 0, Endian.big);
  v.setUint16(lookupTableAbs + 4, 1, Endian.big);
  v.setUint16(lookupTableAbs + 6, subtableAbs - lookupTableAbs, Endian.big);
  v.setUint16(subtableAbs, 1, Endian.big);
  v.setUint16(subtableAbs + 2, coverageAbs - subtableAbs, Endian.big);
  v.setUint16(subtableAbs + 4, 1, Endian.big);
  v.setUint16(subtableAbs + 6, ligSetAbs - subtableAbs, Endian.big);
  v.setUint16(coverageAbs, 1, Endian.big);
  v.setUint16(coverageAbs + 2, 1, Endian.big);
  v.setUint16(coverageAbs + 4, firstGlyph, Endian.big);
  v.setUint16(ligSetAbs, 1, Endian.big);
  v.setUint16(ligSetAbs + 2, ligRecAbs - ligSetAbs, Endian.big);
  v.setUint16(ligRecAbs, ligGlyph, Endian.big);
  v.setUint16(ligRecAbs + 2, components.length + 1, Endian.big);
  for (int i = 0; i < components.length; i++) {
    v.setUint16(ligRecAbs + 4 + i * 2, components[i], Endian.big);
  }
  return bytes;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  // -------------------------------------------------------------------------
  // Group 0: FontMetrics (Tasks 2.1–2.4)
  // -------------------------------------------------------------------------
  group('FontMetrics', () {
    test('metrics.unitsPerEm matches TextPathResult.unitsPerEm', () {
      final Font font = Font.parse(_buildCurvedFont());
      final TextPathResult result = font.generateGlyphPaths(
        'A',
        fontSize: 16.0,
      );
      expect(font.metrics.unitsPerEm, equals(result.unitsPerEm));
    });

    test('metrics.ascender * scale matches TextPathResult.ascender', () {
      final Font font = Font.parse(_buildCurvedFont());
      final TextPathResult result = font.generateGlyphPaths(
        'A',
        fontSize: 16.0,
      );
      expect(
        font.metrics.ascender * result.scale,
        closeTo(result.ascender, 1e-9),
      );
    });

    test('metrics.descender * scale matches TextPathResult.descender', () {
      final Font font = Font.parse(_buildCurvedFont());
      final TextPathResult result = font.generateGlyphPaths(
        'A',
        fontSize: 16.0,
      );
      expect(
        font.metrics.descender * result.scale,
        closeTo(result.descender, 1e-9),
      );
    });

    test('metrics is accessible without calling generateGlyphPaths first', () {
      final Font font = Font.parse(_buildCurvedFont());
      expect(() => font.metrics, returnsNormally);
      expect(font.metrics.unitsPerEm, greaterThan(0));
    });
  });
  // -------------------------------------------------------------------------
  // Group 1: GlyphBounds unit tests
  // -------------------------------------------------------------------------
  group('GlyphBounds', () {
    test('GlyphBounds.zero() has all fields 0.0', () {
      const GlyphBounds b = GlyphBounds.zero();
      expect(b.minX, equals(0.0));
      expect(b.minY, equals(0.0));
      expect(b.maxX, equals(0.0));
      expect(b.maxY, equals(0.0));
    });

    test('GlyphBounds stores fields correctly', () {
      const GlyphBounds b = GlyphBounds(1.0, 2.0, 3.0, 4.0);
      expect(b.minX, equals(1.0));
      expect(b.minY, equals(2.0));
      expect(b.maxX, equals(3.0));
      expect(b.maxY, equals(4.0));
    });
  });

  // -------------------------------------------------------------------------
  // Group: GlyphPathResult.contours
  // -------------------------------------------------------------------------
  group('GlyphPathResult.contours', () {
    test('space character produces empty contours list', () {
      final Font font = Font.parse(_buildCurvedFont());
      final List<GlyphPathResult> results = font
          .generateGlyphPaths(' ', fontSize: 24.0, normalizeToCubic: false)
          .glyphs;
      expect(results[0].contours, isEmpty);
    });

    test('single-contour glyph produces one Contour', () {
      final Font font = Font.parse(_buildCurvedFont());
      final List<GlyphPathResult> results = font
          .generateGlyphPaths('A', fontSize: 24.0, normalizeToCubic: false)
          .glyphs;
      expect(results[0].contours.length, equals(1));
    });

    test('contour commands start with MoveTo and end with ClosePath', () {
      final Font font = Font.parse(_buildCurvedFont());
      final List<GlyphPathResult> results = font
          .generateGlyphPaths('A', fontSize: 24.0, normalizeToCubic: false)
          .glyphs;
      final Contour c = results[0].contours[0];
      expect(c.commands.first, isA<MoveTo>());
      expect(c.commands.last, isA<ClosePath>());
    });

    test('concatenating contour commands equals GlyphPathResult.commands', () {
      final Font font = Font.parse(_buildCurvedFont());
      final List<GlyphPathResult> results = font
          .generateGlyphPaths('A', fontSize: 24.0, normalizeToCubic: false)
          .glyphs;
      final GlyphPathResult g = results[0];
      final List<PathCommand> fromContours = <PathCommand>[
        for (final Contour c in g.contours) ...c.commands,
      ];
      expect(fromContours.length, equals(g.commands.length));
      for (int i = 0; i < fromContours.length; i++) {
        expect(fromContours[i].runtimeType, equals(g.commands[i].runtimeType));
      }
    });
  });

  // -------------------------------------------------------------------------
  // Group: positionX
  // -------------------------------------------------------------------------
  group('positionX', () {
    test('first glyph positionX is 0.0', () {
      final Font font = Font.parse(_buildCurvedFont());
      final List<GlyphPathResult> results = font
          .generateGlyphPaths('A', fontSize: 24.0)
          .glyphs;
      expect(results[0].positionX, equals(0.0));
    });

    test(
      'second glyph positionX equals first glyph advance width (scale=1)',
      () {
        // glyph 1 advance=600, unitsPerEm=1000, fontSize=1000 → scale=1.0
        // positionX of second 'A' = 600.0
        final Font font = Font.parse(_buildCurvedFont());
        final List<GlyphPathResult> results = font
            .generateGlyphPaths('AA', fontSize: 1000.0)
            .glyphs;
        expect(results[1].positionX, closeTo(600.0, 0.001));
      },
    );

    test(
      'glyph commands are in glyph-local coordinates (both glyphs share same origin)',
      () {
        // Both 'A' glyphs should produce identical command coordinates.
        final Font font = Font.parse(_buildCurvedFont());
        final List<GlyphPathResult> results = font
            .generateGlyphPaths('AA', fontSize: 1000.0, normalizeToCubic: false)
            .glyphs;
        final MoveTo first0 = results[0].commands.whereType<MoveTo>().first;
        final MoveTo first1 = results[1].commands.whereType<MoveTo>().first;
        expect(first0.x, closeTo(first1.x, 0.001));
        expect(first0.y, closeTo(first1.y, 0.001));
      },
    );
  });

  // -------------------------------------------------------------------------
  // Group 2: generateGlyphPaths basic
  // -------------------------------------------------------------------------
  group('generateGlyphPaths basic', () {
    late Font font;

    setUp(() {
      font = Font.parse(_buildCurvedFont());
    });

    test('empty string returns empty list', () {
      final List<GlyphPathResult> results = font
          .generateGlyphPaths('', fontSize: 24.0)
          .glyphs;
      expect(results, isEmpty);
    });

    test('single char returns 1-element list with matching sourceText', () {
      final List<GlyphPathResult> results = font
          .generateGlyphPaths('A', fontSize: 24.0)
          .glyphs;
      expect(results.length, equals(1));
      expect(results[0].sourceText, equals('A'));
    });

    test('two chars return 2-element list in visual order', () {
      // 'A' maps to glyph 1 twice (only 'A' is in cmap, second is also 'A')
      final List<GlyphPathResult> results = font
          .generateGlyphPaths('AA', fontSize: 24.0)
          .glyphs;
      expect(results.length, equals(2));
      expect(results[0].sourceText, equals('A'));
      expect(results[1].sourceText, equals('A'));
    });

    test('advanceWidth matches scaled font hmtx advance', () {
      // glyph 1 advance=600, unitsPerEm=1000, fontSize=1000 → scale=1.0
      final List<GlyphPathResult> results = font
          .generateGlyphPaths('A', fontSize: 1000.0)
          .glyphs;
      expect(results[0].advanceWidth, closeTo(600.0, 0.001));
    });
  });

  // -------------------------------------------------------------------------
  // Group 3: QuadTo → CubicTo normalization
  // -------------------------------------------------------------------------
  group('normalizeToCubic', () {
    test('TrueType glyph with normalizeToCubic: true contains no QuadTo', () {
      final Font font = Font.parse(_buildCurvedFont());
      final List<GlyphPathResult> results = font
          .generateGlyphPaths('A', fontSize: 1000.0, normalizeToCubic: true)
          .glyphs;
      expect(results, isNotEmpty);
      for (final GlyphPathResult g in results) {
        expect(
          g.commands.whereType<QuadTo>(),
          isEmpty,
          reason: 'No QuadTo should remain after normalization',
        );
      }
    });

    test(
      'converted CubicTo control points satisfy 2/3 interpolation formula',
      () {
        // Glyph 1: MoveTo(0,0), QuadTo(50,100, 100,0), ClosePath
        // P=(0,0), Q=(50,100), E=(100,0)
        // c1 = (0 + 2*(50)/3, 0 + 2*(100)/3) = (100/3, 200/3)
        // c2 = (100 + 2*(50-100)/3, 0 + 2*(100-0)/3) = (200/3, 200/3)
        final Font font = Font.parse(_buildCurvedFont());
        final List<GlyphPathResult> results = font
            .generateGlyphPaths('A', fontSize: 1000.0, normalizeToCubic: true)
            .glyphs;
        final CubicTo cubic = results[0].commands.whereType<CubicTo>().first;
        expect(cubic.control1X, closeTo(100.0 / 3.0, 0.001));
        expect(cubic.control1Y, closeTo(200.0 / 3.0, 0.001));
        expect(cubic.control2X, closeTo(200.0 / 3.0, 0.001));
        expect(cubic.control2Y, closeTo(200.0 / 3.0, 0.001));
        expect(cubic.x, closeTo(100.0, 0.001));
        expect(cubic.y, closeTo(0.0, 0.001));
      },
    );

    test('multiple consecutive QuadTo use correct cursor position', () {
      // Glyph: MoveTo(0,0), QuadTo(50,100,100,0), QuadTo(150,100,200,0), ClosePath
      // After conversion of second QuadTo, P=(100,0):
      //   c1 = (100 + 2*(150-100)/3, 0 + 2*(100-0)/3) = (100+100/3, 200/3) = (400/3, 200/3)
      //   c2 = (200 + 2*(150-200)/3, 0 + 2*(100-0)/3) = (200-100/3, 200/3) = (500/3, 200/3)
      final Font font = Font.parse(_buildDoubleQuadFont());
      final List<GlyphPathResult> results = font
          .generateGlyphPaths('A', fontSize: 1000.0, normalizeToCubic: true)
          .glyphs;
      final List<CubicTo> cubics = results[0].commands
          .whereType<CubicTo>()
          .toList();
      expect(cubics.length, equals(2), reason: 'Two QuadTo → two CubicTo');

      // Second CubicTo's control points use cursor=(100,0) as starting point
      expect(cubics[1].control1X, closeTo(400.0 / 3.0, 0.001));
      expect(cubics[1].control1Y, closeTo(200.0 / 3.0, 0.001));
      expect(cubics[1].control2X, closeTo(500.0 / 3.0, 0.001));
      expect(cubics[1].control2Y, closeTo(200.0 / 3.0, 0.001));
    });

    test('with normalizeToCubic: false, TrueType glyph retains QuadTo', () {
      final Font font = Font.parse(_buildCurvedFont());
      final List<GlyphPathResult> results = font
          .generateGlyphPaths('A', fontSize: 1000.0, normalizeToCubic: false)
          .glyphs;
      expect(results[0].commands.whereType<QuadTo>(), isNotEmpty);
    });

    test(
      'default behavior normalizes to cubic (no QuadTo in commands or contours)',
      () {
        // normalization applies to both commands and Contour.commands
        final Font font = Font.parse(_buildCurvedFont());
        final List<GlyphPathResult> results = font
            .generateGlyphPaths('A', fontSize: 1000.0)
            .glyphs;
        for (final GlyphPathResult g in results) {
          expect(
            g.commands.whereType<QuadTo>(),
            isEmpty,
            reason:
                'commands should have no QuadTo with default normalizeToCubic',
          );
          for (final Contour c in g.contours) {
            expect(
              c.commands.whereType<QuadTo>(),
              isEmpty,
              reason:
                  'Contour.commands should have no QuadTo with default normalizeToCubic',
            );
          }
        }
      },
    );

    test('CFF glyph commands unchanged with normalizeToCubic: true', () {
      // CFF already uses CubicTo, so normalization is a no-op
      final Font font = Font.parse(_buildCffFont());
      final List<GlyphPathResult> withoutNorm = font
          .generateGlyphPaths('A', fontSize: 24.0)
          .glyphs;
      final List<GlyphPathResult> withNorm = font
          .generateGlyphPaths('A', fontSize: 24.0, normalizeToCubic: true)
          .glyphs;

      expect(
        withNorm[0].commands.length,
        equals(withoutNorm[0].commands.length),
      );
      for (int i = 0; i < withNorm[0].commands.length; i++) {
        expect(
          withNorm[0].commands[i].runtimeType,
          equals(withoutNorm[0].commands[i].runtimeType),
        );
      }
      // No QuadTo should be present in either (CFF uses cubics)
      expect(withNorm[0].commands.whereType<QuadTo>(), isEmpty);
    });
  });

  // -------------------------------------------------------------------------
  // Group 4: Bounding box calculation (tasks 4.1–4.3)
  // -------------------------------------------------------------------------
  group('generateGlyphPaths bounds', () {
    test('bounds reflect curve extrema for all on-curve endpoints', () {
      // Glyph: MoveTo(0,0), QuadTo(50,100, 100,0), ClosePath at scale=1.
      // Endpoints: (0,0) and (100,0). Curve extremum Y at t=0.5: B_y(0.5)=50.
      // maxX=100 (endpoint), maxY=50 (extremum), minY=0 (endpoints).
      final Font font = Font.parse(_buildCurvedFont());
      final List<GlyphPathResult> results = font
          .generateGlyphPaths('A', fontSize: 1000.0, normalizeToCubic: false)
          .glyphs;
      final GlyphBounds b = results[0].bounds;
      expect(b.minX, closeTo(0.0, 0.001));
      expect(b.maxX, closeTo(100.0, 0.001));
      expect(b.minY, closeTo(0.0, 0.001));
      expect(b.maxY, closeTo(50.0, 0.001));
    });

    test('empty glyph (space) returns GlyphBounds.zero', () {
      final Font font = Font.parse(_buildCurvedFont());
      final List<GlyphPathResult> results = font
          .generateGlyphPaths(' ', fontSize: 1000.0)
          .glyphs;
      expect(results[0].bounds.minX, equals(0.0));
      expect(results[0].bounds.minY, equals(0.0));
      expect(results[0].bounds.maxX, equals(0.0));
      expect(results[0].bounds.maxY, equals(0.0));
    });

    test(
      'extrema-based AABB: maxY reflects actual curve peak, not control point',
      () {
        // QuadTo(50,100, 100,0) from (0,0): control Y=100, actual extremum Y=50.
        // Bounds must use the extremum (tight AABB), not the control-point envelope.
        final Font font = Font.parse(_buildCurvedFont());
        final List<GlyphPathResult> results = font
            .generateGlyphPaths('A', fontSize: 1000.0, normalizeToCubic: false)
            .glyphs;
        expect(results[0].bounds.maxY, closeTo(50.0, 0.001));
      },
    );

    test(
      'normalizeToCubic: true and false produce the same extrema-based maxY',
      () {
        // QuadTo→CubicTo conversion does not change the geometric curve extent.
        // Both modes should report the same actual curve peak maxY ≈ 50.
        final Font font = Font.parse(_buildCurvedFont());
        final List<GlyphPathResult> results = font
            .generateGlyphPaths('A', fontSize: 1000.0, normalizeToCubic: true)
            .glyphs;
        expect(results[0].bounds.maxY, closeTo(50.0, 0.001));
      },
    );

    test(
      'both normalizeToCubic modes produce non-zero, equal extrema-based bounds',
      () {
        // Extrema are geometry-based: QuadTo and its CubicTo equivalent share the
        // same actual curve peak, so maxY is equal across both modes.
        final Font font = Font.parse(_buildCurvedFont());
        final GlyphBounds quadBounds = font
            .generateGlyphPaths('A', fontSize: 1000.0, normalizeToCubic: false)
            .glyphs
            .first
            .bounds;
        final GlyphBounds cubicBounds = font
            .generateGlyphPaths('A', fontSize: 1000.0, normalizeToCubic: true)
            .glyphs
            .first
            .bounds;
        expect(quadBounds.maxY, greaterThan(0.0));
        expect(cubicBounds.maxY, greaterThan(0.0));
        expect(quadBounds.maxY, closeTo(cubicBounds.maxY, 0.001));
      },
    );
  });

  // -------------------------------------------------------------------------
  // Group: generateRawGlyphPaths (font-unit coordinates)
  // -------------------------------------------------------------------------
  group('generateRawGlyphPaths', () {
    test('returns font-unit coordinates (scale = 1.0)', () {
      // unitsPerEm = 1000, advance = 600 → advanceWidth should equal 600.0
      final Font font = Font.parse(_buildCurvedFont());
      final List<GlyphPathResult> results = font
          .generateRawGlyphPaths('A')
          .glyphs;
      expect(results.length, equals(1));
      expect(results[0].advanceWidth, closeTo(600.0, 0.001));
    });

    test(
      'yields same coordinates as generateGlyphPaths(fontSize: unitsPerEm)',
      () {
        final Font font = Font.parse(_buildCurvedFont());
        final List<GlyphPathResult> fromRaw = font
            .generateRawGlyphPaths('A', normalizeToCubic: false)
            .glyphs;
        final List<GlyphPathResult> withUnitsPerEm = font
            .generateGlyphPaths(
              'A',
              fontSize: font.metrics.unitsPerEm,
              normalizeToCubic: false,
            )
            .glyphs;
        expect(
          fromRaw[0].advanceWidth,
          closeTo(withUnitsPerEm[0].advanceWidth, 0.001),
        );
        expect(
          fromRaw[0].bounds.maxX,
          closeTo(withUnitsPerEm[0].bounds.maxX, 0.001),
        );
        expect(
          fromRaw[0].bounds.maxY,
          closeTo(withUnitsPerEm[0].bounds.maxY, 0.001),
        );
      },
    );

    test(
      'raw coordinates scaled by fontSize/unitsPerEm match explicit fontSize',
      () {
        const double fontSize = 24.0;
        final Font font = Font.parse(_buildCurvedFont());
        final List<GlyphPathResult> fromRaw = font
            .generateRawGlyphPaths('A', normalizeToCubic: false)
            .glyphs;
        final List<GlyphPathResult> fromExplicit = font
            .generateGlyphPaths(
              'A',
              fontSize: fontSize,
              normalizeToCubic: false,
            )
            .glyphs;
        final double scale = fontSize / font.metrics.unitsPerEm;
        expect(
          fromRaw[0].advanceWidth * scale,
          closeTo(fromExplicit[0].advanceWidth, 0.001),
        );
        expect(
          fromRaw[0].bounds.maxX * scale,
          closeTo(fromExplicit[0].bounds.maxX, 0.001),
        );
      },
    );
  });

  // -------------------------------------------------------------------------
  // Group: GlyphPathResult.commands lazy caching
  // -------------------------------------------------------------------------
  group('GlyphPathResult.commands lazy caching', () {
    test('repeated access to commands returns identical list object', () {
      final Font font = Font.parse(_buildCurvedFont());
      final GlyphPathResult g = font
          .generateGlyphPaths('A', fontSize: 24.0, normalizeToCubic: false)
          .glyphs[0];
      final List<PathCommand> first = g.commands;
      final List<PathCommand> second = g.commands;
      expect(identical(first, second), isTrue);
    });

    test('commands content equals contours flattened (regression guard)', () {
      final Font font = Font.parse(_buildCurvedFont());
      final GlyphPathResult g = font
          .generateGlyphPaths('A', fontSize: 24.0, normalizeToCubic: false)
          .glyphs[0];
      final List<PathCommand> fromContours = <PathCommand>[
        for (final Contour c in g.contours) ...c.commands,
      ];
      expect(g.commands.length, equals(fromContours.length));
      for (int i = 0; i < fromContours.length; i++) {
        expect(g.commands[i].runtimeType, equals(fromContours[i].runtimeType));
      }
    });
  });

  // -------------------------------------------------------------------------
  // Group 5: Ligature sourceText
  // -------------------------------------------------------------------------
  group('generateGlyphPaths ligature', () {
    test('ligature glyph sourceText spans both source characters', () {
      final Font font = Font.parse(_buildLigatureFont());
      final List<GlyphPathResult> results = font
          .generateGlyphPaths('fi', fontSize: 24.0, ligatures: true)
          .glyphs;
      // 'fi' → one ligature glyph
      expect(results.length, equals(1));
      expect(results[0].sourceText, equals('fi'));
    });

    test('without ligatures, fi produces two separate results', () {
      final Font font = Font.parse(_buildLigatureFont());
      final List<GlyphPathResult> results = font
          .generateGlyphPaths('fi', fontSize: 24.0, ligatures: false)
          .glyphs;
      expect(results.length, equals(2));
      expect(results[0].sourceText, equals('f'));
      expect(results[1].sourceText, equals('i'));
    });
  });

  // -------------------------------------------------------------------------
  // Group 6: fontSize validation
  // -------------------------------------------------------------------------
  group('generateGlyphPaths fontSize validation', () {
    late Font font;

    setUp(() {
      font = Font.parse(_buildCurvedFont());
    });

    test('fontSize: double.nan throws ArgumentError', () {
      expect(
        () => font.generateGlyphPaths('A', fontSize: double.nan),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('fontSize: double.infinity throws ArgumentError', () {
      expect(
        () => font.generateGlyphPaths('A', fontSize: double.infinity),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('fontSize: double.negativeInfinity throws ArgumentError', () {
      expect(
        () => font.generateGlyphPaths('A', fontSize: double.negativeInfinity),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('fontSize: 0.0 throws ArgumentError', () {
      expect(
        () => font.generateGlyphPaths('A', fontSize: 0.0),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('fontSize: -1.0 throws ArgumentError', () {
      expect(
        () => font.generateGlyphPaths('A', fontSize: -1.0),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('fontSize: 24.0 returns valid TextPathResult without throwing', () {
      expect(
        () => font.generateGlyphPaths('A', fontSize: 24.0),
        returnsNormally,
      );
      final TextPathResult result = font.generateGlyphPaths(
        'A',
        fontSize: 24.0,
      );
      expect(result.glyphs, isNotEmpty);
    });

    test(
      'fontSize exceeding ResourceLimits.maxFontSize throws ArgumentError',
      () {
        // An extreme but technically finite/positive fontSize must still be
        // rejected: without an upper bound, `fontSize / unitsPerEm` scaling
        // can push glyph coordinates to literal Infinity or to scientific
        // notation, corrupting SVG/PDF export syntax.
        expect(
          () => font.generateGlyphPaths(
            'A',
            fontSize: ResourceLimits.maxFontSize + 1,
          ),
          throwsA(isA<ArgumentError>()),
        );
      },
    );

    test(
      'fontSize: double.maxFinite (finite but astronomically large) throws ArgumentError',
      () {
        expect(
          () => font.generateGlyphPaths('A', fontSize: double.maxFinite),
          throwsA(isA<ArgumentError>()),
        );
      },
    );

    test('fontSize: exactly ResourceLimits.maxFontSize returns normally', () {
      expect(
        () =>
            font.generateGlyphPaths('A', fontSize: ResourceLimits.maxFontSize),
        returnsNormally,
      );
    });

    test(
      'measureText: fontSize exceeding ResourceLimits.maxFontSize throws ArgumentError',
      () {
        expect(
          () => font.measureText('A', fontSize: ResourceLimits.maxFontSize + 1),
          throwsA(isA<ArgumentError>()),
        );
      },
    );

    test(
      'generateRawGlyphPaths returns design-unit TextPathResult without throwing',
      () {
        expect(() => font.generateRawGlyphPaths('A'), returnsNormally);
        final TextPathResult result = font.generateRawGlyphPaths('A');
        expect(result.glyphs, isNotEmpty);
      },
    );
  });

  // -------------------------------------------------------------------------
  // Group: GlyphPathResult immutability
  // -------------------------------------------------------------------------
  group('GlyphPathResult immutability', () {
    late Font font;

    setUp(() {
      font = Font.parse(_buildCurvedFont());
    });

    test('contours.clear() throws UnsupportedError', () {
      final GlyphPathResult g = font
          .generateGlyphPaths('A', fontSize: 24.0)
          .glyphs[0];
      expect(() => g.contours.clear(), throwsUnsupportedError);
    });

    test('contours.add(...) throws UnsupportedError', () {
      final GlyphPathResult g = font
          .generateGlyphPaths('A', fontSize: 24.0)
          .glyphs[0];
      final Contour dummy = g.contours[0];
      expect(() => g.contours.add(dummy), throwsUnsupportedError);
    });

    test('commands.add(MoveTo(0, 0)) throws UnsupportedError', () {
      final GlyphPathResult g = font
          .generateGlyphPaths('A', fontSize: 24.0)
          .glyphs[0];
      expect(() => g.commands.add(MoveTo(0, 0)), throwsUnsupportedError);
    });

    test('commands.clear() throws UnsupportedError', () {
      final GlyphPathResult g = font
          .generateGlyphPaths('A', fontSize: 24.0)
          .glyphs[0];
      expect(() => g.commands.clear(), throwsUnsupportedError);
    });
  });

  // -------------------------------------------------------------------------
  // Group 7: measureText fontSize validation
  // -------------------------------------------------------------------------
  group('measureText fontSize validation', () {
    late Font font;

    setUp(() {
      font = Font.parse(_buildCurvedFont());
    });

    test('fontSize: double.nan throws ArgumentError', () {
      expect(
        () => font.measureText('A', fontSize: double.nan),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('fontSize: double.infinity throws ArgumentError', () {
      expect(
        () => font.measureText('A', fontSize: double.infinity),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('fontSize: 0.0 throws ArgumentError', () {
      expect(
        () => font.measureText('A', fontSize: 0.0),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('fontSize: -1.0 throws ArgumentError', () {
      expect(
        () => font.measureText('A', fontSize: -1.0),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('fontSize: 24.0 returns valid width without throwing', () {
      expect(() => font.measureText('A', fontSize: 24.0), returnsNormally);
      final double width = font.measureText('A', fontSize: 24.0).width;
      expect(width, greaterThan(0.0));
      expect(width.isFinite, isTrue);
    });
  });
}
