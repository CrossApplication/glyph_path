import 'dart:io';
import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/glyph_path.dart';

// Builds a minimal TrueType font for layout testing.
// unitsPerEm=1000, ascender=800, descender=-200, lineGap=0.
// Glyphs: 0=notdef(empty, advance=500), 1='A'(triangle, advance=600).
// Space (U+0020) maps to glyph 0 with advance 500.
Uint8List _buildLayoutTestFont() {
  final Map<String, Uint8List> tableData = <String, Uint8List>{};

  // head (54 bytes)
  final Uint8List head = Uint8List(54);
  final ByteData hv = ByteData.sublistView(head);
  hv.setUint32(0, 0x00010000, Endian.big);
  hv.setUint32(12, 0x5F0F3CF5, Endian.big);
  hv.setUint16(18, 1000, Endian.big); // unitsPerEm
  hv.setInt16(50, 0, Endian.big); // indexToLocFormat = 0 (short)
  tableData['head'] = head;

  // hhea (36 bytes)
  final Uint8List hhea = Uint8List(36);
  final ByteData hhv = ByteData.sublistView(hhea);
  hhv.setUint32(0, 0x00010000, Endian.big);
  hhv.setInt16(4, 800, Endian.big); // ascender
  hhv.setInt16(6, -200, Endian.big); // descender
  hhv.setInt16(8, 0, Endian.big); // lineGap
  hhv.setUint16(34, 2, Endian.big); // numberOfHMetrics
  tableData['hhea'] = hhea;

  // maxp (6 bytes, v0.5)
  final Uint8List maxp = Uint8List(6);
  final ByteData mv = ByteData.sublistView(maxp);
  mv.setUint32(0, 0x00005000, Endian.big);
  mv.setUint16(4, 2, Endian.big); // numGlyphs
  tableData['maxp'] = maxp;

  // cmap: format 4, maps U+0041 ('A') → glyph 1
  {
    const int segCount = 2;
    const int headerSize = 14;
    const int arraysSize = (segCount * 4 + 1) * 2;
    const int subtableLength = headerSize + arraysSize;
    const int cmapHeaderSize = 12;
    final Uint8List b = Uint8List(cmapHeaderSize + subtableLength);
    final ByteData v = ByteData.sublistView(b);
    int pos = 0;
    v.setUint16(pos, 0, Endian.big);
    pos += 2; // version
    v.setUint16(pos, 1, Endian.big);
    pos += 2; // numTables
    v.setUint16(pos, 3, Endian.big);
    pos += 2; // platformID=3
    v.setUint16(pos, 1, Endian.big);
    pos += 2; // encodingID=1
    v.setUint32(pos, cmapHeaderSize, Endian.big);
    pos += 4; // offset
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
    // endCode
    v.setUint16(pos, 0x0041, Endian.big);
    pos += 2;
    v.setUint16(pos, 0xFFFF, Endian.big);
    pos += 2;
    v.setUint16(pos, 0, Endian.big);
    pos += 2; // reservedPad
    // startCode
    v.setUint16(pos, 0x0041, Endian.big);
    pos += 2;
    v.setUint16(pos, 0xFFFF, Endian.big);
    pos += 2;
    // idDelta: 'A'=0x41 → glyph 1, delta = 1 - 0x41
    v.setInt16(pos, 1 - 0x41, Endian.big);
    pos += 2;
    v.setInt16(pos, 1, Endian.big);
    pos += 2; // sentinel
    // idRangeOffset
    v.setUint16(pos, 0, Endian.big);
    pos += 2;
    v.setUint16(pos, 0, Endian.big);
    tableData['cmap'] = b;
  }

  // glyf: glyph 0 empty; glyph 1 = simple triangle (3 on-curve points)
  {
    final List<int> g = <int>[];
    g.addAll(<int>[0x00, 0x01]); // numberOfContours=1
    g.addAll(<int>[0x00, 0x00, 0x00, 0x00]); // xMin=0, yMin=0
    g.addAll(<int>[0x03, 0xE8, 0x03, 0xE8]); // xMax=1000, yMax=1000
    g.addAll(<int>[0x00, 0x02]); // endPtsOfContours=[2]
    g.addAll(<int>[0x00, 0x00]); // instructionLength=0
    g.addAll(<int>[0x37, 0x37, 0x37]); // flags: on-curve, short positive
    g.addAll(<int>[0x00, 0x64, 0x64]); // x-deltas: 0,100,100 → abs: 0,100,200
    g.addAll(<int>[0x00, 0x64, 0x00]); // y-deltas: 0,100,0  → abs: 0,100,100
    Uint8List glyfData = Uint8List.fromList(g);
    if (glyfData.length % 2 != 0) {
      glyfData = Uint8List.fromList(<int>[...glyfData, 0]);
    }
    tableData['glyf'] = glyfData;

    // loca (short): [0, 0, glyfLen/2]
    final Uint8List loca = Uint8List(6);
    final ByteData lv = ByteData.sublistView(loca);
    lv.setUint16(0, 0, Endian.big);
    lv.setUint16(2, 0, Endian.big);
    lv.setUint16(4, glyfData.length ~/ 2, Endian.big);
    tableData['loca'] = loca;
  }

  // hmtx: glyph 0 advance=500, glyph 1 advance=600
  final Uint8List hmtx = Uint8List(8);
  final ByteData hmv = ByteData.sublistView(hmtx);
  hmv.setUint16(0, 500, Endian.big);
  hmv.setInt16(2, 0, Endian.big);
  hmv.setUint16(4, 600, Endian.big);
  hmv.setInt16(6, 0, Endian.big);
  tableData['hmtx'] = hmtx;

  // Assemble font
  final List<String> tableNames = tableData.keys.toList()..sort();
  final int numTables = tableNames.length;
  final int dirOffset = 12 + numTables * 16;
  final Map<String, int> offsets = <String, int>{};
  int cur = dirOffset;
  for (final String name in tableNames) {
    offsets[name] = cur;
    cur += tableData[name]!.length;
    if (cur % 4 != 0) cur += 4 - (cur % 4);
  }
  final Uint8List font = Uint8List(cur);
  final ByteData fv = ByteData.sublistView(font);
  fv.setUint32(0, 0x00010000, Endian.big); // sfVersion
  fv.setUint16(4, numTables, Endian.big);
  int dirPos = 12;
  for (final String name in tableNames) {
    final List<int> nb = name.codeUnits;
    font[dirPos] = nb[0];
    font[dirPos + 1] = nb[1];
    font[dirPos + 2] = nb[2];
    font[dirPos + 3] = nb[3];
    fv.setUint32(dirPos + 4, 0, Endian.big);
    fv.setUint32(dirPos + 8, offsets[name]!, Endian.big);
    fv.setUint32(dirPos + 12, tableData[name]!.length, Endian.big);
    dirPos += 16;
  }
  for (final String name in tableNames) {
    final int off = offsets[name]!;
    font.setRange(off, off + tableData[name]!.length, tableData[name]!);
  }
  return font;
}

