import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/font_parser.dart';
import 'package:glyph_path/src/path_commands.dart';

// Minimal TrueType font: glyph 1 ('A') is a curved glyph.
// unitsPerEm=2048, ascender=1600, descender=-400.
Uint8List _buildFont({int unitsPerEm = 2048}) {
  final Uint8List glyph1 = Uint8List.fromList(<int>[
    0x00,
    0x01,
    0x00,
    0x00,
    0x00,
    0x00,
    0x00,
    0x64,
    0x00,
    0x64,
    0x00,
    0x02,
    0x00,
    0x00,
    0x37,
    0x36,
    0x17,
    0x00,
    0x32,
    0x32,
    0x00,
    0x64,
    0x64,
    0x00,
  ]);

  final Uint8List padded = glyph1.length % 2 == 0
      ? glyph1
      : Uint8List.fromList(<int>[...glyph1, 0]);

  final Uint8List loca = Uint8List(6);
  final ByteData lv = ByteData.sublistView(loca);
  lv.setUint16(0, 0, Endian.big);
  lv.setUint16(2, 0, Endian.big);
  lv.setUint16(4, padded.length ~/ 2, Endian.big);

  final Uint8List hmtx = Uint8List(8);
  final ByteData hv = ByteData.sublistView(hmtx);
  hv.setUint16(0, 500, Endian.big);
  hv.setUint16(4, 1024, Endian.big); // glyph 1 advance

  final Uint8List head = Uint8List(54);
  ByteData.sublistView(head)
    ..setUint32(0, 0x00010000, Endian.big)
    ..setUint32(12, 0x5F0F3CF5, Endian.big)
    ..setUint16(18, unitsPerEm, Endian.big)
    ..setInt16(50, 0, Endian.big);

  final Uint8List hhea = Uint8List(36);
  ByteData.sublistView(hhea)
    ..setUint32(0, 0x00010000, Endian.big)
    ..setInt16(4, (unitsPerEm * 78 ~/ 100), Endian.big) // ascender ~78%
    ..setInt16(6, -(unitsPerEm * 20 ~/ 100), Endian.big) // descender ~20%
    ..setUint16(34, 2, Endian.big);

  final Uint8List maxp = Uint8List(6);
  ByteData.sublistView(maxp)
    ..setUint32(0, 0x00005000, Endian.big)
    ..setUint16(4, 2, Endian.big);

  final Uint8List cmap = _buildCmap(<(int, int)>[(0x41, 1)]); // 'A'→1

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
  group('TextPathResult redesign', () {
    late Font font;

    setUp(() {
      font = Font.parse(_buildFont(unitsPerEm: 2048));
    });

    // --- glyphs field ---

    test('glyphs length matches rendered glyph count', () {
      final TextPathResult result = font.generateGlyphPaths(
        'AA',
        fontSize: 24.0,
      );
      expect(result.glyphs.length, equals(2));
    });

    test('glyphs is empty for empty input', () {
      final TextPathResult result = font.generateGlyphPaths('', fontSize: 24.0);
      expect(result.glyphs, isEmpty);
    });

    test('glyphs contours are accessible', () {
      final TextPathResult result = font.generateGlyphPaths(
        'A',
        fontSize: 24.0,
      );
      expect(result.glyphs.first.contours, isNotEmpty);
    });

    // --- commands getter ---

    test('commands is empty when glyphs is empty', () {
      final TextPathResult result = font.generateGlyphPaths('', fontSize: 24.0);
      expect(result.commands, isEmpty);
    });

    test(
      'commands is consistent with manually translating glyph commands by positionX',
      () {
        final TextPathResult result = font.generateGlyphPaths(
          'AA',
          fontSize: 24.0,
        );
        final List<PathCommand> manual = <PathCommand>[];
        for (final GlyphPathResult g in result.glyphs) {
          manual.addAll(g.commands.translate(g.positionX));
        }
        expect(result.commands.length, equals(manual.length));
        for (int i = 0; i < manual.length; i++) {
          expect(result.commands[i].runtimeType, equals(manual[i].runtimeType));
          if (result.commands[i] is MoveTo && manual[i] is MoveTo) {
            expect(
              (result.commands[i] as MoveTo).x,
              closeTo((manual[i] as MoveTo).x, 1e-9),
            );
          }
        }
      },
    );

    // --- font metrics on result ---

    test('unitsPerEm is present on the result', () {
      final TextPathResult result = font.generateGlyphPaths(
        'A',
        fontSize: 24.0,
      );
      expect(result.unitsPerEm, closeTo(font.unitsPerEm, 1e-9));
    });

    test('ascender is pixel-scaled (equals font.ascender * scale)', () {
      final TextPathResult result = font.generateGlyphPaths(
        'A',
        fontSize: 24.0,
      );
      expect(result.ascender, closeTo(font.ascender * result.scale, 1e-9));
    });

    test('descender is pixel-scaled (equals font.descender * scale)', () {
      final TextPathResult result = font.generateGlyphPaths(
        'A',
        fontSize: 24.0,
      );
      expect(result.descender, closeTo(font.descender * result.scale, 1e-9));
    });

    // --- fontSize semantics ---

    test('generateRawGlyphPaths yields design-unit positionX', () {
      final TextPathResult result = font.generateRawGlyphPaths('A');
      expect(result.glyphs.first.positionX, closeTo(0.0, 1e-9));
    });

    test(
      'fontSize: 1.0 on a 2048-unitsPerEm font yields em-normalized coordinates',
      () {
        // scale = 1.0 / 2048 ≈ 0.000488
        // All coordinates should be tiny (within the em square 0..1)
        final TextPathResult result = font.generateGlyphPaths(
          'A',
          fontSize: 1.0,
        );
        for (final PathCommand cmd in result.commands) {
          if (cmd is MoveTo) {
            expect(
              cmd.x.abs(),
              lessThanOrEqualTo(1.5),
              reason: 'x should be within em square for fontSize=1.0',
            );
          }
        }
      },
    );

    // --- return type ---

    test('generateGlyphPaths returns TextPathResult', () {
      final dynamic result = font.generateGlyphPaths('A', fontSize: 24.0);
      expect(result, isA<TextPathResult>());
    });

    // --- commands caching ---

    test('commands returns same list instance on repeated access', () {
      final TextPathResult result = font.generateGlyphPaths(
        'A',
        fontSize: 24.0,
      );
      expect(identical(result.commands, result.commands), isTrue);
    });

    test('commands is empty and cached for empty input', () {
      final TextPathResult result = font.generateGlyphPaths('', fontSize: 24.0);
      expect(result.commands, isEmpty);
      expect(identical(result.commands, result.commands), isTrue);
    });

    // --- scale field ---

    test('scale equals fontSize divided by unitsPerEm', () {
      const double fontSize = 64.0;
      final TextPathResult result = font.generateGlyphPaths(
        'A',
        fontSize: fontSize,
      );
      expect(result.scale, closeTo(fontSize / font.unitsPerEm, 1e-9));
    });

    test('scale is 1.0 in design-unit mode (generateRawGlyphPaths)', () {
      final TextPathResult result = font.generateRawGlyphPaths('A');
      expect(result.scale, closeTo(1.0, 1e-9));
    });

    test(
      'ascender holds pixel-scaled value (ascender / scale == design units)',
      () {
        final TextPathResult result = font.generateGlyphPaths(
          'A',
          fontSize: 64.0,
        );
        expect(result.ascender / result.scale, closeTo(font.ascender, 1e-9));
      },
    );

    test(
      'descender holds pixel-scaled value (descender / scale == design units)',
      () {
        final TextPathResult result = font.generateGlyphPaths(
          'A',
          fontSize: 64.0,
        );
        expect(result.descender / result.scale, closeTo(font.descender, 1e-9));
      },
    );

    test(
      'ascender equals design-unit value when scale is 1.0 (generateRawGlyphPaths)',
      () {
        final TextPathResult result = font.generateRawGlyphPaths('A');
        expect(result.scale, closeTo(1.0, 1e-9));
        expect(result.ascender, closeTo(font.ascender, 1e-9));
      },
    );
  });
}
