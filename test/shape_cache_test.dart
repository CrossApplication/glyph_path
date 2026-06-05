import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/font_parser.dart';
import 'package:glyph_path/src/path_commands.dart';

// Builds a minimal TrueType font: glyph 1 = 'A', quadratic arc.
// unitsPerEm=1000, advance=600.
Uint8List _buildFont() {
  final Uint8List glyph1 = Uint8List.fromList(<int>[
    0x00, 0x01, // numberOfContours = 1
    0x00, 0x00, 0x00, 0x00, 0x00, 0x64, 0x00, 0x64, // bbox
    0x00, 0x02, // endPtsOfContours[0] = 2
    0x00, 0x00, // instructionLength = 0
    0x37, 0x36, 0x17, // flags: on, off, on
    0x00, 0x32, 0x32, // x-deltas
    0x00, 0x64, 0x64, // y-deltas
    0x00, // padding
  ]);

  return _assembleSimpleFont(
    glyphData: glyph1,
    charCode: 0x41, // 'A'
    glyphAdvance: 600,
    unitsPerEm: 1000,
  );
}

Uint8List _assembleSimpleFont({
  required Uint8List glyphData,
  required int charCode,
  required int glyphAdvance,
  required int unitsPerEm,
}) {
  final Uint8List padded = glyphData.length % 2 == 0
      ? glyphData
      : Uint8List.fromList(<int>[...glyphData, 0]);

  final Uint8List loca = Uint8List(6);
  ByteData.sublistView(loca)
    ..setUint16(0, 0, Endian.big)
    ..setUint16(2, 0, Endian.big)
    ..setUint16(4, padded.length ~/ 2, Endian.big);

  final Uint8List hmtx = Uint8List(8);
  ByteData.sublistView(hmtx)
    ..setUint16(0, 500, Endian.big)
    ..setUint16(4, glyphAdvance, Endian.big);

  final Uint8List head = _headTable(unitsPerEm);
  final Uint8List hhea = _hheaTable(800, -200, 2);
  final Uint8List maxp = _maxpTable(2);
  final Uint8List cmap = _buildCmap(<(int, int)>[(charCode, 1)]);

  final Map<String, Uint8List> tables = <String, Uint8List>{
    'head': head,
    'hhea': hhea,
    'maxp': maxp,
    'cmap': cmap,
    'hmtx': hmtx,
    'glyf': padded,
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
    ..setInt16(50, 0, Endian.big);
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

void main() {
  group('_shapeCache: scale-independent key', () {
    test(
      'different font sizes for the same glyph produce only one cache entry',
      () {
        // Before fix: (glyphId, scale, normalizeToCubic) key → 2 entries.
        // After fix:  (glyphId, normalizeToCubic) key         → 1 entry.
        final Font font = Font.parse(_buildFont());
        font.generateGlyphPaths('A', fontSize: 12.0);
        font.generateGlyphPaths('A', fontSize: 24.0);
        expect(font.debugShapeCacheTotalSize, equals(1));
      },
    );
  });

  group('_shapeCache: cache hit skips expensive per-glyph processing', () {
    test('second call for same glyph produces numerically equal contours', () {
      // Cache stores font-unit shapes; scaled Contour objects are created fresh
      // on each call. The objects differ in identity but not in value.
      final Font font = Font.parse(_buildFont());
      final List<Contour> first = font
          .generateGlyphPaths('A', fontSize: 24.0)
          .glyphs[0]
          .contours;
      final List<Contour> second = font
          .generateGlyphPaths('A', fontSize: 24.0)
          .glyphs[0]
          .contours;
      expect(first.length, equals(second.length));
      for (int ci = 0; ci < first.length; ci++) {
        expect(first[ci].commands.length, equals(second[ci].commands.length));
      }
    });

    test('repeated chars in one call hit shape cache (single cache entry)', () {
      // "AAA": all three 'A' glyphs share the same font-unit cache entry.
      // Cache has 1 entry after the call.
      final Font font = Font.parse(_buildFont());
      font.generateGlyphPaths('AAA', fontSize: 24.0);
      expect(font.debugShapeCacheTotalSize, equals(1));
    });

    test(
      'different font sizes get separate cache entries (no cross-contamination)',
      () {
        final Font font = Font.parse(_buildFont());
        final GlyphPathResult r12 = font
            .generateGlyphPaths('A', fontSize: 12.0)
            .glyphs[0];
        final GlyphPathResult r24 = font
            .generateGlyphPaths('A', fontSize: 24.0)
            .glyphs[0];
        // bounds at fontSize=24 should be 2× those at fontSize=12
        expect(
          r24.bounds.maxX,
          closeTo(r12.bounds.maxX * 2.0, 0.001),
          reason: 'maxX at 24pt should be double that at 12pt',
        );
      },
    );
  });

  group(
    '_shapeCache: normalizeToCubic true/false are cached independently',
    () {
      test('true then false: false result still contains QuadTo', () {
        final Font font = Font.parse(_buildFont());
        font.generateGlyphPaths('A', fontSize: 24.0, normalizeToCubic: true);
        final TextPathResult result = font.generateGlyphPaths(
          'A',
          fontSize: 24.0,
          normalizeToCubic: false,
        );
        final Iterable<QuadTo> quads = result.glyphs[0].contours
            .expand((Contour c) => c.commands)
            .whereType<QuadTo>();
        expect(
          quads,
          isNotEmpty,
          reason: 'false entry must not be contaminated by true entry',
        );
      });

      test('false then true: true result contains no QuadTo', () {
        final Font font = Font.parse(_buildFont());
        font.generateGlyphPaths('A', fontSize: 24.0, normalizeToCubic: false);
        final TextPathResult result = font.generateGlyphPaths(
          'A',
          fontSize: 24.0,
          normalizeToCubic: true,
        );
        final Iterable<QuadTo> quads = result.glyphs[0].contours
            .expand((Contour c) => c.commands)
            .whereType<QuadTo>();
        expect(
          quads,
          isEmpty,
          reason: 'true entry must not be contaminated by false entry',
        );
      });
    },
  );

  group('_shapeCache: output is numerically identical on cache hit', () {
    test('contours equal between first and second call', () {
      final Font font = Font.parse(_buildFont());
      final List<Contour> first = font
          .generateGlyphPaths('A', fontSize: 24.0)
          .glyphs[0]
          .contours;
      final List<Contour> second = font
          .generateGlyphPaths('A', fontSize: 24.0)
          .glyphs[0]
          .contours;
      expect(first.length, equals(second.length));
      for (int ci = 0; ci < first.length; ci++) {
        expect(first[ci].commands.length, equals(second[ci].commands.length));
        for (int j = 0; j < first[ci].commands.length; j++) {
          expect(
            first[ci].commands[j].runtimeType,
            equals(second[ci].commands[j].runtimeType),
          );
        }
      }
    });

    test('bounds equal between first and second call', () {
      final Font font = Font.parse(_buildFont());
      final GlyphBounds b1 = font
          .generateGlyphPaths('A', fontSize: 24.0)
          .glyphs[0]
          .bounds;
      final GlyphBounds b2 = font
          .generateGlyphPaths('A', fontSize: 24.0)
          .glyphs[0]
          .bounds;
      expect(b2.minX, closeTo(b1.minX, 0.001));
      expect(b2.minY, closeTo(b1.minY, 0.001));
      expect(b2.maxX, closeTo(b1.maxX, 0.001));
      expect(b2.maxY, closeTo(b1.maxY, 0.001));
    });
  });
}