// Builds a font identical to _buildLayoutTestFont except glyph 1 ('A') uses
// a quadratic arc: on-curve(0,0) → off-curve(50,100) → on-curve(100,0).
// Produces MoveTo, QuadTo, ClosePath at scale=1. advance=600.
Uint8List _buildCurvedLayoutTestFont() {
  final Map<String, Uint8List> tableData = <String, Uint8List>{};

  final Uint8List head = Uint8List(54);
  final ByteData hv = ByteData.sublistView(head);
  hv.setUint32(0, 0x00010000, Endian.big);
  hv.setUint32(12, 0x5F0F3CF5, Endian.big);
  hv.setUint16(18, 1000, Endian.big);
  hv.setInt16(50, 0, Endian.big);
  tableData['head'] = head;

  final Uint8List hhea = Uint8List(36);
  final ByteData hhv = ByteData.sublistView(hhea);
  hhv.setUint32(0, 0x00010000, Endian.big);
  hhv.setInt16(4, 800, Endian.big);
  hhv.setInt16(6, -200, Endian.big);
  hhv.setInt16(8, 0, Endian.big);
  hhv.setUint16(34, 2, Endian.big);
  tableData['hhea'] = hhea;

  final Uint8List maxp = Uint8List(6);
  ByteData.sublistView(maxp)
    ..setUint32(0, 0x00005000, Endian.big)
    ..setUint16(4, 2, Endian.big);
  tableData['maxp'] = maxp;

  // cmap: U+0041 'A' → glyph 1
  {
    const int segCount = 2;
    const int headerSize = 14;
    const int arraysSize = (segCount * 4 + 1) * 2;
    const int subtableLength = headerSize + arraysSize;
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
    v.setUint16(pos, 0x0041, Endian.big);
    pos += 2;
    v.setUint16(pos, 0xFFFF, Endian.big);
    pos += 2;
    v.setUint16(pos, 0, Endian.big);
    pos += 2;
    v.setUint16(pos, 0x0041, Endian.big);
    pos += 2;
    v.setUint16(pos, 0xFFFF, Endian.big);
    pos += 2;
    v.setInt16(pos, 1 - 0x41, Endian.big);
    pos += 2;
    v.setInt16(pos, 1, Endian.big);
    pos += 2;
    v.setUint16(pos, 0, Endian.big);
    pos += 2;
    v.setUint16(pos, 0, Endian.big);
    tableData['cmap'] = b;
  }

  // glyf: glyph 0 empty; glyph 1 = quadratic arc (3 pts: on,off,on)
  {
    final List<int> g = <int>[];
    g.addAll(<int>[0x00, 0x01]); // numberOfContours=1
    g.addAll(<int>[0x00, 0x00, 0x00, 0x00]); // xMin=0, yMin=0
    g.addAll(<int>[0x00, 0x64, 0x00, 0x64]); // xMax=100, yMax=100
    g.addAll(<int>[0x00, 0x02]); // endPtsOfContours=[2]
    g.addAll(<int>[0x00, 0x00]); // instructionLength=0
    // flags: on-curve, off-curve, on-curve
    g.addAll(<int>[0x37, 0x36, 0x17]);
    // x-deltas: 0, +50, +50 → abs: 0, 50, 100
    g.addAll(<int>[0x00, 0x32, 0x32]);
    // y-deltas: 0, +100, -100 → abs: 0, 100, 0
    g.addAll(<int>[0x00, 0x64, 0x64]);
    g.add(0x00); // padding
    Uint8List glyfData = Uint8List.fromList(g);
    if (glyfData.length % 2 != 0) {
      glyfData = Uint8List.fromList(<int>[...glyfData, 0]);
    }
    tableData['glyf'] = glyfData;

    final Uint8List loca = Uint8List(6);
    final ByteData lv = ByteData.sublistView(loca);
    lv.setUint16(0, 0, Endian.big);
    lv.setUint16(2, 0, Endian.big);
    lv.setUint16(4, glyfData.length ~/ 2, Endian.big);
    tableData['loca'] = loca;
  }

  final Uint8List hmtx = Uint8List(8);
  final ByteData hmv = ByteData.sublistView(hmtx);
  hmv.setUint16(0, 500, Endian.big);
  hmv.setInt16(2, 0, Endian.big);
  hmv.setUint16(4, 600, Endian.big);
  hmv.setInt16(6, 0, Endian.big);
  tableData['hmtx'] = hmtx;

  final List<String> tableNames = tableData.keys.toList()..sort();
  final int numTables = tableNames.length;
  final int dirOffset = 12 + numTables * 16;
  final Map<String, int> offsets = <String, int>{};
  int cur = dirOffset;
  for (final String name in tableNames) {
    offsets[name] = cur;
    cur += tableData[name]!.length;
    if (cur % 4 != 0) cur += 4 - (cur % 4);
  }
  final Uint8List font = Uint8List(cur);
  final ByteData fv = ByteData.sublistView(font);
  fv.setUint32(0, 0x00010000, Endian.big);
  fv.setUint16(4, numTables, Endian.big);
  int dirPos = 12;
  for (final String name in tableNames) {
    final List<int> nb = name.codeUnits;
    font[dirPos] = nb[0];
    font[dirPos + 1] = nb[1];
    font[dirPos + 2] = nb[2];
    font[dirPos + 3] = nb[3];
    fv.setUint32(dirPos + 4, 0, Endian.big);
    fv.setUint32(dirPos + 8, offsets[name]!, Endian.big);
    fv.setUint32(dirPos + 12, tableData[name]!.length, Endian.big);
    dirPos += 16;
  }
  for (final String name in tableNames) {
    final int off = offsets[name]!;
    font.setRange(off, off + tableData[name]!.length, tableData[name]!);
  }
  return font;
}

