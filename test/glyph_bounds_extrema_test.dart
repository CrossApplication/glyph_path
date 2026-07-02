import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/font_parser.dart';
import 'package:glyph_path/src/path_commands.dart';

// Builds a minimal TrueType font with glyph 1 ('A') being:
//   on-curve (0,0) → off-curve (50,100) → on-curve (100,0)
// Produces: MoveTo(0,0), QuadTo(50,100, 100,0), ClosePath at scale=1.0
// unitsPerEm=1000 → use fontSize=1000 for scale=1.0.
Uint8List _buildQuadraticArcFont() {
  final Uint8List glyph1 = Uint8List.fromList(<int>[
    0x00, 0x01, // numberOfContours = 1
    0x00, 0x00, // xMin = 0
    0x00, 0x00, // yMin = 0
    0x00, 0x64, // xMax = 100
    0x00, 0x64, // yMax = 100 (control point envelope)
    0x00, 0x02, // endPtsOfContours[0] = 2
    0x00, 0x00, // instructionLength = 0
    0x37, 0x36, 0x17, // flags: on, off, on
    0x00, 0x32, 0x32, // x-deltas: 0, 50, 50
    0x00, 0x64, 0x64, // y-deltas: 0, +100, -100
    0x00, // padding
  ]);
  return _buildSimpleFont(glyph1);
}

Uint8List _buildSimpleFont(Uint8List glyphData) {
  final Uint8List padded = glyphData.length % 2 == 0
      ? glyphData
      : Uint8List.fromList(<int>[...glyphData, 0]);

  final Uint8List loca = Uint8List(6);
  ByteData.sublistView(loca)
    ..setUint16(0, 0, Endian.big)
    ..setUint16(2, 0, Endian.big)
    ..setUint16(4, padded.length ~/ 2, Endian.big);

  final Uint8List head = _buildHead(1000);
  final Uint8List hhea = _buildHhea(800, -200, 2);
  final Uint8List maxp = _buildMaxp(2);
  final Uint8List cmap = _buildCmap(<(int, int)>[(0x41, 1)]);
  final Uint8List hmtx = Uint8List(8);
  ByteData.sublistView(hmtx)
    ..setUint16(0, 500, Endian.big)
    ..setUint16(4, 600, Endian.big);

  return _assembleFont(<String, Uint8List>{
    'head': head,
    'hhea': hhea,
    'maxp': maxp,
    'cmap': cmap,
    'hmtx': hmtx,
    'glyf': padded,
    'loca': loca,
  });
}

Uint8List _buildHead(int unitsPerEm) {
  final Uint8List b = Uint8List(54);
  ByteData.sublistView(b)
    ..setUint32(0, 0x00010000, Endian.big)
    ..setUint32(12, 0x5F0F3CF5, Endian.big)
    ..setUint16(18, unitsPerEm, Endian.big)
    ..setInt16(50, 0, Endian.big);
  return b;
}

Uint8List _buildHhea(int ascender, int descender, int numHMetrics) {
  final Uint8List b = Uint8List(36);
  ByteData.sublistView(b)
    ..setUint32(0, 0x00010000, Endian.big)
    ..setInt16(4, ascender, Endian.big)
    ..setInt16(6, descender, Endian.big)
    ..setUint16(34, numHMetrics, Endian.big);
  return b;
}

Uint8List _buildMaxp(int numGlyphs) {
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

Uint8List _assembleFont(Map<String, Uint8List> tables) {
  final List<String> names = tables.keys.toList()..sort();
  final int numTables = names.length;
  int cur = 12 + numTables * 16;
  final Map<String, int> offsets = <String, int>{};
  for (final String n in names) {
    offsets[n] = cur;
    cur += tables[n]!.length;
    if (cur % 4 != 0) cur += 4 - cur % 4;
  }
  final Uint8List font = Uint8List(cur);
  final ByteData fv = ByteData.sublistView(font);
  fv.setUint32(0, 0x00010000, Endian.big);
  fv.setUint16(4, numTables, Endian.big);
  int dp = 12;
  for (final String n in names) {
    for (int i = 0; i < 4; i++) font[dp + i] = n.codeUnitAt(i);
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
  // ---------------------------------------------------------------------------
  // CubicTo extrema-based bounds (normalizeToCubic: true)
  // ---------------------------------------------------------------------------
  group('GlyphBounds: CubicTo extrema-based bounds', () {
    test(
      'CubicTo bounds maxY is less than control-point Y (extrema, not envelope)',
      () {
        // The quadratic arc font produces QuadTo(50,100, 100,0) from (0,0).
        // With normalizeToCubic:true, this becomes CubicTo with control points
        // at approx (33.3, 66.7) and (66.7, 66.7). The actual curve max Y ≈ 50.
        // Before fix: bounds.maxY ≈ 66.7 (control-point envelope).
        // After fix:  bounds.maxY ≈ 50   (actual extremum).
        final Font font = Font.parse(_buildQuadraticArcFont());
        final GlyphPathResult r = font
            .generateGlyphPaths('A', fontSize: 1000.0, normalizeToCubic: true)
            .glyphs[0];
        // Control point Y ≈ 66.7; actual extremum ≈ 50 → threshold 60 distinguishes them.
        expect(
          r.bounds.maxY,
          lessThan(60.0),
          reason:
              'extrema-based bounds must be tighter than the control-point envelope',
        );
      },
    );
  });

  // ---------------------------------------------------------------------------
  // QuadTo extrema-based bounds (normalizeToCubic: false)
  // ---------------------------------------------------------------------------
  group('GlyphBounds: QuadTo extrema-based bounds', () {
    test(
      'QuadTo bounds maxY is less than control-point Y (extrema, not envelope)',
      () {
        // QuadTo(50,100, 100,0) from (0,0): control Y=100, actual extremum Y=50.
        // Before fix: bounds.maxY = 100 (control-point).
        // After fix:  bounds.maxY = 50  (actual extremum).
        final Font font = Font.parse(_buildQuadraticArcFont());
        final GlyphPathResult r = font
            .generateGlyphPaths('A', fontSize: 1000.0, normalizeToCubic: false)
            .glyphs[0];
        // Control point Y=100; actual extremum Y=50 → threshold 80 distinguishes.
        expect(
          r.bounds.maxY,
          lessThan(80.0),
          reason:
              'extrema-based bounds must be tighter than the control-point Y',
        );
      },
    );
  });

  // ---------------------------------------------------------------------------
  // GlyphBounds.scale(factor)
  // ---------------------------------------------------------------------------
  group('GlyphBounds.scale', () {
    test('scale multiplies each field by the given factor', () {
      const GlyphBounds bounds = GlyphBounds(2.0, 3.0, 8.0, 9.0);
      final GlyphBounds scaled = bounds.scale(0.5);
      expect(scaled.minX, closeTo(1.0, 1e-9));
      expect(scaled.minY, closeTo(1.5, 1e-9));
      expect(scaled.maxX, closeTo(4.0, 1e-9));
      expect(scaled.maxY, closeTo(4.5, 1e-9));
    });

    test('scale by 1.0 returns equivalent bounds', () {
      const GlyphBounds bounds = GlyphBounds(1.0, 2.0, 3.0, 4.0);
      final GlyphBounds scaled = bounds.scale(1.0);
      expect(scaled.minX, closeTo(1.0, 1e-9));
      expect(scaled.minY, closeTo(2.0, 1e-9));
      expect(scaled.maxX, closeTo(3.0, 1e-9));
      expect(scaled.maxY, closeTo(4.0, 1e-9));
    });
  });
}
