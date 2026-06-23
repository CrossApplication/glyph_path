// Tests for the cumulative PathCommand budget enforced during composite-glyph
// expansion.  The budget is tracked via TrueTypeFontParser._expandedCmdCount:
// it resets when a new root glyph fetch begins (_fetchDepth == 0) and
// increments by compCmds.length after every composite cmds.addAll().  Once the
// cumulative total exceeds ResourceLimits.maxPathCommandsPerGlyph, a
// FontParseException is thrown.
import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/glyph_path.dart';

// ---------------------------------------------------------------------------
// Glyph binary builders
// ---------------------------------------------------------------------------

// Dense simple glyph with 32 768 on-curve points at (0,0).
// Generates 32 769 PathCommands (MoveTo + 32 767 LineTo + ClosePath).
// Uses the TrueType repeat-flag encoding: 128 pairs of (0x39, 0xFF) give
// 128 x 256 = 32 768 identical flags in 256 bytes.
// Total binary size: 270 bytes (no x/y coordinate data - all are "same").
Uint8List _denseSimpleGlyph() {
  final List<int> bytes = <int>[
    0x00, 0x01, // numberOfContours = 1
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, // bounds (0,0,0,0)
    0x7F, 0xFF, // endPtsOfContours[0] = 32767
    0x00, 0x00, // instructionLength = 0
    // 128 x (flag=0x39, count=0xFF) = 32 768 on-curve, x-same, y-same points
  ];
  for (int i = 0; i < 128; i++) {
    bytes
      ..add(0x39) // on-curve(0x01)|repeat(0x08)|x-same(0x10)|y-same(0x20)
      ..add(0xFF); // 255 additional repeats = 256 total per pair
  }
  return Uint8List.fromList(bytes);
}

// Minimal single-component composite glyph pointing to [targetGlyphIndex].
// No affine transform (identity).  16 bytes.
Uint8List _compositeRef(int targetGlyphIndex) {
  final Uint8List b = Uint8List(16);
  final ByteData v = ByteData.sublistView(b);
  v.setInt16(0, -1, Endian.big); // numberOfContours = -1
  // bounds 0
  v.setUint16(10, 0x0002, Endian.big); // ARGS_ARE_XY_VALUES
  v.setUint16(12, targetGlyphIndex, Endian.big);
  v.setInt8(14, 0); // dx
  v.setInt8(15, 0); // dy
  return b;
}

// ---------------------------------------------------------------------------
// Font-level helpers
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

Uint8List _hmtxTable(int numGlyphs, int advance) {
  final Uint8List b = Uint8List(numGlyphs * 4);
  final ByteData v = ByteData.sublistView(b);
  for (int i = 0; i < numGlyphs; i++) {
    v.setUint16(i * 4, advance, Endian.big);
    v.setInt16(i * 4 + 2, 0, Endian.big);
  }
  return b;
}

// cmap Format 4 with one mapping: charCode -> glyphIndex.
Uint8List _buildCmapSingle(int charCode, int glyphIndex) {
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
  pos += 2; // segCountX2
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, charCode, Endian.big);
  pos += 2; // endCode[0]
  v.setUint16(pos, 0xFFFF, Endian.big);
  pos += 2; // endCode[1] sentinel
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // pad
  v.setUint16(pos, charCode, Endian.big);
  pos += 2; // startCode[0]
  v.setUint16(pos, 0xFFFF, Endian.big);
  pos += 2; // startCode[1] sentinel
  v.setInt16(pos, glyphIndex - charCode, Endian.big);
  pos += 2;
  v.setInt16(pos, 1, Endian.big);
  pos += 2; // sentinel delta
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // rangeOffset[0]
  v.setUint16(pos, 0, Endian.big); // rangeOffset[1]
  return b;
}