// Builds a minimal TrueType font identical to _buildLayoutTestFont but with a
// kern table containing one horizontal pair: (glyph 1 'A', glyph 0 space/notdef)
// with the given kern value in design units.
//
// At fontSize=1000 (scale=1.0):
//   measureText("A A") = 600 + kernAToSpace + 500 + 600 = 1700 + kernAToSpace
Uint8List _buildKernTestFont(int kernAToSpace) {
  final Map<String, Uint8List> tableData = <String, Uint8List>{};

  final Uint8List head = Uint8List(54);
  final ByteData hv = ByteData.sublistView(head);
  hv.setUint32(0, 0x00010000, Endian.big);
  hv.setUint32(12, 0x5F0F3CF5, Endian.big);
  hv.setUint16(18, 1000, Endian.big);
  hv.setInt16(50, 0, Endian.big);
  tableData['head'] = head;

  final Uint8List hhea = Uint8List(36);
  final ByteData hhv = ByteData.sublistView(hhea);
  hhv.setUint32(0, 0x00010000, Endian.big);
  hhv.setInt16(4, 800, Endian.big);
  hhv.setInt16(6, -200, Endian.big);
  hhv.setInt16(8, 0, Endian.big);
  hhv.setUint16(34, 2, Endian.big);
  tableData['hhea'] = hhea;

  final Uint8List maxp = Uint8List(6);
  final ByteData mv = ByteData.sublistView(maxp);
  mv.setUint32(0, 0x00005000, Endian.big);
  mv.setUint16(4, 2, Endian.big);
  tableData['maxp'] = maxp;

  // cmap: U+0041 'A' → glyph 1; U+0020 space unmapped → glyph 0 (notdef)
  {
    const int segCount = 2;
    const int headerSize = 14;
    const int arraysSize = (segCount * 4 + 1) * 2;
    const int subtableLength = headerSize + arraysSize;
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
    v.setUint16(pos, 0x0041, Endian.big);
    pos += 2;
    v.setUint16(pos, 0xFFFF, Endian.big);
    pos += 2;
    v.setUint16(pos, 0, Endian.big);
    pos += 2;
    v.setUint16(pos, 0x0041, Endian.big);
    pos += 2;
    v.setUint16(pos, 0xFFFF, Endian.big);
    pos += 2;
    v.setInt16(pos, 1 - 0x41, Endian.big);
    pos += 2;
    v.setInt16(pos, 1, Endian.big);
    pos += 2;
    v.setUint16(pos, 0, Endian.big);
    pos += 2;
    v.setUint16(pos, 0, Endian.big);
    tableData['cmap'] = b;
  }

  // glyf: glyph 0 empty; glyph 1 = triangle (same as _buildLayoutTestFont)
  {
    final List<int> g = <int>[];
    g.addAll(<int>[0x00, 0x01]);
    g.addAll(<int>[0x00, 0x00, 0x00, 0x00]);
    g.addAll(<int>[0x03, 0xE8, 0x03, 0xE8]);
    g.addAll(<int>[0x00, 0x02]);
    g.addAll(<int>[0x00, 0x00]);
    g.addAll(<int>[0x37, 0x37, 0x37]);
    g.addAll(<int>[0x00, 0x64, 0x64]);
    g.addAll(<int>[0x00, 0x64, 0x00]);
    Uint8List glyfData = Uint8List.fromList(g);
    if (glyfData.length % 2 != 0) {
      glyfData = Uint8List.fromList(<int>[...glyfData, 0]);
    }
    tableData['glyf'] = glyfData;

    final Uint8List loca = Uint8List(6);
    final ByteData lv = ByteData.sublistView(loca);
    lv.setUint16(0, 0, Endian.big);
    lv.setUint16(2, 0, Endian.big);
    lv.setUint16(4, glyfData.length ~/ 2, Endian.big);
    tableData['loca'] = loca;
  }

  final Uint8List hmtx = Uint8List(8);
  final ByteData hmv = ByteData.sublistView(hmtx);
  hmv.setUint16(0, 500, Endian.big);
  hmv.setInt16(2, 0, Endian.big);
  hmv.setUint16(4, 600, Endian.big);
  hmv.setInt16(6, 0, Endian.big);
  tableData['hmtx'] = hmtx;

  // kern: one format-0 subtable with pair (glyph 1='A', glyph 0=space) = kernAToSpace
  // Table header: 4 bytes; subtable: 20 bytes (6 header + 8 format0 header + 1*6 pair).
  {
    final Uint8List kern = Uint8List(24);
    final ByteData kv = ByteData.sublistView(kern);
    kv.setUint16(0, 0, Endian.big); // version
    kv.setUint16(2, 1, Endian.big); // nTables
    kv.setUint16(4, 0, Endian.big); // subtable version
    kv.setUint16(6, 20, Endian.big); // subtable length
    kv.setUint16(8, 0x0001, Endian.big); // coverage: format=0, horizontal
    kv.setUint16(10, 1, Endian.big); // nPairs
    kv.setUint16(12, 6, Endian.big); // searchRange
    kv.setUint16(14, 0, Endian.big); // entrySelector
    kv.setUint16(16, 0, Endian.big); // rangeShift
    kv.setUint16(18, 1, Endian.big); // left glyph = 1 ('A')
    kv.setUint16(20, 0, Endian.big); // right glyph = 0 (space/notdef)
    kv.setInt16(22, kernAToSpace, Endian.big);
    tableData['kern'] = kern;
  }

  final List<String> tableNames = tableData.keys.toList()..sort();
  final int numTables = tableNames.length;
  final int dirOffset = 12 + numTables * 16;
  final Map<String, int> offsets = <String, int>{};
  int cur = dirOffset;
  for (final String name in tableNames) {
    offsets[name] = cur;
    cur += tableData[name]!.length;
    if (cur % 4 != 0) cur += 4 - (cur % 4);
  }
  final Uint8List font = Uint8List(cur);
  final ByteData fv = ByteData.sublistView(font);
  fv.setUint32(0, 0x00010000, Endian.big);
  fv.setUint16(4, numTables, Endian.big);
  int dirPos = 12;
  for (final String name in tableNames) {
    final List<int> nb = name.codeUnits;
    font[dirPos] = nb[0];
    font[dirPos + 1] = nb[1];
    font[dirPos + 2] = nb[2];
    font[dirPos + 3] = nb[3];
    fv.setUint32(dirPos + 4, 0, Endian.big);
    fv.setUint32(dirPos + 8, offsets[name]!, Endian.big);
    fv.setUint32(dirPos + 12, tableData[name]!.length, Endian.big);
    dirPos += 16;
  }
  for (final String name in tableNames) {
    final int off = offsets[name]!;
    font.setRange(off, off + tableData[name]!.length, tableData[name]!);
  }
  return font;
}

List<double> _getYValues(List<PathCommand> commands) {
  final List<double> ys = <double>[];
  for (final PathCommand cmd in commands) {
    switch (cmd) {
      case MoveTo(:final double y):
        ys.add(y);
      case LineTo(:final double y):
        ys.add(y);
      case QuadTo(:final double controlY, :final double y):
        ys.addAll(<double>[controlY, y]);
      case CubicTo(
        :final double control1Y,
        :final double control2Y,
        :final double y,
      ):
        ys.addAll(<double>[control1Y, control2Y, y]);
      case ClosePath():
        break;
    }
  }
  return ys;
}

