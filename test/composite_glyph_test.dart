import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/glyph_path.dart';

// Builds a simple on-curve triangle glyph (24 bytes, padded).
Uint8List _simpleGlyph() => Uint8List.fromList(<int>[
  0x00, 0x01, // numberOfContours = 1
  0x00, 0x00, 0x00, 0x00, 0x00, 0x64, 0x00, 0x64, // bounds
  0x00, 0x02, // endPts[0] = 2
  0x00, 0x00, // instructionLength = 0
  0x37, 0x37, 0x37, // flags: on+x-short-pos+y-short-pos
  0x00, 0x64, 0x64, // x deltas: 0, 100, 100
  0x00, 0x64, 0x00, // y deltas: 0, 100, 0
  0x00, // padding
]);

// Builds a composite glyph that references [targetGlyphIndex] with no transform.
Uint8List _compositeGlyph(int targetGlyphIndex) {
  final Uint8List bytes = Uint8List(16);
  final ByteData v = ByteData.sublistView(bytes);
  v.setInt16(0, -1, Endian.big); // numberOfContours = -1
  v.setInt16(2, 0, Endian.big);
  v.setInt16(4, 0, Endian.big);
  v.setInt16(6, 100, Endian.big);
  v.setInt16(8, 100, Endian.big);
  v.setUint16(10, 0x0002, Endian.big); // ARGS_ARE_XY_VALUES
  v.setUint16(12, targetGlyphIndex, Endian.big);
  v.setInt8(14, 0); // dx
  v.setInt8(15, 0); // dy
  return bytes;
}