// cmap Format 4 with two mappings.
Uint8List _buildCmapTwo(
  int charCode1,
  int glyphIndex1,
  int charCode2,
  int glyphIndex2,
) {
  const int segCount = 3;
  const int headerSize = 14;
  const int subtableLength = headerSize + (segCount * 4 + 1) * 2;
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
  v.setUint16(pos, charCode1, Endian.big);
  pos += 2;
  v.setUint16(pos, charCode2, Endian.big);
  pos += 2;
  v.setUint16(pos, 0xFFFF, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // pad
  v.setUint16(pos, charCode1, Endian.big);
  pos += 2;
  v.setUint16(pos, charCode2, Endian.big);
  pos += 2;
  v.setUint16(pos, 0xFFFF, Endian.big);
  pos += 2;
  v.setInt16(pos, glyphIndex1 - charCode1, Endian.big);
  pos += 2;
  v.setInt16(pos, glyphIndex2 - charCode2, Endian.big);
  pos += 2;
  v.setInt16(pos, 1, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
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

// Builds a font with a chain of [numLevels] composite glyphs chaining down
// to one dense simple glyph.  'A' (0x41) maps to the root composite.
//
// Glyph layout:
//   0           empty (.notdef)
//   1           dense simple  (32 768 pts -> 32 769 cmds)
//   2           composite -> 1
//   3           composite -> 2
//   ...
//   numLevels+1 composite -> numLevels  (root, mapped to 'A')
//
// _expandedCmdCount accumulation per root call = numLevels x 32 769.
// Threshold: maxPathCommandsPerGlyph = 131 072.
//   numLevels=3 -> 98 307 (safe)
//   numLevels=4 -> 131 076 (throws)
Uint8List _buildChainFont(int numLevels) {
  assert(numLevels >= 1);
  final Uint8List simple = _denseSimpleGlyph(); // 270 bytes, already even
  final int numGlyphs = numLevels + 2; // .notdef + simple + composites

  // glyfData: glyph 0 absent (empty), glyph 1 = simple, glyphs 2..numLevels+1 composites
  final Uint8List glyfData = Uint8List(simple.length + numLevels * 16);
  glyfData.setRange(0, simple.length, simple);
  for (int i = 0; i < numLevels; i++) {
    final int off = simple.length + i * 16;
    glyfData.setRange(off, off + 16, _compositeRef(i + 1)); // glyph i+2 -> i+1
  }

  // loca (short format): numGlyphs+1 entries, 2 bytes each
  final Uint8List loca = Uint8List((numGlyphs + 1) * 2);
  final ByteData lv = ByteData.sublistView(loca);
  lv.setUint16(0 * 2, 0, Endian.big); // glyph 0 start
  lv.setUint16(1 * 2, 0, Endian.big); // glyph 0 end=0 (empty)
  lv.setUint16(2 * 2, simple.length ~/ 2, Endian.big); // glyph 1 end
  for (int i = 0; i < numLevels; i++) {
    lv.setUint16((3 + i) * 2, (simple.length + (i + 1) * 16) ~/ 2, Endian.big);
  }

  return _assembleFont(<String, Uint8List>{
    'head': _headTable(1000),
    'hhea': _hheaTable(800, -200, numGlyphs),
    'maxp': _maxpTable(numGlyphs),
    'cmap': _buildCmapSingle(0x41, numGlyphs - 1), // 'A' -> root composite
    'hmtx': _hmtxTable(numGlyphs, 500),
    'glyf': glyfData,
    'loca': loca,
  });
}

// Builds a font with two independent 3-level chains:
//   'A' (0x41) -> chain A root (glyph 4)
//   'B' (0x42) -> chain B root (glyph 8)
//
// Each chain alone: _expandedCmdCount = 3 x 32 769 = 98 307 <= 131 072 (safe).
// If _expandedCmdCount is NOT reset between root calls, chain B starts at
// 98 307 and accumulates to 196 614 > 131 072, causing a spurious throw.
//
// glyfData byte layout:
//   0-269     glyph 1: simple A-leaf
//   270-285   glyph 2: composite -> 1
//   286-301   glyph 3: composite -> 2
//   302-317   glyph 4: composite -> 3  ('A' root)
//   318-587   glyph 5: simple B-leaf
//   588-603   glyph 6: composite -> 5
//   604-619   glyph 7: composite -> 6
//   620-635   glyph 8: composite -> 7  ('B' root)
Uint8List _buildDualChainFont() {
  final Uint8List simple = _denseSimpleGlyph(); // 270 bytes
  const int numGlyphs = 9;

  final Uint8List glyfData = Uint8List(2 * simple.length + 6 * 16); // 636 bytes
  // Chain A
  glyfData.setRange(0, simple.length, simple); // glyph 1
  for (int i = 0; i < 3; i++) {
    final int off = simple.length + i * 16;
    glyfData.setRange(off, off + 16, _compositeRef(i + 1)); // 2->1, 3->2, 4->3
  }
  // Chain B
  final int bStart = simple.length + 3 * 16; // byte 318
  glyfData.setRange(bStart, bStart + simple.length, simple); // glyph 5
  for (int i = 0; i < 3; i++) {
    final int off = simple.length * 2 + (3 + i) * 16;
    glyfData.setRange(off, off + 16, _compositeRef(i + 5)); // 6->5, 7->6, 8->7
  }

  // loca (short format): 10 entries
  final Uint8List loca = Uint8List((numGlyphs + 1) * 2);
  final ByteData lv = ByteData.sublistView(loca);
  lv.setUint16(0 * 2, 0, Endian.big); // glyph 0 start
  lv.setUint16(1 * 2, 0, Endian.big); // glyph 0 end=0 (empty)
  lv.setUint16(2 * 2, simple.length ~/ 2, Endian.big); // glyph 1 end = 135
  for (int i = 0; i < 3; i++) {
    // glyphs 2-4 end offsets: loca[3+i]
    lv.setUint16((3 + i) * 2, (simple.length + (i + 1) * 16) ~/ 2, Endian.big);
  }
  // glyph 5 end = (2*270 + 3*16) / 2 = 294 => loca[6]
  lv.setUint16(6 * 2, (2 * simple.length + 3 * 16) ~/ 2, Endian.big);
  for (int i = 0; i < 3; i++) {
    // glyphs 6-8 end offsets: loca[7+i] = (2*270 + (4+i)*16) / 2
    lv.setUint16(
      (7 + i) * 2,
      (2 * simple.length + (4 + i) * 16) ~/ 2,
      Endian.big,
    );
  }

  return _assembleFont(<String, Uint8List>{
    'head': _headTable(1000),
    'hhea': _hheaTable(800, -200, numGlyphs),
    'maxp': _maxpTable(numGlyphs),
    'cmap': _buildCmapTwo(0x41, 4, 0x42, 8),
    'hmtx': _hmtxTable(numGlyphs, 500),
    'glyf': glyfData,
    'loca': loca,
  });
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  group('composite expansion budget (maxPathCommandsPerGlyph)', () {
    // 3-level chain: _expandedCmdCount = 3 x 32 769 = 98 307 <= 131 072
    test('within limit: 3-level chain succeeds', () {
      final Font font = Font.parse(_buildChainFont(3));
      expect(
        () => font.generateGlyphPaths('A', fontSize: 10, ligatures: false),
        returnsNormally,
      );
    });

    // 4-level chain: _expandedCmdCount = 4 x 32 769 = 131 076 > 131 072
    test('exceeds limit: 4-level chain throws FontParseException', () {
      final Font font = Font.parse(_buildChainFont(4));
      expect(
        () => font.generateGlyphPaths('A', fontSize: 10, ligatures: false),
        throwsA(isA<FontParseException>()),
      );
    });

    // Processing chain A ('A') then chain B ('B') independently.
    // Each chain alone: 98 307 < limit.
    // Without _expandedCmdCount reset, chain B starts at 98 307 and
    // reaches 196 614 > 131 072, which would throw spuriously.
    test('counter resets per root glyph: two 3-level chains both succeed', () {
      final Font font = Font.parse(_buildDualChainFont());
      expect(
        () => font.generateGlyphPaths('A', fontSize: 10, ligatures: false),
        returnsNormally,
      );
      expect(
        () => font.generateGlyphPaths('B', fontSize: 10, ligatures: false),
        returnsNormally,
      );
    });

    // Depth (4 levels) and component count (1 per level) each stay within
    // their individual limits (maxCompositeDepth=8, maxCompositeComponents=64),
    // yet the cumulative _expandedCmdCount = 4 x 32 769 = 131 076 exceeds
    // maxPathCommandsPerGlyph = 131 072.
    test(
      'depth and component limits OK but cumulative total exceeds maxPathCommandsPerGlyph',
      () {
        expect(ResourceLimits.maxCompositeDepth, greaterThanOrEqualTo(4));
        expect(ResourceLimits.maxCompositeComponents, greaterThanOrEqualTo(1));
        final Font font = Font.parse(_buildChainFont(4));
        expect(
          () => font.generateGlyphPaths('A', fontSize: 10, ligatures: false),
          throwsA(isA<FontParseException>()),
        );
      },
    );
  });
}