void main() {
  late Font font;
  late TextLayout layout;

  setUp(() {
    font = Font.parse(_buildLayoutTestFont());
    layout = TextLayout(font);
  });

  group('TextLineResult construction', () {
    test('commands getter returns empty when glyphs is empty', () {
      final TextLineResult line = TextLineResult(
        baselineY: 0.0,
        lineWidth: 0.0,
      );
      expect(line.commands, isEmpty);
      expect(line.baselineY, equals(0.0));
      expect(line.lineWidth, equals(0.0));
    });

    test('can be constructed with non-zero baselineY and lineWidth', () {
      final TextLineResult line = TextLineResult(
        baselineY: 10.0,
        lineWidth: 5.0,
      );
      expect(line.commands, isEmpty);
      expect(line.baselineY, equals(10.0));
      expect(line.lineWidth, equals(5.0));
    });
  });

  group('TextLayoutResult construction', () {
    test('can be constructed with all required fields', () {
      final TextLayoutResult result = TextLayoutResult(
        lines: <TextLineResult>[],
        totalHeight: 0.0,
        unitsPerEm: 1000.0,
        ascender: 800.0,
        descender: -200.0,
        alignment: TextAlign.left,
      );
      expect(result.lines, isEmpty);
      expect(result.totalHeight, equals(0.0));
      expect(result.unitsPerEm, equals(1000.0));
    });
  });

  group('TextLayoutResult ascender/descender units', () {
    // font: unitsPerEm=1000, ascender=800, descender=-200
    // fontSize=500 → scale=0.5 → ascender=400px, descender=-100px
    test('ascender is in scaled pixel units matching baselineY', () {
      final TextLayoutResult result = layout.layout('A', fontSize: 500.0);
      expect(result.ascender, closeTo(400.0, 1e-9));
    });

    test('descender is in scaled pixel units matching baselineY', () {
      final TextLayoutResult result = layout.layout('A', fontSize: 500.0);
      expect(result.descender, closeTo(-100.0, 1e-9));
    });

    test('ascender/descender scale proportionally with fontSize', () {
      final TextLayoutResult r1 = layout.layout('A', fontSize: 1000.0);
      final TextLayoutResult r2 = layout.layout('A', fontSize: 500.0);
      expect(r1.ascender / r2.ascender, closeTo(2.0, 1e-9));
      expect(r1.descender / r2.descender, closeTo(2.0, 1e-9));
    });
  });

  group('TextLayout explicit newline splitting', () {
    test('"A\\nA" produces 2 lines', () {
      final TextLayoutResult result = layout.layout('A\nA', fontSize: 1000.0);
      expect(result.lines, hasLength(2));
    });

    test('"A\\n\\nA" produces 3 lines, middle is empty', () {
      final TextLayoutResult result = layout.layout('A\n\nA', fontSize: 1000.0);
      expect(result.lines, hasLength(3));
      expect(result.lines[1].commands, isEmpty);
      expect(result.lines[1].lineWidth, equals(0.0));
    });

    test('"A\\n" produces 2 lines, second is empty', () {
      final TextLayoutResult result = layout.layout('A\n', fontSize: 1000.0);
      expect(result.lines, hasLength(2));
      expect(result.lines[1].lineWidth, equals(0.0));
    });
  });

  // lineHeight = (800 - (-200) + 0) × (1000/1000) = 1000.0
  group('TextLayout vertical baseline placement', () {
    const double lineHeight = 1000.0; // (800 - (-200) + 0) × 1.0

    test('lines[0].baselineY == 0.0', () {
      final TextLayoutResult result = layout.layout('A\nA', fontSize: 1000.0);
      expect(result.lines[0].baselineY, equals(0.0));
    });

    test('lines[1].baselineY == lineHeight', () {
      final TextLayoutResult result = layout.layout('A\nA', fontSize: 1000.0);
      expect(result.lines[1].baselineY, closeTo(lineHeight, 0.001));
    });

    test('totalHeight == N × lineHeight for N lines', () {
      final TextLayoutResult result2 = layout.layout('A\nA', fontSize: 1000.0);
      expect(result2.totalHeight, closeTo(2 * lineHeight, 0.001));

      final TextLayoutResult result3 = layout.layout(
        'A\nA\nA',
        fontSize: 1000.0,
      );
      expect(result3.totalHeight, closeTo(3 * lineHeight, 0.001));
    });
  });

  // At fontSize=1000: 'A' advance=600, space advance=500
  group('TextLayout word-wrap', () {
    test('single word within maxWidth stays on one line', () {
      // 'A' width=600 ≤ maxWidth=700 → 1 line
      final TextLayoutResult result = layout.layout(
        'A',
        fontSize: 1000.0,
        maxWidth: 700.0,
      );
      expect(result.lines, hasLength(1));
    });

    test('two words exceeding maxWidth split to two lines', () {
      // 'A A': 600 + 500 + 600 = 1700 > 700 → 2 lines
      final TextLayoutResult result = layout.layout(
        'A A',
        fontSize: 1000.0,
        maxWidth: 700.0,
      );
      expect(result.lines, hasLength(2));
    });

    test(
      'word wider than maxWidth stays on its own line without splitting',
      () {
        // 'A' width=600 > maxWidth=100 → still 1 line (no char-level split)
        final TextLayoutResult result = layout.layout(
          'A',
          fontSize: 1000.0,
          maxWidth: 100.0,
        );
        expect(result.lines, hasLength(1));
        expect(result.lines[0].lineWidth, greaterThan(100.0));
      },
    );

    test('maxWidth: null disables word-wrap', () {
      // 'A A' without maxWidth → 1 line
      final TextLayoutResult result = layout.layout(
        'A A',
        fontSize: 1000.0,
        maxWidth: null,
      );
      expect(result.lines, hasLength(1));
    });
  });

  group('TextLayout per-line path commands', () {
    test(
      'y-coordinates are baseline-relative and equal across lines for same glyph',
      () {
        final TextLayoutResult result = layout.layout('A\nA', fontSize: 1000.0);
        final List<double> y0 = _getYValues(result.lines[0].commands);
        final List<double> y1 = _getYValues(result.lines[1].commands);
        expect(y0, isNotEmpty);
        expect(y0, equals(y1));
      },
    );
  });

  group('Barrel export', () {
    test(
      'TextLayout, TextLayoutResult, TextLineResult resolve from glyph_path import',
      () {
        // This test compiles and runs only if the types are exported.
        // The imports at the top of this file use `package:glyph_path/glyph_path.dart`.
        expect(TextLayout, isNotNull);
        expect(TextLayoutResult, isNotNull);
        expect(TextLineResult, isNotNull);
      },
    );
  });

  // At fontSize=1000, scale=1.0: 'A' advance=600, 'AA' advance=1200
  group('TextLayout alignment', () {
    test('left alignment: each line starts at x=0.0', () {
      final TextLayoutResult result = layout.layout(
        'A\nA',
        fontSize: 1000.0,
        alignment: TextAlign.left,
      );
      for (final TextLineResult line in result.lines) {
        if (line.commands.isNotEmpty) {
          final PathCommand firstCmd = line.commands.first;
          expect(firstCmd, isA<MoveTo>());
          expect((firstCmd as MoveTo).x, closeTo(0.0, 0.001));
        }
      }
    });

    test(
      'center alignment without maxWidth: longest line at x=0, short line offset by half',
      () {
        // 'AA' lineWidth=1200, 'A' lineWidth=600; referenceWidth=1200
        final TextLayoutResult result = layout.layout(
          'AA\nA',
          fontSize: 1000.0,
          alignment: TextAlign.center,
        );
        // Line 0 ('AA'): offset = (1200-1200)/2 = 0 → first MoveTo.x = 0.0
        final MoveTo firstCmd0 = result.lines[0].commands.first as MoveTo;
        expect(firstCmd0.x, closeTo(0.0, 0.001));
        // Line 1 ('A'): offset = (1200-600)/2 = 300 → first MoveTo.x = 300.0
        final MoveTo firstCmd1 = result.lines[1].commands.first as MoveTo;
        expect(firstCmd1.x, closeTo(300.0, 0.001));
      },
    );

    test(
      'right alignment with maxWidth: first MoveTo.x == maxWidth - lineWidth',
      () {
        const double maxWidth = 1000.0;
        final TextLayoutResult result = layout.layout(
          'A\nA',
          fontSize: 1000.0,
          alignment: TextAlign.right,
          maxWidth: maxWidth,
        );
        for (final TextLineResult line in result.lines) {
          if (line.commands.isNotEmpty) {
            final MoveTo firstCmd = line.commands.first as MoveTo;
            expect(firstCmd.x, closeTo(maxWidth - line.lineWidth, 0.001));
          }
        }
      },
    );

    test('alignment omitted produces same result as TextAlign.left', () {
      final TextLayoutResult withDefault = layout.layout(
        'A\nA',
        fontSize: 1000.0,
      );
      final TextLayoutResult withLeft = layout.layout(
        'A\nA',
        fontSize: 1000.0,
        alignment: TextAlign.left,
      );
      expect(withDefault.lines.length, equals(withLeft.lines.length));
      for (int i = 0; i < withDefault.lines.length; i++) {
        if (withDefault.lines[i].commands.isNotEmpty) {
          final double x0 = (withDefault.lines[i].commands.first as MoveTo).x;
          final double x1 = (withLeft.lines[i].commands.first as MoveTo).x;
          expect(x0, closeTo(x1, 0.001));
        }
      }
    });

    test('right alignment offsets CubicTo control point x coordinates', () {
      final File otfFile = File('test/fixtures/STIXSizThreeSymBol.otf');
      if (!otfFile.existsSync()) return; // skip if fixture absent

      final Font otfFont = Font.parse(otfFile.readAsBytesSync());
      final TextLayout otfLayout = TextLayout(otfFont);
      const double maxWidth = 200.0;

      final TextLayoutResult baseline = otfLayout.layout('(', fontSize: 24.0);
      final TextLayoutResult aligned = otfLayout.layout(
        '(',
        fontSize: 24.0,
        alignment: TextAlign.right,
        maxWidth: maxWidth,
      );

      // Gather original and aligned x values from CubicTo commands
      final List<CubicTo> origCubics = baseline.lines
          .expand((TextLineResult l) => l.commands)
          .whereType<CubicTo>()
          .toList();
      final List<CubicTo> alignedCubics = aligned.lines
          .expand((TextLineResult l) => l.commands)
          .whereType<CubicTo>()
          .toList();

      expect(origCubics, isNotEmpty, reason: 'CFF font must produce CubicTo');
      expect(alignedCubics.length, equals(origCubics.length));

      final double lineWidth = baseline.lines.first.lineWidth;
      final double dx = maxWidth - lineWidth;
      for (int i = 0; i < origCubics.length; i++) {
        expect(
          alignedCubics[i].control1X,
          closeTo(origCubics[i].control1X + dx, 0.001),
        );
        expect(
          alignedCubics[i].control2X,
          closeTo(origCubics[i].control2X + dx, 0.001),
        );
        expect(alignedCubics[i].x, closeTo(origCubics[i].x + dx, 0.001));
      }
    });

    test('TextLayoutResult.alignment retains the specified alignment', () {
      final TextLayoutResult resultLeft = layout.layout(
        'A',
        fontSize: 1000.0,
        alignment: TextAlign.left,
      );
      expect(resultLeft.alignment, equals(TextAlign.left));

      final TextLayoutResult resultCenter = layout.layout(
        'A',
        fontSize: 1000.0,
        alignment: TextAlign.center,
      );
      expect(resultCenter.alignment, equals(TextAlign.center));

      final TextLayoutResult resultRight = layout.layout(
        'A',
        fontSize: 1000.0,
        alignment: TextAlign.right,
      );
      expect(resultRight.alignment, equals(TextAlign.right));
    });

    test(
      'center alignment with maxWidth<=0 behaves identically to maxWidth: null',
      () {
        // maxWidth=0 and maxWidth=-1 must be treated as "no constraint":
        // referenceWidth should be the widest line, not the non-positive value.
        // 'AA' lineWidth=1200, 'A' lineWidth=600; referenceWidth should be 1200.
        final TextLayoutResult withNull = layout.layout(
          'AA\nA',
          fontSize: 1000.0,
          alignment: TextAlign.center,
        );
        final TextLayoutResult withZero = layout.layout(
          'AA\nA',
          fontSize: 1000.0,
          alignment: TextAlign.center,
          maxWidth: 0,
        );
        final TextLayoutResult withNegative = layout.layout(
          'AA\nA',
          fontSize: 1000.0,
          alignment: TextAlign.center,
          maxWidth: -100,
        );

        for (int i = 0; i < withNull.lines.length; i++) {
          if (withNull.lines[i].commands.isEmpty) continue;
          final double xNull = (withNull.lines[i].commands.first as MoveTo).x;
          final double xZero = (withZero.lines[i].commands.first as MoveTo).x;
          final double xNeg =
              (withNegative.lines[i].commands.first as MoveTo).x;
          expect(
            xZero,
            closeTo(xNull, 0.001),
            reason: 'maxWidth=0 line $i should match maxWidth=null',
          );
          expect(
            xNeg,
            closeTo(xNull, 0.001),
            reason: 'maxWidth=-100 line $i should match maxWidth=null',
          );
        }
      },
    );

    test(
      'right alignment with maxWidth<=0 uses widest line as reference, not non-positive value',
      () {
        // 'A' lineWidth=600; with maxWidth=0 the offset should not be 0-600=-600.
        // It should fall back to referenceWidth=600 → offset=0.
        final TextLayoutResult result = layout.layout(
          'A',
          fontSize: 1000.0,
          alignment: TextAlign.right,
          maxWidth: 0,
        );
        final MoveTo first = result.lines.first.commands.first as MoveTo;
        // referenceWidth falls back to lineWidth=600 → dx = 600-600 = 0
        expect(first.x, closeTo(0.0, 0.001));
      },
    );
  });

  // At fontSize=1000, scale=1.0: 'A' advance=600, 'AA' advance=1200.
  group('TextLineResult.glyphs', () {
    test('single character produces one glyph entry', () {
      final TextLayoutResult result = layout.layout('A', fontSize: 1000.0);
      expect(result.lines.first.glyphs, hasLength(1));
    });

    test('two characters produce two glyph entries', () {
      final TextLayoutResult result = layout.layout('AA', fontSize: 1000.0);
      expect(result.lines.first.glyphs, hasLength(2));
    });

    test('first glyph positionX is 0.0', () {
      final TextLayoutResult result = layout.layout('AA', fontSize: 1000.0);
      expect(result.lines.first.glyphs.first.positionX, closeTo(0.0, 0.001));
    });

    test(
      'second glyph positionX equals first glyph advanceWidth (no kern)',
      () {
        final TextLayoutResult result = layout.layout(
          'AA',
          fontSize: 1000.0,
          kerning: false,
        );
        final List<GlyphPathResult> glyphs = result.lines.first.glyphs;
        expect(glyphs[1].positionX, closeTo(glyphs[0].advanceWidth, 0.001));
      },
    );

    test(
      'glyph commands are in glyph-local coordinates (same for each line)',
      () {
        final TextLayoutResult result = layout.layout(
          'A\nA',
          fontSize: 1000.0,
          alignment: TextAlign.right,
        );
        final List<PathCommand> cmds0 = result.lines[0].glyphs.first.commands;
        final List<PathCommand> cmds1 = result.lines[1].glyphs.first.commands;
        // Glyph-local: unaffected by alignment or line position
        expect(
          cmds0.whereType<MoveTo>().first.x,
          closeTo(cmds1.whereType<MoveTo>().first.x, 0.001),
        );
      },
    );

    test('empty line produces empty glyphs list', () {
      final TextLayoutResult result = layout.layout('A\n\nA', fontSize: 1000.0);
      expect(result.lines[1].glyphs, isEmpty);
    });
  });

  group('TextLineResult.alignmentOffset', () {
    test('left alignment has zero alignmentOffset', () {
      final TextLayoutResult result = layout.layout(
        'A',
        fontSize: 1000.0,
        alignment: TextAlign.left,
      );
      expect(result.lines.first.alignmentOffset, closeTo(0.0, 0.001));
    });

    test('right alignment with maxWidth has correct alignmentOffset', () {
      const double maxWidth = 1000.0;
      final TextLayoutResult result = layout.layout(
        'A',
        fontSize: 1000.0,
        alignment: TextAlign.right,
        maxWidth: maxWidth,
      );
      // lineWidth=600 → alignmentOffset = 1000 - 600 = 400
      expect(result.lines.first.alignmentOffset, closeTo(400.0, 0.001));
    });

    test(
      'center alignment shorter line has half-difference as alignmentOffset',
      () {
        // 'AA' lineWidth=1200, 'A' lineWidth=600; referenceWidth=1200
        final TextLayoutResult result = layout.layout(
          'AA\nA',
          fontSize: 1000.0,
          alignment: TextAlign.center,
        );
        // Line 0: (1200-1200)/2 = 0
        expect(result.lines[0].alignmentOffset, closeTo(0.0, 0.001));
        // Line 1: (1200-600)/2 = 300
        expect(result.lines[1].alignmentOffset, closeTo(300.0, 0.001));
      },
    );
  });

  group('commands consistent with glyphs plus offsets', () {
    test(
      'absolute X from glyph.positionX + alignmentOffset matches commands',
      () {
        const double maxWidth = 1000.0;
        final TextLayoutResult result = layout.layout(
          'A',
          fontSize: 1000.0,
          alignment: TextAlign.right,
          maxWidth: maxWidth,
        );
        final TextLineResult line = result.lines.first;
        final GlyphPathResult glyph = line.glyphs.first;
        final double dx = glyph.positionX + line.alignmentOffset;

        final MoveTo glyphMove = glyph.commands.whereType<MoveTo>().first;
        final MoveTo lineMove = line.commands.whereType<MoveTo>().first;
        expect(lineMove.x, closeTo(glyphMove.x + dx, 0.001));
      },
    );

    test(
      'reconstructed commands from glyphs match TextLineResult.commands',
      () {
        final TextLayoutResult result = layout.layout(
          'AA',
          fontSize: 1000.0,
          alignment: TextAlign.right,
          maxWidth: 1500.0,
        );
        final TextLineResult line = result.lines.first;
        final List<PathCommand> reconstructed = <PathCommand>[];
        for (final GlyphPathResult glyph in line.glyphs) {
          final double dx = glyph.positionX + line.alignmentOffset;
          for (final PathCommand cmd in glyph.commands) {
            reconstructed.add(switch (cmd) {
              MoveTo(:final double x, :final double y) => MoveTo(x + dx, y),
              LineTo(:final double x, :final double y) => LineTo(x + dx, y),
              QuadTo(
                :final double controlX,
                :final double controlY,
                :final double x,
                :final double y,
              ) =>
                QuadTo(controlX + dx, controlY, x + dx, y),
              CubicTo(
                :final double control1X,
                :final double control1Y,
                :final double control2X,
                :final double control2Y,
                :final double x,
                :final double y,
              ) =>
                CubicTo(
                  control1X + dx,
                  control1Y,
                  control2X + dx,
                  control2Y,
                  x + dx,
                  y,
                ),
              ClosePath() => ClosePath(),
            });
          }
        }

        expect(reconstructed.length, equals(line.commands.length));
        for (int i = 0; i < reconstructed.length; i++) {
          final PathCommand r = reconstructed[i];
          final PathCommand c = line.commands[i];
          if (r is MoveTo && c is MoveTo) {
            expect(c.x, closeTo(r.x, 0.001));
            expect(c.y, closeTo(r.y, 0.001));
          } else if (r is LineTo && c is LineTo) {
            expect(c.x, closeTo(r.x, 0.001));
          } else if (r is ClosePath && c is ClosePath) {
            // ok
          } else {
            fail('Command type mismatch at index $i');
          }
        }
      },
    );
  });

  group('measureText and generateGlyphPaths width equivalence', () {
    test(
      'measureText matches generateGlyphPaths total advance for single glyph',
      () {
        final double measured = font.measureText('A', fontSize: 1000.0).width;
        final TextPathResult result = font.generateGlyphPaths(
          'A',
          fontSize: 1000.0,
        );
        final double fromPath =
            result.glyphs.last.positionX + result.glyphs.last.advanceWidth;
        expect(measured, closeTo(fromPath, 0.001));
      },
    );

    test(
      'measureText matches generateGlyphPaths total advance for multi-char string',
      () {
        const String text = 'AA';
        final double measured = font.measureText(text, fontSize: 1000.0).width;
        final TextPathResult result = font.generateGlyphPaths(
          text,
          fontSize: 1000.0,
        );
        final double fromPath =
            result.glyphs.last.positionX + result.glyphs.last.advanceWidth;
        expect(measured, closeTo(fromPath, 0.001));
      },
    );
  });

  group('layout lineWidth matches generateGlyphPaths width (word-wrap)', () {
    test(
      'lineWidth of a wrapped line equals generateGlyphPaths advance for that text',
      () {
        // 'A A' wrapped at maxWidth=700 → two lines: ['A', 'A']
        final TextLayoutResult result = layout.layout(
          'A A',
          fontSize: 1000.0,
          maxWidth: 700.0,
        );
        expect(result.lines, hasLength(2));
        for (final TextLineResult line in result.lines) {
          if (line.glyphs.isEmpty) continue;
          final double expected =
              line.glyphs.last.positionX + line.glyphs.last.advanceWidth;
          expect(line.lineWidth, closeTo(expected, 0.001));
        }
      },
    );
  });

  group('normalizeToCubic', () {
    late Font curvedFont;
    late TextLayout curvedLayout;

    setUp(() {
      curvedFont = Font.parse(_buildCurvedLayoutTestFont());
      curvedLayout = TextLayout(curvedFont);
    });

    test('default normalizeToCubic:true produces no QuadTo in glyphs', () {
      final TextLayoutResult result = curvedLayout.layout(
        'A',
        fontSize: 1000.0,
      );
      for (final TextLineResult line in result.lines) {
        for (final GlyphPathResult glyph in line.glyphs) {
          expect(
            glyph.commands.whereType<QuadTo>(),
            isEmpty,
            reason: 'QuadTo should be absent with normalizeToCubic:true',
          );
        }
      }
    });

    test('default normalizeToCubic:true produces no QuadTo in commands', () {
      final TextLayoutResult result = curvedLayout.layout(
        'A',
        fontSize: 1000.0,
      );
      for (final TextLineResult line in result.lines) {
        expect(
          line.commands.whereType<QuadTo>(),
          isEmpty,
          reason:
              'QuadTo should be absent in commands with normalizeToCubic:true',
        );
      }
    });

    test('normalizeToCubic:false preserves QuadTo in glyphs', () {
      final TextLayoutResult result = curvedLayout.layout(
        'A',
        fontSize: 1000.0,
        normalizeToCubic: false,
      );
      final List<QuadTo> quads = result.lines
          .expand((TextLineResult l) => l.glyphs)
          .expand((GlyphPathResult g) => g.commands)
          .whereType<QuadTo>()
          .toList();
      expect(
        quads,
        isNotEmpty,
        reason: 'QuadTo should be preserved with normalizeToCubic:false',
      );
    });

    test('normalizeToCubic:false preserves QuadTo in commands', () {
      final TextLayoutResult result = curvedLayout.layout(
        'A',
        fontSize: 1000.0,
        normalizeToCubic: false,
      );
      final List<QuadTo> quads = result.lines
          .expand((TextLineResult l) => l.commands)
          .whereType<QuadTo>()
          .toList();
      expect(
        quads,
        isNotEmpty,
        reason:
            'QuadTo should be preserved in commands with normalizeToCubic:false',
      );
    });
  });

  group('TextLineResult commands caching', () {
    late TextLayout layout;

    setUp(() {
      layout = TextLayout(Font.parse(_buildLayoutTestFont()));
    });

    test('commands returns same list instance on repeated access', () {
      final TextLayoutResult result = layout.layout('A', fontSize: 16.0);
      final TextLineResult line = result.lines.first;
      expect(identical(line.commands, line.commands), isTrue);
    });

    test('commands is empty and cached for a line with no glyphs', () {
      final TextLineResult emptyLine = TextLineResult(
        baselineY: 0.0,
        lineWidth: 0.0,
      );
      expect(emptyLine.commands, isEmpty);
      expect(identical(emptyLine.commands, emptyLine.commands), isTrue);
    });
  });

  // At fontSize=1000: 'A' advance=600, space advance=500.
  group('TextLayout word-wrap whitespace preservation', () {
    test('consecutive spaces between words are preserved on the same line', () {
      // 'A  A' (two spaces): lineWidth=2200 if preserved, 1700 if collapsed
      final TextLayoutResult result = layout.layout(
        'A  A',
        fontSize: 1000.0,
        maxWidth: 3000.0,
      );
      expect(result.lines, hasLength(1));
      expect(result.lines.first.lineWidth, closeTo(2200.0, 0.001));
    });

    test('leading spaces in the paragraph are preserved', () {
      // '  A' (two leading spaces): lineWidth=1600 if preserved, 600 if dropped
      final TextLayoutResult result = layout.layout(
        '  A',
        fontSize: 1000.0,
        maxWidth: 3000.0,
      );
      expect(result.lines, hasLength(1));
      expect(result.lines.first.lineWidth, closeTo(1600.0, 0.001));
    });

    test('trailing spaces in the paragraph are preserved on the last line', () {
      // 'A  ' (two trailing spaces): lineWidth=1600 if preserved, 600 if dropped
      final TextLayoutResult result = layout.layout(
        'A  ',
        fontSize: 1000.0,
        maxWidth: 3000.0,
      );
      expect(result.lines, hasLength(1));
      expect(result.lines.first.lineWidth, closeTo(1600.0, 0.001));
    });

    test('separator whitespace is discarded at wrap boundary', () {
      // 'A  A' (two spaces), maxWidth=1500: wraps as ['A'(600), 'A'(600)]
      final TextLayoutResult result = layout.layout(
        'A  A',
        fontSize: 1000.0,
        maxWidth: 1500.0,
      );
      expect(result.lines, hasLength(2));
      expect(result.lines[0].lineWidth, closeTo(600.0, 0.001));
      expect(result.lines[1].lineWidth, closeTo(600.0, 0.001));
    });

    test(
      'separator whitespace at wrap boundary is discarded from glyph list',
      () {
        // 'A  A' wrapped at 1500: second line should have only 1 glyph ('A'),
        // not 3 glyphs (' ', ' ', 'A') as when the separator is carried over.
        final TextLayoutResult result = layout.layout(
          'A  A',
          fontSize: 1000.0,
          maxWidth: 1500.0,
        );
        expect(result.lines, hasLength(2));
        expect(result.lines[1].glyphs, hasLength(1));
        expect(result.lines[1].glyphs.first.sourceText, equals('A'));
      },
    );

    test('lineWidth of second line excludes discarded separator', () {
      final double wordWidth = font.measureText('A', fontSize: 1000.0).width;
      final TextLayoutResult result = layout.layout(
        'A  A',
        fontSize: 1000.0,
        maxWidth: 1500.0,
      );
      expect(result.lines[1].lineWidth, closeTo(wordWidth, 0.001));
    });

    test('wrapped line after first does not start with a space', () {
      // When the separator triggers a wrap, the first glyph of the new line
      // must not be a space character.
      final TextLayoutResult result = layout.layout(
        'A  A',
        fontSize: 1000.0,
        maxWidth: 1500.0,
      );
      expect(result.lines, hasLength(2));
      expect(result.lines[1].glyphs.first.sourceText, isNot(' '));
    });

    test('sum of line widths equals paragraph width when no wrapping occurs', () {
      // Separator whitespace is discarded at wrap boundaries, so this invariant
      // only holds when the paragraph fits on a single line without wrapping.
      const String para = 'A  A';
      final double originalWidth = font
          .measureText(para, fontSize: 1000.0)
          .width;
      final TextLayoutResult result = layout.layout(
        para,
        fontSize: 1000.0,
        maxWidth: 5000.0,
      );
      final double sumWidth = result.lines.fold(
        0.0,
        (double acc, TextLineResult l) => acc + l.lineWidth,
      );
      expect(sumWidth, closeTo(originalWidth, 0.001));
    });
  });

  // Cross-boundary kern: tests verify that wrap decisions and lineWidth reflect
  // the full-string measurement (including kern pairs at token join points),
  // not the sum of individually-measured token widths.
  //
  // Font: kern('A', space) = kernAToSpace design units.
  // At fontSize=1000 (scale=1.0):
  //   advA=600, advSpace=500, kern(space,A)=0
  //   measureText("A A") = 600 + kernAToSpace + 500 + 0 + 600 = 1700 + kernAToSpace
  //   sum of tokens    = 600 + 500 + 600 = 1700
  group('cross-boundary kern pairs in word-wrap', () {
    test('negative cross-boundary kern places word on current line when full '
        'candidate fits within maxWidth', () {
      // kern('A', space) = -100 → measureText("A A") = 1600
      // sum of tokens = 1700 > maxWidth=1650, but full string = 1600 ≤ 1650
      // → word MUST stay on the current line (not wrapped)
      final Font kernFont = Font.parse(_buildKernTestFont(-100));
      final TextLayout kernLayout = TextLayout(kernFont);
      final TextLayoutResult result = kernLayout.layout(
        'A A',
        fontSize: 1000.0,
        maxWidth: 1650.0,
        kerning: true,
      );
      expect(result.lines, hasLength(1));
    });

    test('positive cross-boundary kern wraps word to next line when full '
        'candidate exceeds maxWidth', () {
      // kern('A', space) = +100 → measureText("A A") = 1800
      // sum of tokens = 1700 ≤ maxWidth=1750, but full string = 1800 > 1750
      // → word MUST wrap to the next line
      final Font kernFont = Font.parse(_buildKernTestFont(100));
      final TextLayout kernLayout = TextLayout(kernFont);
      final TextLayoutResult result = kernLayout.layout(
        'A A',
        fontSize: 1000.0,
        maxWidth: 1750.0,
        kerning: true,
      );
      expect(result.lines, hasLength(2));
    });

    test(
      'TextLineResult.lineWidth equals glyph-derived advance for wrapped line '
      'whose font has cross-boundary kern pairs',
      () {
        // "A A A" with kern=-100 and maxWidth=2200:
        //   measureText("A A A") = 2600 > 2200 → wraps after "A A"
        //   glyph-derived width for "A A" = 1600 (kern at A→space is applied)
        final Font kernFont = Font.parse(_buildKernTestFont(-100));
        final TextLayout kernLayout = TextLayout(kernFont);
        final TextLayoutResult result = kernLayout.layout(
          'A A A',
          fontSize: 1000.0,
          maxWidth: 2200.0,
          kerning: true,
        );
        for (final TextLineResult line in result.lines) {
          if (line.glyphs.isEmpty) continue;
          final double expected =
              line.glyphs.last.positionX + line.glyphs.last.advanceWidth;
          expect(
            line.lineWidth,
            closeTo(expected, 0.001),
            reason: 'lineWidth must equal glyph-derived advance, not token-sum',
          );
        }
      },
    );

    test('center alignment offset is derived from glyph-derived lineWidth, '
        'not precomputed token-sum estimate', () {
      // "A A A" with kern=-100, maxWidth=2200, center alignment:
      //   line 0 = "A A" → glyph-derived lineWidth=1600, offset=(2200-1600)/2=300
      //   OLD: lineWidth=1700 (token-sum) → offset=(2200-1700)/2=250  ← wrong
      final Font kernFont = Font.parse(_buildKernTestFont(-100));
      final TextLayout kernLayout = TextLayout(kernFont);
      final TextLayoutResult result = kernLayout.layout(
        'A A A',
        fontSize: 1000.0,
        maxWidth: 2200.0,
        kerning: true,
        alignment: TextAlign.center,
      );
      expect(result.lines, hasLength(greaterThanOrEqualTo(2)));
      final TextLineResult line0 = result.lines[0];
      expect(line0.lineWidth, closeTo(1600.0, 0.001));
      expect(line0.alignmentOffset, closeTo((2200.0 - 1600.0) / 2, 0.001));
    });
  });

  // Correctness pin: 50-word paragraph wrap result must survive the refactoring.
  // At fontSize=1000: 'A'=600, ' '=500, no kern.
  // 'A A A A' = 3900 ≤ 4000; 'A A A A A' = 5000 > 4000 → 4 words per line.
  // 50 words / 4 = 12 full lines + 1 line of 2 = 13 lines total.
  group('incremental wrap equivalence — 50-word paragraph', () {
    test('line count matches expected value before and after refactoring', () {
      final TextLayout testLayout = TextLayout(
        Font.parse(_buildLayoutTestFont()),
      );
      final String para = List<String>.filled(50, 'A').join(' ');
      final TextLayoutResult result = testLayout.layout(
        para,
        fontSize: 1000.0,
        maxWidth: 4000.0,
      );
      expect(result.lines, hasLength(13));
    });

    test('all line widths match glyph-derived advance', () {
      final TextLayout testLayout = TextLayout(
        Font.parse(_buildLayoutTestFont()),
      );
      final String para = List<String>.filled(50, 'A').join(' ');
      final TextLayoutResult result = testLayout.layout(
        para,
        fontSize: 1000.0,
        maxWidth: 4000.0,
      );
      for (final TextLineResult line in result.lines) {
        if (line.glyphs.isEmpty) continue;
        final double expected =
            line.glyphs.last.positionX + line.glyphs.last.advanceWidth;
        expect(line.lineWidth, closeTo(expected, 0.001));
      }
    });
  });

  // Red test: verifies that measureText is NOT called with the full accumulated
  // candidate string during word wrap. With full-string approach, candidate
  // strings grow up to 7 chars ('A A A A') for 4-words-per-line layout.
  // After the glyph-ID rewrite, _wrapParagraph must bypass measureText
  // entirely. Any call through debugMeasureHook means measureText is still being
  // invoked and the optimization is not applied.
  group('glyph-ID wrap: measureText call count', () {
    test('measureText is not called at all during word-wrap after rewrite', () {
      final TextLayout spyLayout = TextLayout(
        Font.parse(_buildLayoutTestFont()),
      );
      int callCount = 0;
      spyLayout.debugMeasureHook = (String _) => callCount++;

      final String para = List<String>.filled(50, 'A').join(' ');
      spyLayout.layout(para, fontSize: 1000.0, maxWidth: 4000.0);

      expect(
        callCount,
        equals(0),
        reason: 'word-wrap must not call measureText after glyph-ID rewrite',
      );
    });
  });

  group('TextLayout line-start word width', () {
    test('line-start word width equals measured single-word width', () {
      // 'A A' wrapped at maxWidth=700 → two lines: ['A', 'A']
      // Second line: 'A' at line start (prevLastGlyphId=null path).
      final TextLayoutResult result = layout.layout(
        'A A',
        fontSize: 1000.0,
        maxWidth: 700.0,
      );
      expect(result.lines, hasLength(2));
      final double singleWidth = font.measureText('A', fontSize: 1000.0).width;
      expect(result.lines[1].lineWidth, closeTo(singleWidth, 0.001));
    });

    test('line-start and in-line word widths are equal without kerning', () {
      // Without kerning, 'A' at line start and 'A' measured alone have the same width.
      final TextLayoutResult result = layout.layout(
        'A A',
        fontSize: 1000.0,
        maxWidth: 700.0,
        kerning: false,
      );
      expect(result.lines, hasLength(2));
      expect(
        result.lines[0].lineWidth,
        closeTo(result.lines[1].lineWidth, 0.001),
      );
    });
  });

  group('TextLayout – maxInputTextLength guard', () {
    late TextLayout engine;

    setUpAll(() {
      final Uint8List bytes = File(
        'test/fixtures/NotoSans-Regular.ttf',
      ).readAsBytesSync();
      engine = TextLayout(Font.parse(bytes));
    });

    test(
      'layout throws ArgumentError when text exceeds maxInputTextLength',
      () {
        final String overLimit = 'a' * (ResourceLimits.maxInputTextLength + 1);
        expect(
          () => engine.layout(overLimit, fontSize: 16.0),
          throwsA(isA<ArgumentError>()),
        );
      },
    );

    test('layout accepts text at exactly maxInputTextLength', () {
      final String atLimit = 'a' * ResourceLimits.maxInputTextLength;
      expect(() => engine.layout(atLimit, fontSize: 16.0), returnsNormally);
    });
  });

  group('TextLayout – fontSize validation', () {
    late TextLayout engine;

    setUpAll(() {
      final Uint8List bytes = File(
        'test/fixtures/NotoSans-Regular.ttf',
      ).readAsBytesSync();
      engine = TextLayout(Font.parse(bytes));
    });

    // Regression test: Font.generateGlyphPaths validates fontSize, but
    // TextLayout.layout() previously never called it for empty text/lines
    // (paragraphs consisting only of empty strings never reach
    // Font.generateGlyphPaths), silently bypassing the "fontSize must be
    // finite and positive" contract and returning NaN/Infinite metrics.
    test('layout throws ArgumentError for NaN fontSize with empty text', () {
      expect(
        () => engine.layout('', fontSize: double.nan),
        throwsA(isA<ArgumentError>()),
      );
    });

    test(
      'layout throws ArgumentError for astronomically large fontSize with empty text',
      () {
        expect(
          () => engine.layout('', fontSize: double.maxFinite),
          throwsA(isA<ArgumentError>()),
        );
      },
    );

    test('layout throws ArgumentError for non-positive fontSize', () {
      expect(
        () => engine.layout('Hello', fontSize: 0.0),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('layout throws ArgumentError when fontSize exceeds maxFontSize even '
        'for text made only of newlines', () {
      expect(
        () => engine.layout('\n\n\n', fontSize: ResourceLimits.maxFontSize + 1),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('layout accepts a normal fontSize with empty text', () {
      expect(() => engine.layout('', fontSize: 16.0), returnsNormally);
    });
  });
}
