import 'dart:io';
import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/glyph_path.dart';

// --- Font assembly helpers ---

Uint8List _assembleFontForTest({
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

// Builds a cmap format 4 table mapping [charCode] → [glyphId].
Uint8List _buildCmapForTest(int charCode, int glyphId) {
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
  pos += 4; // subtableOffset
  // subtable header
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

Uint8List _buildHeadTable({int indexToLocFormat = 0}) {
  final Uint8List head = Uint8List(54);
  ByteData.sublistView(head)
    ..setUint32(0, 0x00010000, Endian.big)
    ..setUint32(12, 0x5F0F3CF5, Endian.big)
    ..setUint16(18, 1000, Endian.big) // unitsPerEm
    ..setInt16(50, indexToLocFormat, Endian.big);
  return head;
}

Uint8List _buildHheaTable({required int numberOfHMetrics}) {
  final Uint8List hhea = Uint8List(36);
  ByteData.sublistView(hhea)
    ..setUint32(0, 0x00010000, Endian.big)
    ..setInt16(4, 800, Endian.big)
    ..setInt16(6, -200, Endian.big)
    ..setUint16(34, numberOfHMetrics, Endian.big);
  return hhea;
}

Uint8List _buildMaxpTable({required int numGlyphs}) {
  final Uint8List maxp = Uint8List(6);
  ByteData.sublistView(maxp)
    ..setUint32(0, 0x00005000, Endian.big)
    ..setUint16(4, numGlyphs, Endian.big);
  return maxp;
}

Uint8List _buildHmtxTable({required int numGlyphs, int advance = 600}) {
  final Uint8List hmtx = Uint8List(numGlyphs * 4);
  final ByteData v = ByteData.sublistView(hmtx);
  for (int i = 0; i < numGlyphs; i++) {
    v.setUint16(i * 4, advance, Endian.big);
  }
  return hmtx;
}

// --- Font factories ---

// Builds a minimal font where the cmap encoding record's subtableOffset
// points far beyond the buffer, causing an out-of-bounds derived offset.
Uint8List _buildBadCmapFont() {
  final Uint8List cmap = Uint8List(12);
  final ByteData cv = ByteData.sublistView(cmap);
  cv.setUint16(0, 0, Endian.big); // version
  cv.setUint16(2, 1, Endian.big); // numSubtables
  cv.setUint16(4, 3, Endian.big); // platformId
  cv.setUint16(6, 1, Endian.big); // encodingId
  cv.setUint32(8, 0xFFFF0000, Endian.big); // subtableOffset = huge!

  return _assembleFontForTest(
    tables: <String, Uint8List>{
      'cmap': cmap,
      'head': _buildHeadTable(),
      'hhea': _buildHheaTable(numberOfHMetrics: 1),
      'hmtx': _buildHmtxTable(numGlyphs: 1),
      'maxp': _buildMaxpTable(numGlyphs: 1),
    },
  );
}

// Simple on-curve triangle glyph (26 bytes).
Uint8List _simpleGlyphData() => Uint8List.fromList(<int>[
  0x00, 0x01, // numberOfContours = 1
  0x00, 0x00, 0x00, 0x00, 0x00, 0x64, 0x00, 0x64, // bounds
  0x00, 0x02, // endPts[0] = 2
  0x00, 0x00, // instructionLength = 0
  0x37, 0x37, 0x37, // flags: on-curve + x-short-pos + y-short-pos
  0x00, 0x64, 0x64, // x deltas
  0x00, 0x64, 0x00, // y deltas
  0x00, // padding to even length
]);

// Builds a TrueType font where the glyf table entry's declared length would
// extend past fontBytes.length (detected at table entry validation).
Uint8List _buildFontWithOversizedGlyfLength() {
  final Uint8List glyf = _simpleGlyphData(); // 26 bytes

  // Short loca: 2 glyphs → 3 entries
  final Uint8List loca = Uint8List(4);
  ByteData.sublistView(loca)
    ..setUint16(0, 0, Endian.big) // glyph 0 start = 0
    ..setUint16(2, 13, Endian.big); // glyph 0 end = 26 bytes

  final Uint8List font = _assembleFontForTest(
    tables: <String, Uint8List>{
      'cmap': _buildCmapForTest(0x41, 0),
      'glyf': glyf,
      'head': _buildHeadTable(),
      'hhea': _buildHheaTable(numberOfHMetrics: 1),
      'hmtx': _buildHmtxTable(numGlyphs: 1),
      'loca': loca,
      'maxp': _buildMaxpTable(numGlyphs: 1),
    },
  );

  // Patch the glyf entry's length field to a value that exceeds font buffer.
  // Tables sorted: cmap(0), glyf(1), head(2), hhea(3), hmtx(4), loca(5), maxp(6)
  // Entry 1 at directory offset 12 + 1*16 = 28; length field at +12 → byte 40.
  ByteData.sublistView(font).setUint32(40, 0xFFFF0000, Endian.big);
  return font;
}

// Builds a TrueType font where loca reports glyph 1 as starting beyond glyfData.
// 'A' (0x41) maps to glyph 1.
Uint8List _buildFontWithBadLocaOffset() {
  final Uint8List glyf = _simpleGlyphData(); // 26 bytes

  // Short loca for 2 glyphs (3 uint16 entries):
  // glyph 0: 0..26 (occupies all of glyfData)
  // glyph 1: 26..36 → end(36) > glyfData.length(26)
  final Uint8List loca = Uint8List(6);
  ByteData.sublistView(loca)
    ..setUint16(0, 0, Endian.big) // glyph 0 start = 0
    ..setUint16(2, 13, Endian.big) // glyph 0 end = 26; glyph 1 start = 26
    ..setUint16(4, 18, Endian.big); // glyph 1 end = 36 (beyond glyfData)

  return _assembleFontForTest(
    tables: <String, Uint8List>{
      'cmap': _buildCmapForTest(0x41, 1), // 'A' → glyph 1
      'glyf': glyf,
      'head': _buildHeadTable(),
      'hhea': _buildHheaTable(numberOfHMetrics: 2),
      'hmtx': _buildHmtxTable(numGlyphs: 2),
      'loca': loca,
      'maxp': _buildMaxpTable(numGlyphs: 2),
    },
  );
}

// --- Tests ---

void main() {
  group('cmap subtable offset sanitization', () {
    test(
      'oversized subtableOffset in cmap encoding record throws FontParseException',
      () {
        // The cmap table entry itself is within bounds, but the internal
        // subtableOffset field points far beyond the font buffer.
        // Before fix: reader.seek() throws RangeError.
        // After fix: FontParseException is thrown.
        expect(
          () => FontParser.parse(_buildBadCmapFont()),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test('valid cmap subtable offset does not throw', () {
      final Uint8List bytes = File(
        'test/fixtures/NotoSans-Regular.ttf',
      ).readAsBytesSync();
      expect(() => FontParser.parse(bytes), returnsNormally);
    });
  });

  group('glyf table sublist bounds sanitization', () {
    test(
      'glyfEntry.offset + length exceeding buffer throws FontParseException',
      () {
        expect(
          () => FontParser.parse(_buildFontWithOversizedGlyfLength()),
          throwsA(isA<FontParseException>()),
        );
      },
    );
  });

  group('loca glyph offset sanitization', () {
    test(
      'loca end offset beyond glyfData throws FontParseException on render',
      () {
        // Parse succeeds (all table entries are within buffer bounds).
        // The bad loca range is caught lazily when the glyph is rendered.
        // Before fix: reader.seek() throws RangeError.
        // After fix: FontParseException is thrown.
        final FontParser parser = FontParser.parse(
          _buildFontWithBadLocaOffset(),
        );
        expect(
          () => parser.generateGlyphPaths('A', fontSize: 24),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test('valid loca offsets do not throw on render', () {
      final Uint8List bytes = File(
        'test/fixtures/NotoSans-Regular.ttf',
      ).readAsBytesSync();
      final FontParser parser = FontParser.parse(bytes);
      expect(
        () => parser.generateGlyphPaths('A', fontSize: 24),
        returnsNormally,
      );
    });
  });
}
