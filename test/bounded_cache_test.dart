import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/font_parser.dart';

// Builds a 5-glyph TrueType font:
//   glyph 0 = .notdef (empty)
//   glyph 1 = 'A' (0x41)
//   glyph 2 = 'B' (0x42)
//   glyph 3 = 'C' (0x43)
//   glyph 4 = 'D' (0x44)
// Each non-zero glyph uses the same minimal quadratic arc outline.
Uint8List _buildFourGlyphFont() {
  return _buildMultiGlyphFont(5, <(int, int)>[
    (0x41, 1),
    (0x42, 2),
    (0x43, 3),
    (0x44, 4),
  ]);
}

Uint8List _buildSingleGlyphFont() {
  return _buildMultiGlyphFont(2, <(int, int)>[(0x41, 1)]);
}

Uint8List _buildMultiGlyphFont(int numGlyphs, List<(int, int)> charMappings) {
  final Uint8List rawGlyph = Uint8List.fromList(<int>[
    0x00, 0x01, // numberOfContours = 1
    0x00, 0x00, 0x00, 0x00, 0x00, 0x64, 0x00, 0x64, // bbox
    0x00, 0x02, // endPtsOfContours[0] = 2
    0x00, 0x00, // instructionLength = 0
    0x37, 0x36, 0x17, // flags: on, off, on
    0x00, 0x32, 0x32, // x-deltas
    0x00, 0x64, 0x64, // y-deltas
    0x00, // padding
  ]);
  final Uint8List paddedGlyph = rawGlyph.length % 2 == 0
      ? rawGlyph
      : Uint8List.fromList(<int>[...rawGlyph, 0]);
  final int glyphSize = paddedGlyph.length;

  // glyfData: (numGlyphs-1) copies — glyph 0 is empty, glyphs 1..(n-1) each have an outline.
  final Uint8List glyfData = Uint8List((numGlyphs - 1) * glyphSize);
  for (int i = 0; i < numGlyphs - 1; i++) {
    glyfData.setRange(i * glyphSize, (i + 1) * glyphSize, paddedGlyph);
  }

  // loca (short format): numGlyphs+1 uint16 word-offset entries.
  // glyph 0: [0,0) = empty; glyph k (k>=1): [(k-1)*glyphSize, k*glyphSize).
  final Uint8List loca = Uint8List((numGlyphs + 1) * 2);
  final ByteData locaView = ByteData.sublistView(loca);
  locaView.setUint16(0, 0, Endian.big); // glyph 0 start word-offset
  locaView.setUint16(
    2,
    0,
    Endian.big,
  ); // glyph 0 end = glyph 1 start (empty .notdef)
  for (int g = 1; g < numGlyphs; g++) {
    locaView.setUint16((g + 1) * 2, (g * glyphSize) ~/ 2, Endian.big);
  }

  // hmtx: numGlyphs long metrics, all advanceWidth=600.
  final Uint8List hmtx = Uint8List(numGlyphs * 4);
  final ByteData hmtxView = ByteData.sublistView(hmtx);
  for (int i = 0; i < numGlyphs; i++) {
    hmtxView.setUint16(i * 4, 600, Endian.big);
    hmtxView.setInt16(i * 4 + 2, 0, Endian.big);
  }

  final Map<String, Uint8List> tables = <String, Uint8List>{
    'head': _headTable(1000),
    'hhea': _hheaTable(800, -200, numGlyphs),
    'maxp': _maxpTable(numGlyphs),
    'cmap': _buildCmap(charMappings),
    'hmtx': hmtx,
    'glyf': glyfData,
    'loca': loca,
  };
  return _assembleFont(tables: tables, sfVersion: 0x00010000);
}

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
  for (final (int, int, int) sg in segs) {
    v.setUint16(pos, sg.$2, Endian.big);
    pos += 2;
  }
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  for (final (int, int, int) sg in segs) {
    v.setUint16(pos, sg.$1, Endian.big);
    pos += 2;
  }
  for (final (int, int, int) sg in segs) {
    v.setInt16(pos, sg.$3, Endian.big);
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

void main() {
  group('Bounded glyph cache: _glyphCache size limit', () {
    // Task 2.1: maxCacheSize: 3 で 4 グリフを描画 → キャッシュが 3 エントリ以下であること
    test(
      'rendering 4 distinct glyphs with maxCacheSize:3 keeps at most 3 entries in glyph cache',
      () {
        final FontParser font = FontParser.parse(
          _buildFourGlyphFont(),
          maxCacheSize: 3,
        );
        font.generateGlyphPaths('ABCD', fontSize: 12.0);
        expect(font.debugGlyphCacheSize, lessThanOrEqualTo(3));
      },
    );

    // Task 2.2: A→B→C→A(別スケール)→D の順で描画 → B が evict され A が残ること
    test(
      'LRU eviction: re-accessing A before inserting D keeps A and evicts B',
      () {
        final FontParser font = FontParser.parse(
          _buildFourGlyphFont(),
          maxCacheSize: 3,
        );
        // Fill cache with A(glyphId=1), B(glyphId=2), C(glyphId=3)
        font.generateGlyphPaths('A', fontSize: 12.0);
        font.generateGlyphPaths('B', fontSize: 12.0);
        font.generateGlyphPaths('C', fontSize: 12.0);
        // Access A again at a different scale to move it to MRU in the glyph cache.
        // Using a different fontSize forces a scaled-cache miss, causing _renderTrueTypeGlyph
        // to call _glyphCache.get(1), which promotes A to MRU.
        font.generateGlyphPaths('A', fontSize: 24.0);
        // Insert D — should evict B (now LRU) but keep A.
        font.generateGlyphPaths('D', fontSize: 12.0);
        expect(
          font.debugGlyphCacheContains(1),
          isTrue,
          reason: 'A (glyphId 1) must survive',
        );
        expect(
          font.debugGlyphCacheContains(2),
          isFalse,
          reason: 'B (glyphId 2) must be evicted',
        );
      },
    );
  });

  group('Bounded scaled-path cache: _scaledCache size limit', () {
    // Task 2.3: maxCacheSize: 2 で同一グリフを 3 スケールで描画 → エントリが 2 以下であること
    test(
      'rendering one glyph at 3 font sizes with maxCacheSize:2 keeps at most 2 scale entries',
      () {
        final FontParser font = FontParser.parse(
          _buildSingleGlyphFont(),
          maxCacheSize: 2,
        );
        font.generateGlyphPaths('A', fontSize: 12.0);
        font.generateGlyphPaths('A', fontSize: 24.0);
        font.generateGlyphPaths('A', fontSize: 36.0);
        expect(font.debugScaledCacheScaleCount(1), lessThanOrEqualTo(2));
      },
    );
  });

  group('Bounded shape cache: _shapeCache size limit', () {
    // Task 2.4: maxCacheSize: 2 で同一グリフを 3 (scale, normalizeToCubic) で描画 → エントリが 2 以下
    test(
      'rendering one glyph with 3 (scale, normalizeToCubic) combos keeps at most 2 shape entries',
      () {
        final FontParser font = FontParser.parse(
          _buildSingleGlyphFont(),
          maxCacheSize: 2,
        );
        font.generateGlyphPaths('A', fontSize: 24.0, normalizeToCubic: true);
        font.generateGlyphPaths('A', fontSize: 24.0, normalizeToCubic: false);
        font.generateGlyphPaths('A', fontSize: 12.0, normalizeToCubic: true);
        expect(font.debugShapeCacheTotalSize, lessThanOrEqualTo(2));
      },
    );
  });

  group('maxCacheSize default value', () {
    // Task 2.5: デフォルトコンストラクタで maxCacheSize が 256 であること
    test('default maxCacheSize is 256', () {
      final FontParser font = FontParser.parse(_buildSingleGlyphFont());
      expect(font.debugMaxCacheSize, equals(256));
    });
  });
}