Uint8List _buildCmap(int charCode, int glyphId) {
  const int segCount = 2;
  const int headerSize = 14;
  const int subtableLength = headerSize + (segCount * 4 + 1) * 2;
  const int cmapHeaderSize = 12;
  final Uint8List b = Uint8List(cmapHeaderSize + subtableLength);
  final ByteData v = ByteData.sublistView(b);
  int pos = 0;
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // version
  v.setUint16(pos, 1, Endian.big);
  pos += 2; // numTables
  v.setUint16(pos, 3, Endian.big);
  pos += 2; // platformId
  v.setUint16(pos, 1, Endian.big);
  pos += 2; // encodingId
  v.setUint32(pos, cmapHeaderSize, Endian.big);
  pos += 4; // offset
  // subtable
  v.setUint16(pos, 4, Endian.big);
  pos += 2; // format
  v.setUint16(pos, subtableLength, Endian.big);
  pos += 2; // length
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // language
  v.setUint16(pos, segCount * 2, Endian.big);
  pos += 2; // segCountX2
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  // endCodes
  v.setUint16(pos, charCode, Endian.big);
  pos += 2;
  v.setUint16(pos, 0xFFFF, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // pad
  // startCodes
  v.setUint16(pos, charCode, Endian.big);
  pos += 2;
  v.setUint16(pos, 0xFFFF, Endian.big);
  pos += 2;
  // idDeltas
  v.setInt16(pos, glyphId - charCode, Endian.big);
  pos += 2;
  v.setInt16(pos, 1, Endian.big);
  pos += 2;
  // idRangeOffsets
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  return b;
}

Uint8List _assembleFont({
  required Map<String, Uint8List> tables,
  int sfVersion = 0x00010000,
}) {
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
  fv.setUint32(0, sfVersion, Endian.big);
  fv.setUint16(4, numTables, Endian.big);
  int dp = 12;
  for (final String n in names) {
    font[dp] = n.codeUnitAt(0);
    font[dp + 1] = n.codeUnitAt(1);
    font[dp + 2] = n.codeUnitAt(2);
    font[dp + 3] = n.codeUnitAt(3);
    fv.setUint32(dp + 4, 0, Endian.big);
    fv.setUint32(dp + 8, offsets[n]!, Endian.big);
    fv.setUint32(dp + 12, tables[n]!.length, Endian.big);
    dp += 16;
  }
  for (final String n in names) {
    font.setRange(offsets[n]!, offsets[n]! + tables[n]!.length, tables[n]!);
  }
  return font;
}

// Builds a font with [numGlyphs] glyphs where:
//   glyph 0 = simple triangle
//   glyph k = composite of glyph k-1  (for k = 1..numGlyphs-1)
// Maps charCode 'A' (0x41) to the deepest glyph (numGlyphs - 1).
Uint8List _buildDeepCompositeFont(int numGlyphs) {
  final Uint8List simple = _simpleGlyph();
  final int simpleLen = simple.length; // 24 bytes (already padded to even)

  // Each composite glyph is 16 bytes (already even)
  const int compositeLen = 16;

  // Build glyf data: glyph 0 = simple, glyphs 1..n-1 = composite
  final int totalGlyfLen = simpleLen + (numGlyphs - 1) * compositeLen;
  final Uint8List glyfData = Uint8List(totalGlyfLen);
  glyfData.setRange(0, simpleLen, simple);
  for (int i = 1; i < numGlyphs; i++) {
    final int off = simpleLen + (i - 1) * compositeLen;
    glyfData.setRange(off, off + compositeLen, _compositeGlyph(i - 1));
  }

  // loca (short format): numGlyphs+1 entries, each is byte_offset/2
  final Uint8List loca = Uint8List((numGlyphs + 1) * 2);
  final ByteData lv = ByteData.sublistView(loca);
  lv.setUint16(0, 0, Endian.big); // glyph 0 starts at byte 0
  lv.setUint16(2, simpleLen ~/ 2, Endian.big); // glyph 0 ends / glyph 1 starts
  for (int i = 1; i < numGlyphs; i++) {
    final int byteEnd = simpleLen + i * compositeLen;
    lv.setUint16((i + 1) * 2, byteEnd ~/ 2, Endian.big);
  }

  // head (54 bytes)
  final Uint8List head = Uint8List(54);
  ByteData.sublistView(head)
    ..setUint32(0, 0x00010000, Endian.big)
    ..setUint32(12, 0x5F0F3CF5, Endian.big)
    ..setUint16(18, 1000, Endian.big) // unitsPerEm
    ..setInt16(50, 0, Endian.big); // indexToLocFormat = 0 (short)

  // hhea (36 bytes)
  final Uint8List hhea = Uint8List(36);
  ByteData.sublistView(hhea)
    ..setUint32(0, 0x00010000, Endian.big)
    ..setInt16(4, 800, Endian.big) // ascender
    ..setInt16(6, -200, Endian.big) // descender
    ..setUint16(34, numGlyphs, Endian.big); // numberOfHMetrics

  // maxp (6 bytes, version 0.5)
  final Uint8List maxp = Uint8List(6);
  ByteData.sublistView(maxp)
    ..setUint32(0, 0x00005000, Endian.big)
    ..setUint16(4, numGlyphs, Endian.big);

  // hmtx: advance=600 for each glyph
  final Uint8List hmtx = Uint8List(numGlyphs * 4);
  final ByteData hv = ByteData.sublistView(hmtx);
  for (int i = 0; i < numGlyphs; i++) {
    hv.setUint16(i * 4, 600, Endian.big);
    hv.setInt16(i * 4 + 2, 0, Endian.big);
  }

  return _assembleFont(
    tables: <String, Uint8List>{
      'head': head,
      'hhea': hhea,
      'maxp': maxp,
      'cmap': _buildCmap(0x41, numGlyphs - 1),
      'glyf': glyfData,
      'hmtx': hmtx,
      'loca': loca,
    },
  );
}

void main() {
  group('Composite glyph nesting depth', () {
    test(
      'depth exceeding ResourceLimits.maxCompositeDepth throws FontParseException',
      () {
        // Need maxCompositeDepth + 2 glyphs:
        // glyph 0=simple, glyph 1..N=composite of previous
        // Rendering glyph N descends depth 0..N. At depth maxCompositeDepth+1 it should throw.
        const int numGlyphs = ResourceLimits.maxCompositeDepth + 2;
        final Uint8List fontBytes = _buildDeepCompositeFont(numGlyphs);
        final Font parser = Font.parse(fontBytes);
        expect(
          () => parser.generateGlyphPaths('A', fontSize: 24.0),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test(
      'depth within ResourceLimits.maxCompositeDepth renders without throwing',
      () {
        // maxCompositeDepth + 1 glyphs: deepest glyph hits depth maxCompositeDepth (allowed).
        const int numGlyphs = ResourceLimits.maxCompositeDepth + 1;
        final Uint8List fontBytes = _buildDeepCompositeFont(numGlyphs);
        final Font parser = Font.parse(fontBytes);
        expect(
          () => parser.generateGlyphPaths('A', fontSize: 24.0),
          returnsNormally,
        );
      },
    );
  });
}
