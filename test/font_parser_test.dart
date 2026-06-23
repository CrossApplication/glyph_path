import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/font_parser.dart';
import 'package:glyph_path/src/path_commands.dart';

// Builds a minimal valid TrueType font binary for testing.
// Contains: head, hhea, maxp, cmap (format 4), loca, glyf, hmtx tables.
// The font has 2 glyphs: glyph 0 (.notdef, empty) and glyph 1 ('A', simple triangle).
Uint8List _buildMinimalFont({
  int unitsPerEm = 1000,
  int ascender = 800,
  int descender = -200,
}) {
  // We'll build each table as bytes and assemble them.
  final Map<String, Uint8List> tableData = <String, Uint8List>{};

  // --- head table (54 bytes) ---
  {
    final Uint8List b = Uint8List(54);
    final ByteData v = ByteData.sublistView(b);
    v.setUint32(0, 0x00010000, Endian.big); // version 1.0
    v.setUint32(4, 0x00000000, Endian.big); // fontRevision
    v.setUint32(8, 0, Endian.big); // checkSumAdjustment
    v.setUint32(12, 0x5F0F3CF5, Endian.big); // magicNumber
    v.setUint16(16, 0, Endian.big); // flags
    v.setUint16(18, unitsPerEm, Endian.big);
    // created/modified: 16 bytes at 20-35 (zeros ok)
    // bounds at 36-43
    v.setInt16(36, 0, Endian.big); // xMin
    v.setInt16(38, 0, Endian.big); // yMin
    v.setInt16(40, unitsPerEm, Endian.big); // xMax
    v.setInt16(42, ascender, Endian.big); // yMax
    v.setUint16(44, 0, Endian.big); // macStyle
    v.setUint16(46, 8, Endian.big); // lowestRecPPEM
    v.setInt16(48, 2, Endian.big); // fontDirectionHint
    v.setInt16(50, 0, Endian.big); // indexToLocFormat = 0 (short)
    v.setInt16(52, 0, Endian.big); // glyphDataFormat
    tableData['head'] = b;
  }

  // --- hhea table (36 bytes) ---
  {
    final Uint8List b = Uint8List(36);
    final ByteData v = ByteData.sublistView(b);
    v.setUint32(0, 0x00010000, Endian.big); // version
    v.setInt16(4, ascender, Endian.big);
    v.setInt16(6, descender, Endian.big);
    v.setInt16(8, 0, Endian.big); // lineGap
    v.setUint16(10, unitsPerEm, Endian.big); // advanceWidthMax
    // rest zeros
    v.setUint16(34, 2, Endian.big); // numberOfHMetrics = 2
    tableData['hhea'] = b;
  }

  // --- maxp table (6 bytes, version 0.5) ---
  {
    final Uint8List b = Uint8List(6);
    final ByteData v = ByteData.sublistView(b);
    v.setUint32(0, 0x00005000, Endian.big); // version 0.5
    v.setUint16(4, 2, Endian.big); // numGlyphs = 2
    tableData['maxp'] = b;
  }

  // --- cmap table ---
  // Format 4, 1 segment mapping U+0041 ('A') to glyph 1.
  // Sentinel segment: start=0xFFFF, end=0xFFFF, delta=1, rangeOffset=0
  {
    const int segCount = 2;
    const int headerSize = 14;
    const int arraysSize = (segCount * 4 + 1) * 2; // no glyphIdArray
    const int subtableLength = headerSize + arraysSize;
    // cmap header: version(2) + numTables(2) + encoding record(8) = 12 bytes
    const int cmapHeaderSize = 12;
    const int totalCmapSize = cmapHeaderSize + subtableLength;
    final Uint8List b = Uint8List(totalCmapSize);
    final ByteData v = ByteData.sublistView(b);
    int pos = 0;
    v.setUint16(pos, 0, Endian.big);
    pos += 2; // version
    v.setUint16(pos, 1, Endian.big);
    pos += 2; // numTables = 1
    // encoding record: platformID=3, encodingID=1, offset=12
    v.setUint16(pos, 3, Endian.big);
    pos += 2; // platformID
    v.setUint16(pos, 1, Endian.big);
    pos += 2; // encodingID
    v.setUint32(pos, cmapHeaderSize, Endian.big);
    pos += 4; // offset to subtable

    // format 4 subtable at offset 12
    v.setUint16(pos, 4, Endian.big);
    pos += 2; // format
    v.setUint16(pos, subtableLength, Endian.big);
    pos += 2; // length
    v.setUint16(pos, 0, Endian.big);
    pos += 2; // language
    v.setUint16(pos, segCount * 2, Endian.big);
    pos += 2; // segCountX2
    v.setUint16(pos, 0, Endian.big);
    pos += 2; // searchRange
    v.setUint16(pos, 0, Endian.big);
    pos += 2; // entrySelector
    v.setUint16(pos, 0, Endian.big);
    pos += 2; // rangeShift
    // endCode
    v.setUint16(pos, 0x0041, Endian.big);
    pos += 2; // end = 0x41
    v.setUint16(pos, 0xFFFF, Endian.big);
    pos += 2; // sentinel
    v.setUint16(pos, 0, Endian.big);
    pos += 2; // reservedPad
    // startCode
    v.setUint16(pos, 0x0041, Endian.big);
    pos += 2;
    v.setUint16(pos, 0xFFFF, Endian.big);
    pos += 2;
    // idDelta: glyph = code + delta. For 'A'=0x41 -> glyph 1: delta = 1-0x41 = -64
    v.setInt16(pos, 1 - 0x41, Endian.big);
    pos += 2;
    v.setInt16(pos, 1, Endian.big);
    pos += 2; // sentinel
    // idRangeOffset
    v.setUint16(pos, 0, Endian.big);
    pos += 2;
    v.setUint16(pos, 0, Endian.big);
    pos += 2;
    tableData['cmap'] = b;
  }

  // --- glyf table ---
  // Glyph 0 (notdef): empty (0 bytes, indicated by loca[0]==loca[1])
  // Glyph 1 ('A'): simple glyph with 1 contour (triangle), 3 on-curve points
  {
    // Simple glyph: header(10) + endPts(2) + instrLen(2) + flags(3) + xcoords(3) + ycoords(3) = 23 bytes
    final List<int> glyphBytes = <int>[];
    // numberOfContours = 1
    glyphBytes.addAll(<int>[0x00, 0x01]);
    // bounds
    glyphBytes.addAll(<int>[0x00, 0x00, 0x00, 0x00]); // xMin=0, yMin=0
    glyphBytes.addAll(<int>[0x03, 0xE8, 0x03, 0xE8]); // xMax=1000, yMax=1000
    // endPtsOfContours: [2] (3 points)
    glyphBytes.addAll(<int>[0x00, 0x02]);
    // instructionLength = 0
    glyphBytes.addAll(<int>[0x00, 0x00]);
    // flags: 3 on-curve points, x-short-positive, y-short-positive (0x37)
    glyphBytes.addAll(<int>[0x37, 0x37, 0x37]);
    // x-coordinates (deltas as uint8): 0, 100, 100 (absolute: 0, 100, 200)
    glyphBytes.addAll(<int>[0x00, 0x64, 0x64]);
    // y-coordinates (deltas): 0, 100, 0 (absolute: 0, 100, 100)
    glyphBytes.addAll(<int>[0x00, 0x64, 0x00]);
    tableData['glyf'] = Uint8List.fromList(glyphBytes);
  }

  // --- loca table (short format, indexToLocFormat=0) ---
  // 3 entries (numGlyphs+1): [0, 0, ceil(glyfLen/2)] but stored as /2
  // glyph 0 offset: 0 -> stored 0
  // glyph 1 offset: 0 (notdef is empty, loca[0]==loca[1])
  // glyph 2 offset: glyfLen (stored as glyfLen/2 if even, else padded)
  {
    final int glyfLen = tableData['glyf']!.length;
    // Pad glyf to even length if needed
    if (glyfLen % 2 != 0) {
      tableData['glyf'] = Uint8List.fromList(<int>[...tableData['glyf']!, 0]);
    }
    final int glyfPadded = tableData['glyf']!.length;
    final Uint8List b = Uint8List(6); // 3 * 2
    final ByteData v = ByteData.sublistView(b);
    v.setUint16(0, 0, Endian.big); // glyph 0 offset / 2 = 0
    v.setUint16(2, 0, Endian.big); // glyph 1 offset / 2 = 0 (notdef empty)
    v.setUint16(4, glyfPadded ~/ 2, Endian.big); // end
    tableData['loca'] = b;
  }

  // --- hmtx table ---
  // numberOfHMetrics=2, numGlyphs=2
  // Each hMetric: advanceWidth(2) + lsb(2) = 4 bytes per metric
  // glyph 0: advanceWidth=500, lsb=0
  // glyph 1: advanceWidth=600, lsb=0
  {
    final Uint8List b = Uint8List(8);
    final ByteData v = ByteData.sublistView(b);
    v.setUint16(0, 500, Endian.big); // glyph 0 advance
    v.setInt16(2, 0, Endian.big); // glyph 0 lsb
    v.setUint16(4, 600, Endian.big); // glyph 1 advance
    v.setInt16(6, 0, Endian.big); // glyph 1 lsb
    tableData['hmtx'] = b;
  }

  // Assemble the font binary
  // Layout: offsetTable(12) + tableDirectory(numTables*16) + table data
  final List<String> tableNames = <String>[
    'cmap',
    'glyf',
    'head',
    'hhea',
    'hmtx',
    'loca',
    'maxp',
  ];
  final int numTables = tableNames.length;
  final int dirOffset = 12 + numTables * 16;

  // Calculate table offsets
  final Map<String, int> tableOffsets = <String, int>{};
  int currentOffset = dirOffset;
  for (final String name in tableNames) {
    tableOffsets[name] = currentOffset;
    currentOffset += tableData[name]!.length;
    // 4-byte align
    if (currentOffset % 4 != 0) currentOffset += 4 - (currentOffset % 4);
  }

  final int totalSize = currentOffset;
  final Uint8List font = Uint8List(totalSize);
  final ByteData fontView = ByteData.sublistView(font);

  // Write Offset Table
  fontView.setUint32(0, 0x00010000, Endian.big); // sfVersion
  fontView.setUint16(4, numTables, Endian.big);
  fontView.setUint16(6, 0, Endian.big); // searchRange
  fontView.setUint16(8, 0, Endian.big); // entrySelector
  fontView.setUint16(10, 0, Endian.big); // rangeShift

  // Write Table Directory
  int dirPos = 12;
  for (final String name in tableNames) {
    final List<int> nameBytes = name.codeUnits;
    font[dirPos] = nameBytes[0];
    font[dirPos + 1] = nameBytes[1];
    font[dirPos + 2] = nameBytes[2];
    font[dirPos + 3] = nameBytes[3];
    fontView.setUint32(dirPos + 4, 0, Endian.big); // checksum
    fontView.setUint32(dirPos + 8, tableOffsets[name]!, Endian.big);
    fontView.setUint32(dirPos + 12, tableData[name]!.length, Endian.big);
    dirPos += 16;
  }

  // Write table data
  for (final String name in tableNames) {
    final int offset = tableOffsets[name]!;
    final Uint8List data = tableData[name]!;
    font.setRange(offset, offset + data.length, data);
  }

  return font;
}

// Builds a minimal OTTO (CFF-flavored) font binary for testing.
// Tables: head, hhea, maxp, cmap, hmtx, CFF  (no glyf, no loca)
// Uses the same CFF binary as cff_table_test.dart (2 glyphs: notdef + 'A' triangle)
Uint8List _buildMinimalOtfFont({int unitsPerEm = 1000}) {
  final Map<String, Uint8List> tableData = <String, Uint8List>{};

  // head table (54 bytes)
  {
    final Uint8List b = Uint8List(54);
    final ByteData v = ByteData.sublistView(b);
    v.setUint32(0, 0x00010000, Endian.big);
    v.setUint32(12, 0x5F0F3CF5, Endian.big);
    v.setUint16(18, unitsPerEm, Endian.big);
    v.setInt16(50, 0, Endian.big);
    tableData['head'] = b;
  }

  // hhea table (36 bytes)
  {
    final Uint8List b = Uint8List(36);
    final ByteData v = ByteData.sublistView(b);
    v.setUint32(0, 0x00010000, Endian.big);
    v.setInt16(4, 800, Endian.big);
    v.setInt16(6, -200, Endian.big);
    v.setUint16(34, 2, Endian.big);
    tableData['hhea'] = b;
  }

  // maxp table (6 bytes, v0.5)
  {
    final Uint8List b = Uint8List(6);
    final ByteData v = ByteData.sublistView(b);
    v.setUint32(0, 0x00005000, Endian.big);
    v.setUint16(4, 2, Endian.big);
    tableData['maxp'] = b;
  }

  // cmap (U+0041 → glyph 1)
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
    for (int k = 0; k < 3; k++) {
      v.setUint16(pos, 0, Endian.big);
      pos += 2;
    }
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

  // hmtx (2 glyphs, 2 hMetrics)
  {
    final Uint8List b = Uint8List(8);
    final ByteData v = ByteData.sublistView(b);
    v.setUint16(0, 500, Endian.big);
    v.setInt16(2, 0, Endian.big);
    v.setUint16(4, 600, Endian.big);
    v.setInt16(6, 0, Endian.big);
    tableData['hmtx'] = b;
  }

  // CFF  table — minimal CFF (same bytes as cff_table_test.dart)
  tableData['CFF '] = Uint8List.fromList(<int>[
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

  // Assemble OTTO font (sfVersion = 0x4F54544F)
  final List<String> tableNames = <String>[
    'CFF ',
    'cmap',
    'head',
    'hhea',
    'hmtx',
    'maxp',
  ];
  final int numTables = tableNames.length;
  final int dirOffset = 12 + numTables * 16;
  final Map<String, int> tableOffsets = <String, int>{};
  int currentOffset = dirOffset;
  for (final String name in tableNames) {
    tableOffsets[name] = currentOffset;
    currentOffset += tableData[name]!.length;
    if (currentOffset % 4 != 0) currentOffset += 4 - (currentOffset % 4);
  }
  final Uint8List font = Uint8List(currentOffset);
  final ByteData fontView = ByteData.sublistView(font);
  fontView.setUint32(0, 0x4F54544F, Endian.big); // 'OTTO'
  fontView.setUint16(4, numTables, Endian.big);
  int dirPos = 12;
  for (final String name in tableNames) {
    final List<int> nb = name.codeUnits;
    font[dirPos] = nb[0];
    font[dirPos + 1] = nb[1];
    font[dirPos + 2] = nb[2];
    font[dirPos + 3] = nb[3];
    fontView.setUint32(dirPos + 4, 0, Endian.big);
    fontView.setUint32(dirPos + 8, tableOffsets[name]!, Endian.big);
    fontView.setUint32(dirPos + 12, tableData[name]!.length, Endian.big);
    dirPos += 16;
  }
  for (final String name in tableNames) {
    final int offset = tableOffsets[name]!;
    font.setRange(offset, offset + tableData[name]!.length, tableData[name]!);
  }
  return font;
}

// Low-level font assembler: takes pre-built table data, assembles offset table and
// table directory. sfVersion is the 4-byte sfnt version tag.
Uint8List _assembleFont({
  required Map<String, Uint8List> tables,
  required int sfVersion,
}) {
  final List<String> tableNames = tables.keys.toList()..sort();
  final int numTables = tableNames.length;
  final int dirOffset = 12 + numTables * 16;
  final Map<String, int> tableOffsets = <String, int>{};
  int currentOffset = dirOffset;
  for (final String name in tableNames) {
    tableOffsets[name] = currentOffset;
    currentOffset += tables[name]!.length;
    if (currentOffset % 4 != 0) currentOffset += 4 - (currentOffset % 4);
  }
  final Uint8List font = Uint8List(currentOffset);
  final ByteData fontView = ByteData.sublistView(font);
  fontView.setUint32(0, sfVersion, Endian.big);
  fontView.setUint16(4, numTables, Endian.big);
  int dirPos = 12;
  for (final String name in tableNames) {
    final List<int> nb = name.codeUnits;
    font[dirPos] = nb[0];
    font[dirPos + 1] = nb[1];
    font[dirPos + 2] = nb[2];
    font[dirPos + 3] = nb[3];
    fontView.setUint32(dirPos + 4, 0, Endian.big);
    fontView.setUint32(dirPos + 8, tableOffsets[name]!, Endian.big);
    fontView.setUint32(dirPos + 12, tables[name]!.length, Endian.big);
    dirPos += 16;
  }
  for (final String name in tableNames) {
    final int off = tableOffsets[name]!;
    font.setRange(off, off + tables[name]!.length, tables[name]!);
  }
  return font;
}

// Simple glyph bytes: triangle with 3 on-curve points at (0,0),(100,100),(200,100).
// 23 bytes, padded to 24.
Uint8List get _simpleGlyphBytes => Uint8List.fromList(<int>[
  0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x03, 0xE8, 0x03, 0xE8,
  0x00, 0x02, 0x00, 0x00,
  0x37, 0x37, 0x37,
  0x00, 0x64, 0x64,
  0x00, 0x64, 0x00,
  0x00, // padding
]);

// Builds shared head/hhea/maxp/cmap/hmtx tables for a font with [numGlyphs] glyphs
// and cmap segments mapping code points to glyph IDs.
Map<String, Uint8List> _buildCommonTables({
  required int numGlyphs,
  required List<(int, int)> charMappings, // [(codepoint, glyphId)]
  int unitsPerEm = 1000,
  int ascender = 800,
  int descender = -200,
}) {
  final Map<String, Uint8List> tables = <String, Uint8List>{};

  // head
  final Uint8List head = Uint8List(54);
  final ByteData hv = ByteData.sublistView(head);
  hv.setUint32(0, 0x00010000, Endian.big);
  hv.setUint32(12, 0x5F0F3CF5, Endian.big);
  hv.setUint16(18, unitsPerEm, Endian.big);
  hv.setInt16(50, 0, Endian.big); // indexToLocFormat = 0 (short)
  tables['head'] = head;

  // hhea
  final Uint8List hhea = Uint8List(36);
  final ByteData hhv = ByteData.sublistView(hhea);
  hhv.setUint32(0, 0x00010000, Endian.big);
  hhv.setInt16(4, ascender, Endian.big);
  hhv.setInt16(6, descender, Endian.big);
  hhv.setUint16(34, numGlyphs, Endian.big);
  tables['hhea'] = hhea;

  // maxp
  final Uint8List maxp = Uint8List(6);
  final ByteData mv = ByteData.sublistView(maxp);
  mv.setUint32(0, 0x00005000, Endian.big);
  mv.setUint16(4, numGlyphs, Endian.big);
  tables['maxp'] = maxp;

  // cmap: build one segment per contiguous range (simplified: one segment + sentinel)
  // Sort mappings and build minimal format-4 subtable
  final List<(int, int)> sortedMaps = <(int, int)>[...charMappings]
    ..sort(((int, int) a, (int, int) b) => a.$1.compareTo(b.$1));
  final List<(int, int, int)> segments =
      <(int, int, int)>[]; // (start, end, delta)
  if (sortedMaps.isNotEmpty) {
    int segStart = sortedMaps[0].$1;
    int segEnd = sortedMaps[0].$1;
    int segDelta = sortedMaps[0].$2 - sortedMaps[0].$1;
    for (int i = 1; i < sortedMaps.length; i++) {
      final int cp = sortedMaps[i].$1;
      final int gid = sortedMaps[i].$2;
      if (cp == segEnd + 1 && gid == segEnd + segDelta + 1) {
        segEnd = cp;
      } else {
        segments.add((segStart, segEnd, segDelta));
        segStart = cp;
        segEnd = cp;
        segDelta = gid - cp;
      }
    }
    segments.add((segStart, segEnd, segDelta));
  }
  segments.add((0xFFFF, 0xFFFF, 1)); // sentinel

  final int segCount = segments.length;
  const int headerSize = 14;
  final int arraysSize = (segCount * 4 + 1) * 2;
  final int subtableLength = headerSize + arraysSize;
  const int cmapHeaderSize = 12;
  final Uint8List cmap = Uint8List(cmapHeaderSize + subtableLength);
  final ByteData cv = ByteData.sublistView(cmap);
  int pos = 0;
  cv.setUint16(pos, 0, Endian.big);
  pos += 2; // version
  cv.setUint16(pos, 1, Endian.big);
  pos += 2; // numTables
  cv.setUint16(pos, 3, Endian.big);
  pos += 2; // platformID
  cv.setUint16(pos, 1, Endian.big);
  pos += 2; // encodingID
  cv.setUint32(pos, cmapHeaderSize, Endian.big);
  pos += 4;
  cv.setUint16(pos, 4, Endian.big);
  pos += 2; // format
  cv.setUint16(pos, subtableLength, Endian.big);
  pos += 2;
  cv.setUint16(pos, 0, Endian.big);
  pos += 2; // language
  cv.setUint16(pos, segCount * 2, Endian.big);
  pos += 2;
  cv.setUint16(pos, 0, Endian.big);
  pos += 2;
  cv.setUint16(pos, 0, Endian.big);
  pos += 2;
  cv.setUint16(pos, 0, Endian.big);
  pos += 2;
  for (final (int, int, int) s in segments) {
    cv.setUint16(pos, s.$2, Endian.big);
    pos += 2;
  }
  cv.setUint16(pos, 0, Endian.big);
  pos += 2; // reservedPad
  for (final (int, int, int) s in segments) {
    cv.setUint16(pos, s.$1, Endian.big);
    pos += 2;
  }
  for (final (int, int, int) s in segments) {
    cv.setInt16(pos, s.$3, Endian.big);
    pos += 2;
  }
  for (int i = 0; i < segCount; i++) {
    cv.setUint16(pos, 0, Endian.big);
    pos += 2;
  }
  tables['cmap'] = cmap;

  // hmtx
  final Uint8List hmtx = Uint8List(numGlyphs * 4);
  final ByteData hmv = ByteData.sublistView(hmtx);
  for (int i = 0; i < numGlyphs; i++) {
    hmv.setUint16(i * 4, 500 + i * 100, Endian.big); // advance
    hmv.setInt16(i * 4 + 2, 0, Endian.big); // lsb
  }
  tables['hmtx'] = hmtx;

  return tables;
}

// Builds a font where glyph 2 is a composite referencing glyph 1 twice:
// component 0 at (0,0) and component 1 at (100,0).
Uint8List _buildFontWithCompositeGlyph() {
  final Uint8List simple = _simpleGlyphBytes; // 24 bytes

  // Composite glyph 2: two components, translation only
  final Uint8List composite = Uint8List.fromList(<int>[
    0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, // header
    0x00, 0x22, 0x00, 0x01, 0x00, 0x00, // comp0: MORE|XY, glyph=1, dx=0,dy=0
    0x00, 0x02, 0x00, 0x01, 0x64, 0x00, // comp1: XY, glyph=1, dx=100,dy=0
  ]);

  final Uint8List glyfData = Uint8List.fromList(<int>[...simple, ...composite]);

  // loca (short): [0, 0, 12, 23] → offsets: [0, 0, 24, 46]
  final Uint8List loca = Uint8List(8);
  final ByteData lv = ByteData.sublistView(loca);
  lv.setUint16(0, 0, Endian.big); // glyph 0 start
  lv.setUint16(2, 0, Endian.big); // glyph 1 start (glyph 0 empty)
  lv.setUint16(4, 12, Endian.big); // glyph 2 start (glyph 1 = 24 bytes)
  lv.setUint16(6, 23, Endian.big); // end (glyph 2 = 22 bytes → 24+22=46→/2=23)

  final Map<String, Uint8List> tables = _buildCommonTables(
    numGlyphs: 3,
    charMappings: <(int, int)>[(0x41, 1), (0x42, 2)],
  );
  tables['glyf'] = glyfData;
  tables['loca'] = loca;

  return _assembleFont(tables: tables, sfVersion: 0x00010000);
}

// Builds a font where glyph 2 is a composite of glyph 1 with scale a=0.5, d=0.5.
Uint8List _buildFontWithScaleComposite() {
  final Uint8List simple = _simpleGlyphBytes;

  // Composite glyph 2: one component, WE_HAVE_A_SCALE = 0.5 (F2Dot14: 0x2000)
  final Uint8List composite = Uint8List.fromList(<int>[
    0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x0A, 0x00, 0x01, 0x00, 0x00, // flags: WE_HAVE_A_SCALE|ARGS_ARE_XY
    0x20, 0x00, // scale = 0x2000 = 0.5 in F2Dot14
  ]);

  final Uint8List glyfData = Uint8List.fromList(<int>[...simple, ...composite]);

  final Uint8List loca = Uint8List(8);
  final ByteData lv = ByteData.sublistView(loca);
  lv.setUint16(0, 0, Endian.big);
  lv.setUint16(2, 0, Endian.big);
  lv.setUint16(4, 12, Endian.big);
  lv.setUint16(6, (24 + composite.length + 1) ~/ 2, Endian.big);

  final Map<String, Uint8List> tables = _buildCommonTables(
    numGlyphs: 3,
    charMappings: <(int, int)>[(0x41, 1), (0x42, 2)],
  );
  tables['glyf'] = glyfData;
  tables['loca'] = loca;

  return _assembleFont(tables: tables, sfVersion: 0x00010000);
}

// Builds a font where glyph 2 self-references itself (cycle detection test).
Uint8List _buildFontWithCyclicComposite() {
  final Uint8List simple = _simpleGlyphBytes;

  // Composite glyph 2: references itself (glyphIndex=2)
  final Uint8List composite = Uint8List.fromList(<int>[
    0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x02, 0x00, 0x02, 0x00, 0x00, // self-reference: glyphIndex=2
  ]);

  final Uint8List glyfData = Uint8List.fromList(<int>[...simple, ...composite]);

  final Uint8List loca = Uint8List(8);
  final ByteData lv = ByteData.sublistView(loca);
  lv.setUint16(0, 0, Endian.big);
  lv.setUint16(2, 0, Endian.big);
  lv.setUint16(4, 12, Endian.big);
  lv.setUint16(6, (24 + composite.length) ~/ 2, Endian.big);

  final Map<String, Uint8List> tables = _buildCommonTables(
    numGlyphs: 3,
    charMappings: <(int, int)>[(0x41, 1), (0x42, 2)],
  );
  tables['glyf'] = glyfData;
  tables['loca'] = loca;

  return _assembleFont(tables: tables, sfVersion: 0x00010000);
}

// Builds a font with an indirect cycle: glyph 1 (char 'A') → glyph 2 → glyph 1.
Uint8List _buildFontWithIndirectCyclicComposite() {
  // glyph 1 references glyph 2
  final Uint8List composite1 = Uint8List.fromList(<int>[
    0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x64, 0x00, 0x64,
    0x00, 0x02, 0x00, 0x02, 0x00, 0x00, // glyphIndex=2
  ]);
  // glyph 2 references glyph 1
  final Uint8List composite2 = Uint8List.fromList(<int>[
    0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x64, 0x00, 0x64,
    0x00, 0x02, 0x00, 0x01, 0x00, 0x00, // glyphIndex=1
  ]);

  final Uint8List glyfData = Uint8List.fromList(<int>[
    ...composite1,
    ...composite2,
  ]);

  // loca (short format): glyph 0 empty, glyph 1 = composite1, glyph 2 = composite2
  final Uint8List loca = Uint8List(8);
  final ByteData lv = ByteData.sublistView(loca);
  lv.setUint16(0, 0, Endian.big);
  lv.setUint16(2, 0, Endian.big);
  lv.setUint16(4, composite1.length ~/ 2, Endian.big);
  lv.setUint16(6, (composite1.length + composite2.length) ~/ 2, Endian.big);

  final Map<String, Uint8List> tables = _buildCommonTables(
    numGlyphs: 3,
    charMappings: <(int, int)>[(0x41, 1), (0x42, 2)],
  );
  tables['glyf'] = glyfData;
  tables['loca'] = loca;

  return _assembleFont(tables: tables, sfVersion: 0x00010000);
}

// Builds a font with 4 glyphs where glyph 3 is a composite referencing glyph 2,
// and glyph 2 is a composite referencing glyph 1 (nested composite).
Uint8List _buildFontWithNestedComposite() {
  final Uint8List simple = _simpleGlyphBytes;

  // glyph 2: composite referencing glyph 1
  final Uint8List composite2 = Uint8List.fromList(<int>[
    0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x02, 0x00, 0x01, 0x00, 0x00, // glyphIndex=1, dx=0,dy=0
  ]);

  // glyph 3: composite referencing glyph 2
  final Uint8List composite3 = Uint8List.fromList(<int>[
    0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x02, 0x00, 0x02, 0x00, 0x00, // glyphIndex=2, dx=0,dy=0
  ]);

  // Pad composite2 to even length
  final Uint8List comp2Padded = composite2.length % 2 == 0
      ? composite2
      : Uint8List.fromList(<int>[...composite2, 0]);
  final Uint8List glyfData = Uint8List.fromList(<int>[
    ...simple,
    ...comp2Padded,
    ...composite3,
  ]);

  // loca: 5 entries for 4 glyphs
  const int glyph2Start = 24;
  final int glyph3Start = glyph2Start + comp2Padded.length;
  final int glyph3End = glyph3Start + composite3.length;

  final Uint8List loca = Uint8List(10); // 5 * 2
  final ByteData lv = ByteData.sublistView(loca);
  lv.setUint16(0, 0, Endian.big); // glyph 0
  lv.setUint16(2, 0, Endian.big); // glyph 1 start
  lv.setUint16(4, glyph2Start ~/ 2, Endian.big); // glyph 2 start
  lv.setUint16(6, glyph3Start ~/ 2, Endian.big); // glyph 3 start
  lv.setUint16(8, (glyph3End + glyph3End % 2) ~/ 2, Endian.big); // end

  final Map<String, Uint8List> tables = _buildCommonTables(
    numGlyphs: 4,
    charMappings: <(int, int)>[(0x41, 1), (0x42, 2), (0x43, 3)],
  );
  tables['glyf'] = glyfData;
  tables['loca'] = loca;

  return _assembleFont(tables: tables, sfVersion: 0x00010000);
}

// Returns the raw bytes for a composite glyph header + [componentCount] components,
// each pointing to [targetGlyph] with zero translation. The last component omits the
// MORE_COMPONENTS flag. Result length is always even (padded if necessary).
List<int> _buildCompositeGlyphBytes(int targetGlyph, int componentCount) {
  final List<int> bytes = <int>[
    0xFF, 0xFF, // numberOfContours = -1 (composite)
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, // bounding box zeros
  ];
  for (int i = 0; i < componentCount; i++) {
    final bool hasMore = i < componentCount - 1;
    // 0x0022 = MORE_COMPONENTS | ARGS_ARE_XY_VALUES; 0x0002 = ARGS_ARE_XY_VALUES only
    final int flags = hasMore ? 0x0022 : 0x0002;
    bytes.addAll(<int>[
      (flags >> 8) & 0xFF, flags & 0xFF,
      (targetGlyph >> 8) & 0xFF, targetGlyph & 0xFF,
      0x00, 0x00, // dx=0, dy=0 (int8 each)
    ]);
  }
  if (bytes.length % 2 != 0) bytes.add(0);
  return bytes;
}

// Builds a font whose 'A' glyph (glyph 4) would expand to > maxCompositeOutputCommands
// (65535) PathCommands via 3 nesting levels:
//   glyph 1 (simple)    →   4 commands
//   glyph 2 (×64 glyph 1) → 256 commands
//   glyph 3 (×64 glyph 2) → 16 384 commands
//   glyph 4 (×4  glyph 3) → guard fires on 4th component: 49152+16384=65536 > 65535
Uint8List _buildFontWithExplosiveComposite() {
  final Uint8List simple = _simpleGlyphBytes; // 24 bytes, 4 commands

  final Uint8List glyph2 = Uint8List.fromList(_buildCompositeGlyphBytes(1, 64));
  final Uint8List glyph3 = Uint8List.fromList(_buildCompositeGlyphBytes(2, 64));
  final Uint8List glyph4 = Uint8List.fromList(_buildCompositeGlyphBytes(3, 4));

  final Uint8List glyfData = Uint8List.fromList(<int>[
    ...simple,
    ...glyph2,
    ...glyph3,
    ...glyph4,
  ]);

  // loca (short format): 6 uint16 entries for 5 glyphs (glyph 0 is empty)
  final Uint8List loca = Uint8List(12);
  final ByteData lv = ByteData.sublistView(loca);
  lv.setUint16(0, 0, Endian.big);
  lv.setUint16(2, 0, Endian.big);
  lv.setUint16(4, simple.length ~/ 2, Endian.big);
  lv.setUint16(6, (simple.length + glyph2.length) ~/ 2, Endian.big);
  lv.setUint16(
    8,
    (simple.length + glyph2.length + glyph3.length) ~/ 2,
    Endian.big,
  );
  lv.setUint16(10, glyfData.length ~/ 2, Endian.big);

  final Map<String, Uint8List> tables = _buildCommonTables(
    numGlyphs: 5,
    charMappings: <(int, int)>[(0x41, 4)], // 'A' → glyph 4
  );
  tables['glyf'] = glyfData;
  tables['loca'] = loca;

  return _assembleFont(tables: tables, sfVersion: 0x00010000);
}

// Builds a font with neither glyf nor CFF  table.
Uint8List _buildFontWithNoOutlines() {
  final Uint8List head = Uint8List(54);
  ByteData.sublistView(head)
    ..setUint32(12, 0x5F0F3CF5, Endian.big)
    ..setUint16(18, 1000, Endian.big);
  final Uint8List hhea = Uint8List(36);
  ByteData.sublistView(hhea).setUint16(34, 1, Endian.big);
  final Uint8List maxp = Uint8List(6);
  final ByteData maxpView = ByteData.sublistView(maxp);
  maxpView.setUint32(0, 0x00005000, Endian.big);
  maxpView.setUint16(4, 1, Endian.big);
  // minimal cmap: platform=0 encoding=0 subtableOffset=12, format4 sentinel-only
  final Uint8List cmap = Uint8List.fromList(<int>[
    0x00, 0x00, // version
    0x00, 0x01, // numTables
    0x00, 0x00, // platformID = 0
    0x00, 0x00, // encodingID = 0
    0x00, 0x00, 0x00, 0x0C, // subtableOffset = 12
    0x00, 0x04, // format = 4
    0x00, 0x18, // length = 24
    0x00, 0x00, // language
    0x00, 0x02, // segCountX2 = 2 (1 sentinel segment)
    0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, // searchRange, entrySelector, rangeShift
    0xFF, 0xFF, // endCode[0] = sentinel
    0x00, 0x00, // reservedPad
    0xFF, 0xFF, // startCode[0] = sentinel
    0x00, 0x01, // idDelta[0]
    0x00, 0x00, // idRangeOffset[0]
  ]);
  final Uint8List hmtx = Uint8List(4);
  ByteData.sublistView(hmtx).setUint16(0, 500, Endian.big);

  final Map<String, Uint8List> tableData = <String, Uint8List>{
    'head': head,
    'hhea': hhea,
    'maxp': maxp,
    'cmap': cmap,
    'hmtx': hmtx,
  };
  final List<String> tableNames = <String>[
    'cmap',
    'head',
    'hhea',
    'hmtx',
    'maxp',
  ];
  final int numTables = tableNames.length;
  final int dirOffset = 12 + numTables * 16;
  final Map<String, int> tableOffsets = <String, int>{};
  int currentOffset = dirOffset;
  for (final String name in tableNames) {
    tableOffsets[name] = currentOffset;
    currentOffset += tableData[name]!.length;
    if (currentOffset % 4 != 0) currentOffset += 4 - (currentOffset % 4);
  }
  final Uint8List font = Uint8List(currentOffset);
  final ByteData fontView = ByteData.sublistView(font);
  fontView.setUint32(0, 0x00010000, Endian.big);
  fontView.setUint16(4, numTables, Endian.big);
  int dirPos = 12;
  for (final String name in tableNames) {
    final List<int> nb = name.codeUnits;
    font[dirPos] = nb[0];
    font[dirPos + 1] = nb[1];
    font[dirPos + 2] = nb[2];
    font[dirPos + 3] = nb[3];
    fontView.setUint32(dirPos + 4, 0, Endian.big);
    fontView.setUint32(dirPos + 8, tableOffsets[name]!, Endian.big);
    fontView.setUint32(dirPos + 12, tableData[name]!.length, Endian.big);
    dirPos += 16;
  }
  for (final String name in tableNames) {
    final int offset = tableOffsets[name]!;
    font.setRange(offset, offset + tableData[name]!.length, tableData[name]!);
  }
  return font;
}

/// Builds a minimal GSUB table binary with a single 'liga' lookup.
///
/// Maps [firstGlyph] + [components] → [ligGlyph].
/// The returned bytes start at offset 0 (suitable for embedding in a font table).
Uint8List _buildGsubBytes({
  required int firstGlyph,
  required List<int> components,
  required int ligGlyph,
}) {
  // Sizes (bottom-up):
  // Ligature record: ligGlyph(2) + componentCount(2) + components(2*n)
  final int ligRecSize = 4 + components.length * 2;
  // LigatureSet: count(2) + offset(2) + ligRec
  final int ligSetSize = 4 + ligRecSize;
  // Coverage Format 1 for 1 glyph: format(2) + count(2) + glyph(2) = 6
  const int coverageSize = 6;
  // Subtable Format 1: substFormat(2) + coverageOffset(2) + ligSetCount(2)
  //                    + 1 offset(2) + coverage + ligSet
  const int subtableHeaderSize = 8; // 6-byte header + 2-byte offset array
  final int subtableSize = subtableHeaderSize + coverageSize + ligSetSize;
  // LookupTable: type(2) + flag(2) + count(2) + offset(2) = 8
  const int lookupSize = 8;
  // LookupList: count(2) + offset(2) = 4
  const int lookupListSize = 4;
  // FeatureTable: params(2) + count(2) + index(2) = 6
  const int featureTableSize = 6;
  // FeatureList: count(2) + tag(4) + offset(2) = 8
  const int featureListSize = 8;
  // ScriptList (empty): count(2) = 2
  const int scriptListSize = 2;
  // Header: majorVer(2) + minorVer(2) + scriptListOff(2) + featureListOff(2) + lookupListOff(2) = 10
  const int headerSize = 10;

  const int scriptListAbs = headerSize;
  const int featureListAbs = scriptListAbs + scriptListSize;
  const int featureTableAbs = featureListAbs + featureListSize;
  const int lookupListAbs = featureTableAbs + featureTableSize;
  const int lookupTableAbs = lookupListAbs + lookupListSize;
  const int subtableAbs = lookupTableAbs + lookupSize;
  const int coverageAbs = subtableAbs + subtableHeaderSize;
  const int ligSetAbs = coverageAbs + coverageSize;
  const int ligRecAbs = ligSetAbs + 4; // after count(2) + offset(2)
  final int totalSize = subtableAbs + subtableSize;

  final Uint8List bytes = Uint8List(totalSize);
  final ByteData v = ByteData.sublistView(bytes);

  // Header
  v.setUint16(0, 1, Endian.big); // majorVersion
  v.setUint16(2, 0, Endian.big); // minorVersion
  v.setUint16(4, scriptListAbs, Endian.big);
  v.setUint16(6, featureListAbs, Endian.big);
  v.setUint16(8, lookupListAbs, Endian.big);

  // ScriptList: 0 scripts
  v.setUint16(scriptListAbs, 0, Endian.big);

  // FeatureList: 1 feature 'liga'
  v.setUint16(featureListAbs, 1, Endian.big);
  bytes[featureListAbs + 2] = 0x6c;
  bytes[featureListAbs + 3] = 0x69;
  bytes[featureListAbs + 4] = 0x67;
  bytes[featureListAbs + 5] = 0x61; // 'liga'
  v.setUint16(featureListAbs + 6, featureTableAbs - featureListAbs, Endian.big);

  // FeatureTable: lookupIndex = 0
  v.setUint16(featureTableAbs, 0, Endian.big); // featureParams
  v.setUint16(featureTableAbs + 2, 1, Endian.big); // lookupIndexCount = 1
  v.setUint16(featureTableAbs + 4, 0, Endian.big); // lookupIndex = 0

  // LookupList: 1 lookup
  v.setUint16(lookupListAbs, 1, Endian.big);
  v.setUint16(lookupListAbs + 2, lookupTableAbs - lookupListAbs, Endian.big);

  // LookupTable: type=4, flag=0, subtableCount=1
  v.setUint16(lookupTableAbs, 4, Endian.big); // type
  v.setUint16(lookupTableAbs + 2, 0, Endian.big); // flag
  v.setUint16(lookupTableAbs + 4, 1, Endian.big); // count
  v.setUint16(lookupTableAbs + 6, subtableAbs - lookupTableAbs, Endian.big);

  // Subtable Format 1: substFormat + coverageOffset + ligSetCount + ligSetOffset
  v.setUint16(subtableAbs, 1, Endian.big); // substFormat
  v.setUint16(
    subtableAbs + 2,
    coverageAbs - subtableAbs,
    Endian.big,
  ); // coverageOffset
  v.setUint16(subtableAbs + 4, 1, Endian.big); // ligSetCount = 1
  v.setUint16(
    subtableAbs + 6,
    ligSetAbs - subtableAbs,
    Endian.big,
  ); // LigatureSet[0] offset

  // Coverage Format 1: [firstGlyph]
  v.setUint16(coverageAbs, 1, Endian.big); // format = 1
  v.setUint16(coverageAbs + 2, 1, Endian.big); // count = 1
  v.setUint16(coverageAbs + 4, firstGlyph, Endian.big);

  // LigatureSet: count=1 + offset to Ligature record
  v.setUint16(ligSetAbs, 1, Endian.big); // ligCount = 1
  v.setUint16(
    ligSetAbs + 2,
    ligRecAbs - ligSetAbs,
    Endian.big,
  ); // ligRecordOffset

  // Ligature record: ligGlyph + componentCount + components
  v.setUint16(ligRecAbs, ligGlyph, Endian.big);
  v.setUint16(
    ligRecAbs + 2,
    components.length + 1,
    Endian.big,
  ); // includes firstGlyph
  for (int i = 0; i < components.length; i++) {
    v.setUint16(ligRecAbs + 4 + i * 2, components[i], Endian.big);
  }

  return bytes;
}

/// Builds a TrueType font with 4 glyphs and a GSUB liga rule: glyphs 1+2 → glyph 3.
///
/// cmap: U+0066 ('f') → 1, U+0069 ('i') → 2.
/// Glyphs 1–3 are simple triangles (same shape, different paths to distinguish).
/// Glyph 0 is notdef (empty).
Uint8List _buildFontWithLigature() {
  // Build 4 identical simple glyphs (all triangles), each 24 bytes (padded).
  final Uint8List glyphBlock = Uint8List.fromList(
    List<List<int>>.generate(
      4,
      (_) => _simpleGlyphBytes.toList(),
    ).expand((List<int> x) => x).toList(),
  );
  assert(glyphBlock.length == 96); // 4 * 24

  // loca (short format, 5 entries for 4 glyphs)
  // glyphs 0-3 are each 24 bytes → stored as 24/2=12 per entry
  final Uint8List loca = Uint8List(10);
  final ByteData lv = ByteData.sublistView(loca);
  lv.setUint16(0, 0, Endian.big); // glyph 0 start: byte 0 / 2
  lv.setUint16(
    2,
    0,
    Endian.big,
  ); // glyph 1 start: byte 0 (glyph 0 empty: loca[0]==loca[1])
  lv.setUint16(4, 12, Endian.big); // glyph 2 start: byte 24 / 2
  lv.setUint16(6, 24, Endian.big); // glyph 3 start: byte 48 / 2
  lv.setUint16(8, 36, Endian.big); // end: byte 72 / 2

  final Map<String, Uint8List> tables = _buildCommonTables(
    numGlyphs: 4,
    charMappings: <(int, int)>[(0x66, 1), (0x69, 2)], // 'f'→1, 'i'→2
  );
  tables['glyf'] = glyphBlock;
  tables['loca'] = loca;
  tables['GSUB'] = _buildGsubBytes(
    firstGlyph: 1,
    components: <int>[2],
    ligGlyph: 3,
  );

  return _assembleFont(tables: tables, sfVersion: 0x00010000);
}

/// Builds a GSUB binary for firstGlyph=1 with [ligCount] total rules.
///
/// Rule 0 is a real 'fi' ligature: components=[2], ligGlyph=3.
/// Rules 1..[ligCount-1] are padding: components=[], ligGlyph=999.
/// All padding rules share a single LigatureRecord, keeping binary size ~20 KB
/// for 10001 rules. Used to verify the [maxLigaRules] guard fires before the
/// totalRules counter reaches 10001.
Uint8List _buildGsubBytesWithFiLigatureAndPadding({required int ligCount}) {
  // Fixed header/list structure (same as _buildGsubBytes)
  const int headerSize = 10;
  const int scriptListSize = 2;
  const int featureListSize = 8;
  const int featureTableSize = 6;
  const int lookupListSize = 4;
  const int lookupTableSize = 8;
  const int subtableHeaderSize =
      8; // format(2)+covOff(2)+ligSetCount(2)+ligSetOff(2)
  const int coverageSize = 6; // Format 1: format(2)+count(2)+glyph(2)
  // LigatureSet: count(2) + ligCount×offset(2) + realRec(6) + sharedPadRec(4)
  final int ligSetSize = 2 + ligCount * 2 + 6 + 4;

  const int scriptListAbs = headerSize;
  const int featureListAbs = scriptListAbs + scriptListSize;
  const int featureTableAbs = featureListAbs + featureListSize;
  const int lookupListAbs = featureTableAbs + featureTableSize;
  const int lookupTableAbs = lookupListAbs + lookupListSize;
  const int subtableAbs = lookupTableAbs + lookupTableSize;
  const int coverageAbs = subtableAbs + subtableHeaderSize;
  const int ligSetAbs = coverageAbs + coverageSize;
  final int totalSize = ligSetAbs + ligSetSize;

  // Offsets within LigatureSet (relative to ligSetAbs):
  // [0..1] count
  // [2..2+ligCount*2-1] offsets
  // [2+ligCount*2..] realRec then sharedPadRec
  final int realRecRelOff = 2 + ligCount * 2;
  final int padRecRelOff =
      realRecRelOff + 6; // realRec is 6 bytes (ligGlyph+compCount+component)

  final Uint8List bytes = Uint8List(totalSize);
  final ByteData v = ByteData.sublistView(bytes);

  // GSUB header
  v.setUint16(0, 1, Endian.big);
  v.setUint16(2, 0, Endian.big);
  v.setUint16(4, scriptListAbs, Endian.big);
  v.setUint16(6, featureListAbs, Endian.big);
  v.setUint16(8, lookupListAbs, Endian.big);
  // ScriptList
  v.setUint16(scriptListAbs, 0, Endian.big);
  // FeatureList: 'liga'
  v.setUint16(featureListAbs, 1, Endian.big);
  bytes[featureListAbs + 2] = 0x6c;
  bytes[featureListAbs + 3] = 0x69;
  bytes[featureListAbs + 4] = 0x67;
  bytes[featureListAbs + 5] = 0x61;
  v.setUint16(featureListAbs + 6, featureTableAbs - featureListAbs, Endian.big);
  // FeatureTable
  v.setUint16(featureTableAbs, 0, Endian.big);
  v.setUint16(featureTableAbs + 2, 1, Endian.big);
  v.setUint16(featureTableAbs + 4, 0, Endian.big);
  // LookupList
  v.setUint16(lookupListAbs, 1, Endian.big);
  v.setUint16(lookupListAbs + 2, lookupTableAbs - lookupListAbs, Endian.big);
  // LookupTable: type=4
  v.setUint16(lookupTableAbs, 4, Endian.big);
  v.setUint16(lookupTableAbs + 2, 0, Endian.big);
  v.setUint16(lookupTableAbs + 4, 1, Endian.big);
  v.setUint16(lookupTableAbs + 6, subtableAbs - lookupTableAbs, Endian.big);
  // LigatureSubst Format 1
  v.setUint16(subtableAbs, 1, Endian.big);
  v.setUint16(subtableAbs + 2, coverageAbs - subtableAbs, Endian.big);
  v.setUint16(subtableAbs + 4, 1, Endian.big); // ligSetCount = 1
  v.setUint16(subtableAbs + 6, ligSetAbs - subtableAbs, Endian.big);
  // Coverage Format 1: glyph 1 ('f')
  v.setUint16(coverageAbs, 1, Endian.big);
  v.setUint16(coverageAbs + 2, 1, Endian.big);
  v.setUint16(coverageAbs + 4, 1, Endian.big);
  // LigatureSet: count + offsets
  v.setUint16(ligSetAbs, ligCount, Endian.big);
  // Rule 0 → realRec (the actual 'fi' ligature)
  v.setUint16(ligSetAbs + 2, realRecRelOff, Endian.big);
  // Rules 1..ligCount-1 → sharedPadRec
  for (int i = 1; i < ligCount; i++) {
    v.setUint16(ligSetAbs + 2 + i * 2, padRecRelOff, Endian.big);
  }
  // Real LigatureRecord: ligGlyph=3, compCount=2, component=2
  v.setUint16(ligSetAbs + realRecRelOff, 3, Endian.big); // ligGlyph
  v.setUint16(ligSetAbs + realRecRelOff + 2, 2, Endian.big); // compCount
  v.setUint16(ligSetAbs + realRecRelOff + 4, 2, Endian.big); // component[0]
  // Shared padding LigatureRecord: ligGlyph=999, compCount=1 (0 extra components)
  v.setUint16(ligSetAbs + padRecRelOff, 999, Endian.big);
  v.setUint16(ligSetAbs + padRecRelOff + 2, 1, Endian.big);

  return bytes;
}

/// Builds a 4-glyph font (0=notdef, 1='f', 2='i', 3=ligature) with a GSUB
/// table that has [ligCount] total rules for firstGlyph=1.
///
/// The first rule is the real 'f'+'i'→glyph-3 ligature. The remaining
/// [ligCount-1] rules are padding that push the cumulative totalRules count
/// above [ResourceLimits.maxLigaRules] (10000). With the guard in place,
/// [parseGsub] throws and GSUB is silently disabled.
Uint8List _buildFontWithManyGsubRules({required int ligCount}) {
  final Uint8List glyphBlock = Uint8List.fromList(
    List<List<int>>.generate(
      4,
      (_) => _simpleGlyphBytes.toList(),
    ).expand((List<int> x) => x).toList(),
  );
  final Uint8List loca = Uint8List(10); // 5 entries for 4 glyphs
  final ByteData lv = ByteData.sublistView(loca);
  lv.setUint16(0, 0, Endian.big);
  lv.setUint16(2, 0, Endian.big);
  lv.setUint16(4, _simpleGlyphBytes.length ~/ 2, Endian.big);
  lv.setUint16(6, (_simpleGlyphBytes.length * 2) ~/ 2, Endian.big);
  lv.setUint16(8, (_simpleGlyphBytes.length * 3) ~/ 2, Endian.big);
  final Map<String, Uint8List> tables = _buildCommonTables(
    numGlyphs: 4,
    charMappings: <(int, int)>[(0x66, 1), (0x69, 2)], // 'f'→1, 'i'→2
  );
  tables['glyf'] = glyphBlock;
  tables['loca'] = loca;
  tables['GSUB'] = _buildGsubBytesWithFiLigatureAndPadding(ligCount: ligCount);
  return _assembleFont(tables: tables, sfVersion: 0x00010000);
}

/// Builds raw kern table bytes for a format 0 subtable with [pairs].
Uint8List _buildKernTableBytes(List<(int left, int right, int value)> pairs) {
  final int subtableLength = 6 + 8 + pairs.length * 6;
  final Uint8List bytes = Uint8List(4 + subtableLength);
  final ByteData v = ByteData.sublistView(bytes);
  int pos = 0;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, 1, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, subtableLength, Endian.big);
  pos += 2;
  v.setUint16(pos, 0x0001, Endian.big);
  pos += 2;
  v.setUint16(pos, pairs.length, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  for (final (int, int, int) p in pairs) {
    v.setUint16(pos, p.$1, Endian.big);
    pos += 2;
    v.setUint16(pos, p.$2, Endian.big);
    pos += 2;
    v.setInt16(pos, p.$3, Endian.big);
    pos += 2;
  }
  return bytes;
}

/// Builds a minimal GPOS table with a single PairPosFormat1 lookup for kern pairs.
///
/// [pairs] contains (leftGlyphId, rightGlyphId, xAdvance) tuples.
Uint8List _buildGposTableBytes(List<(int left, int right, int xAdv)> pairs) {
  // Group pairs by left glyph (sorted for Coverage).
  final Map<int, List<(int, int)>> byLeft = <int, List<(int, int)>>{};
  for (final (int, int, int) p in pairs) {
    byLeft.putIfAbsent(p.$1, () => <(int, int)>[]).add((p.$2, p.$3));
  }
  final List<int> leftGlyphs = byLeft.keys.toList()..sort();

  // Build Format1 subtable.
  final int headerSize = 10 + leftGlyphs.length * 2;
  final int coverageRelOff = headerSize;
  final int coverageSize = 4 + leftGlyphs.length * 2;
  int pairSetBase = headerSize + coverageSize;
  final List<int> pairSetRelOffsets = <int>[];
  for (final int lg in leftGlyphs) {
    pairSetRelOffsets.add(pairSetBase);
    pairSetBase += 2 + byLeft[lg]!.length * 4;
  }
  final int subtableSize = pairSetBase;
  final Uint8List subtable = Uint8List(subtableSize);
  final ByteData sv = ByteData.sublistView(subtable);
  int pos = 0;
  sv.setUint16(pos, 1, Endian.big);
  pos += 2;
  sv.setUint16(pos, coverageRelOff, Endian.big);
  pos += 2;
  sv.setUint16(pos, 0x0004, Endian.big);
  pos += 2;
  sv.setUint16(pos, 0, Endian.big);
  pos += 2;
  sv.setUint16(pos, leftGlyphs.length, Endian.big);
  pos += 2;
  for (final int off in pairSetRelOffsets) {
    sv.setUint16(pos, off, Endian.big);
    pos += 2;
  }
  sv.setUint16(pos, 1, Endian.big);
  pos += 2;
  sv.setUint16(pos, leftGlyphs.length, Endian.big);
  pos += 2;
  for (final int g in leftGlyphs) {
    sv.setUint16(pos, g, Endian.big);
    pos += 2;
  }
  for (final int lg in leftGlyphs) {
    final List<(int, int)> rp = byLeft[lg]!;
    sv.setUint16(pos, rp.length, Endian.big);
    pos += 2;
    for (final (int r, int x) in rp) {
      sv.setUint16(pos, r, Endian.big);
      pos += 2;
      sv.setInt16(pos, x, Endian.big);
      pos += 2;
    }
  }

  // Wrap subtable in GPOS structure.
  const int scriptListOff = 10;
  const int featureListOff = 12;
  const int featureDataOff = 20;
  const int lookupListOff = 26;
  const int lookupOff = 30;
  const int subtableOff = 38;
  final int totalSize = subtableOff + subtableSize;
  final Uint8List bytes = Uint8List(totalSize);
  final ByteData v = ByteData.sublistView(bytes);
  v.setUint16(0, 1, Endian.big);
  v.setUint16(2, 0, Endian.big);
  v.setUint16(4, scriptListOff, Endian.big);
  v.setUint16(6, featureListOff, Endian.big);
  v.setUint16(8, lookupListOff, Endian.big);
  v.setUint16(scriptListOff, 0, Endian.big);
  v.setUint16(featureListOff, 1, Endian.big);
  bytes[featureListOff + 2] = 0x6B;
  bytes[featureListOff + 3] = 0x65;
  bytes[featureListOff + 4] = 0x72;
  bytes[featureListOff + 5] = 0x6E; // 'kern'
  v.setUint16(featureListOff + 6, featureDataOff - featureListOff, Endian.big);
  v.setUint16(featureDataOff, 0, Endian.big);
  v.setUint16(featureDataOff + 2, 1, Endian.big);
  v.setUint16(featureDataOff + 4, 0, Endian.big);
  v.setUint16(lookupListOff, 1, Endian.big);
  v.setUint16(lookupListOff + 2, lookupOff - lookupListOff, Endian.big);
  v.setUint16(lookupOff, 2, Endian.big);
  v.setUint16(lookupOff + 2, 0, Endian.big);
  v.setUint16(lookupOff + 4, 1, Endian.big);
  v.setUint16(lookupOff + 6, subtableOff - lookupOff, Endian.big);
  bytes.setRange(subtableOff, subtableOff + subtableSize, subtable);
  return bytes;
}

/// Builds a 3-glyph TrueType font ('A'→1, 'V'→2) with a GPOS kern table.
/// unitsPerEm=1000; advance widths: g0=500, g1=600, g2=700.
Uint8List _buildFontWithGpos(List<(int left, int right, int xAdv)> gposPairs) {
  final Map<String, Uint8List> tables = _buildCommonTables(
    numGlyphs: 3,
    charMappings: <(int, int)>[(0x41, 1), (0x56, 2)], // 'A'→1, 'V'→2
  );
  final Uint8List glyfData = Uint8List.fromList(<int>[
    ..._simpleGlyphBytes,
    ..._simpleGlyphBytes,
  ]);
  tables['glyf'] = glyfData;
  final Uint8List loca = Uint8List(8);
  final ByteData lv = ByteData.sublistView(loca);
  lv.setUint16(0, 0, Endian.big);
  lv.setUint16(2, 0, Endian.big);
  lv.setUint16(4, _simpleGlyphBytes.length ~/ 2, Endian.big);
  lv.setUint16(6, _simpleGlyphBytes.length, Endian.big);
  tables['loca'] = loca;
  tables['GPOS'] = _buildGposTableBytes(gposPairs);
  return _assembleFont(tables: tables, sfVersion: 0x00010000);
}

/// Builds a 3-glyph font with both a kern table and a GPOS table.
Uint8List _buildFontWithKernAndGpos({
  required List<(int left, int right, int xAdv)> kernPairs,
  required List<(int left, int right, int xAdv)> gposPairs,
}) {
  final Map<String, Uint8List> tables = _buildCommonTables(
    numGlyphs: 3,
    charMappings: <(int, int)>[(0x41, 1), (0x56, 2)],
  );
  final Uint8List glyfData = Uint8List.fromList(<int>[
    ..._simpleGlyphBytes,
    ..._simpleGlyphBytes,
  ]);
  tables['glyf'] = glyfData;
  final Uint8List loca = Uint8List(8);
  final ByteData lv = ByteData.sublistView(loca);
  lv.setUint16(0, 0, Endian.big);
  lv.setUint16(2, 0, Endian.big);
  lv.setUint16(4, _simpleGlyphBytes.length ~/ 2, Endian.big);
  lv.setUint16(6, _simpleGlyphBytes.length, Endian.big);
  tables['loca'] = loca;
  tables['kern'] = _buildKernTableBytes(
    kernPairs.map(((int, int, int) p) => (p.$1, p.$2, p.$3)).toList(),
  );
  tables['GPOS'] = _buildGposTableBytes(gposPairs);
  return _assembleFont(tables: tables, sfVersion: 0x00010000);
}

/// Builds a 2-glyph font (glyph 0 = notdef, glyph 1 = 'A') with a kern table.
/// unitsPerEm=1000, glyph 1 advance=600.
Uint8List _buildFontWithKern(List<(int left, int right, int value)> kernPairs) {
  final Map<String, Uint8List> tables = _buildCommonTables(
    numGlyphs: 2,
    charMappings: <(int, int)>[(0x41, 1)],
  );
  tables['glyf'] = _simpleGlyphBytes;
  final Uint8List loca = Uint8List(6);
  final ByteData lv = ByteData.sublistView(loca);
  lv.setUint16(0, 0, Endian.big);
  lv.setUint16(2, 0, Endian.big);
  lv.setUint16(4, _simpleGlyphBytes.length ~/ 2, Endian.big);
  tables['loca'] = loca;
  tables['kern'] = _buildKernTableBytes(kernPairs);
  return _assembleFont(tables: tables, sfVersion: 0x00010000);
}

/// Builds a font whose kern table is truncated to [truncateToBytes] bytes,
/// causing [parseKern] to throw when it tries to read the nTables field.
Uint8List _buildFontWithCorruptKern({int truncateToBytes = 3}) {
  final Map<String, Uint8List> tables = _buildCommonTables(
    numGlyphs: 2,
    charMappings: <(int, int)>[(0x41, 1)],
  );
  tables['glyf'] = _simpleGlyphBytes;
  final Uint8List loca = Uint8List(6);
  final ByteData lv = ByteData.sublistView(loca);
  lv.setUint16(0, 0, Endian.big);
  lv.setUint16(2, 0, Endian.big);
  lv.setUint16(4, _simpleGlyphBytes.length ~/ 2, Endian.big);
  tables['loca'] = loca;
  tables['kern'] = Uint8List(truncateToBytes); // too short to parse
  return _assembleFont(tables: tables, sfVersion: 0x00010000);
}

// Returns a copy of _buildMinimalFont() with the named table's declared directory
// length overwritten to [newLength]. The actual table bytes are unchanged.
Uint8List _buildFontWithModifiedTableLength(String tag, int newLength) {
  final Uint8List original = _buildMinimalFont();
  final Uint8List modified = Uint8List.fromList(original);
  final ByteData view = ByteData.sublistView(modified);
  final int numTables = view.getUint16(4, Endian.big);
  int dirPos = 12;
  for (int i = 0; i < numTables; i++) {
    final String name = String.fromCharCodes(
      modified.sublist(dirPos, dirPos + 4),
    );
    if (name == tag) {
      view.setUint32(dirPos + 12, newLength, Endian.big);
      return modified;
    }
    dirPos += 16;
  }
  throw ArgumentError('Table "$tag" not found in font');
}

void main() {
  group('Font.parse', () {
    test('parses valid font bytes without throwing', () {
      final Uint8List bytes = _buildMinimalFont();
      expect(() => Font.parse(bytes), returnsNormally);
    });

    test('throws FontParseException for too-short bytes', () {
      final Uint8List bytes = Uint8List.fromList(<int>[0x00, 0x00]);
      expect(() => Font.parse(bytes), throwsA(isA<FontParseException>()));
    });

    test('parses valid OTF/CFF font bytes without throwing', () {
      final Uint8List bytes = _buildMinimalOtfFont();
      expect(() => Font.parse(bytes), returnsNormally);
    });

    test(
      'throws FontParseException when neither glyf nor CFF  table is present',
      () {
        final Uint8List bytes = _buildFontWithNoOutlines();
        expect(() => Font.parse(bytes), throwsA(isA<FontParseException>()));
      },
    );

    // head table declared shorter than the 54 bytes parseHead needs.
    // With the global reader the parse succeeds; with a scoped slice it must fail.
    test(
      'head table with declared length shorter than required throws FontParseException',
      () {
        final Uint8List font = _buildFontWithModifiedTableLength('head', 10);
        expect(() => Font.parse(font), throwsA(isA<FontParseException>()));
      },
    );

    // cmap subtable offset == declared cmap length (12 = header only).
    // Current full-buffer check passes; table-scoped check must reject it.
    test(
      'cmap subtable offset at declared cmap boundary throws FontParseException',
      () {
        // In _buildMinimalFont the cmap header is 12 bytes and subtableOffset = 12.
        // Shrinking the declared length to 12 puts the subtable exactly at the boundary.
        final Uint8List font = _buildFontWithModifiedTableLength('cmap', 12);
        expect(() => Font.parse(font), throwsA(isA<FontParseException>()));
      },
    );

    // hmtx table declared too short throws FontParseException (not RangeError).
    test(
      'hmtx table with declared length shorter than required throws FontParseException',
      () {
        final Uint8List font = _buildFontWithModifiedTableLength('hmtx', 2);
        expect(() => Font.parse(font), throwsA(isA<FontParseException>()));
      },
    );
  });

  group('Font.generateGlyphPaths', () {
    late Font font;

    setUp(() {
      font = Font.parse(_buildMinimalFont(unitsPerEm: 1000));
    });

    test('empty string returns empty commands', () {
      final TextPathResult result = font.generateGlyphPaths('', fontSize: 24.0);
      expect(result.commands, isEmpty);
    });

    test("'A' returns non-empty commands starting with MoveTo", () {
      final TextPathResult result = font.generateGlyphPaths(
        'A',
        fontSize: 12.0,
      );
      expect(result.commands, isNotEmpty);
      expect(result.commands.first, isA<MoveTo>());
    });

    test('coordinates are scaled by fontSize / unitsPerEm', () {
      // When fontSize == unitsPerEm (both 1000), scale = 1.0
      final TextPathResult result = font.generateGlyphPaths(
        'A',
        fontSize: 1000.0,
      );
      final MoveTo moveTo = result.commands.first as MoveTo;
      // First point of glyph 1 has x=0 (delta=0), y=0 (delta=0)
      expect(moveTo.x, closeTo(0.0, 0.001));
      expect(moveTo.y, closeTo(0.0, 0.001));
    });

    test('two characters are laid out left to right', () {
      // 'A' then 'A' - second char should have larger x
      final TextPathResult result = font.generateGlyphPaths(
        'AA',
        fontSize: 24.0,
      );
      final List<MoveTo> moveTos = result.commands.whereType<MoveTo>().toList();
      expect(moveTos.length, greaterThanOrEqualTo(2));
      expect(moveTos[1].x, greaterThan(moveTos[0].x));
    });

    test('space character produces no path commands but advances cursor', () {
      // Space maps to notdef (glyph 0) which is empty in our test font
      final TextPathResult resultA = font.generateGlyphPaths(
        'A',
        fontSize: 24.0,
      );
      final TextPathResult resultSpace = font.generateGlyphPaths(
        ' ',
        fontSize: 24.0,
      );
      final TextPathResult resultSpaceA = font.generateGlyphPaths(
        ' A',
        fontSize: 24.0,
      );
      expect(resultSpace.commands, isEmpty);
      // First moveTo of " A" should have x > first moveTo of "A" (space advanced cursor)
      final MoveTo moveToA = resultA.commands.whereType<MoveTo>().first;
      final MoveTo moveToSpaceA = resultSpaceA.commands
          .whereType<MoveTo>()
          .first;
      expect(moveToSpaceA.x, greaterThan(moveToA.x));
    });

    test('TextPathResult carries correct font metrics', () {
      final TextPathResult result = font.generateGlyphPaths(
        'A',
        fontSize: 24.0,
      );
      expect(result.unitsPerEm, equals(1000.0));
      // ascender/descender are pixel-scaled: 800 * (24/1000) = 19.2, -200 * (24/1000) = -4.8
      expect(result.ascender, closeTo(19.2, 1e-9));
      expect(result.descender, closeTo(-4.8, 1e-9));
    });
  });

  group('Font composite glyph rendering', () {
    test('composite glyph produces non-empty path commands', () {
      final Font font = Font.parse(_buildFontWithCompositeGlyph());
      final TextPathResult result = font.generateGlyphPaths(
        'B',
        fontSize: 24.0,
      );
      expect(result.commands, isNotEmpty);
      expect(result.commands.first, isA<MoveTo>());
    });

    test('second component is offset by dx * scale', () {
      final Font font = Font.parse(_buildFontWithCompositeGlyph());
      // scale = fontSize/unitsPerEm = 1000/1000 = 1.0; dx=100 → x offset = 100
      final TextPathResult result = font.generateGlyphPaths(
        'B',
        fontSize: 1000.0,
      );
      final List<MoveTo> moveTos = result.commands.whereType<MoveTo>().toList();
      expect(moveTos.length, greaterThanOrEqualTo(2));
      // component 0: first point (0,0), component 1: first point (100,0)
      expect(moveTos[1].x - moveTos[0].x, closeTo(100.0, 0.001));
    });

    test('scale transform halves coordinates', () {
      final Font font = Font.parse(_buildFontWithScaleComposite());
      final TextPathResult result = font.generateGlyphPaths(
        'B',
        fontSize: 1000.0,
      );
      final List<LineTo> lineTos = result.commands.whereType<LineTo>().toList();
      // Without scale: glyph 1 second point is LineTo(100, 100)
      // With a=d=0.5: LineTo(50, 50)
      expect(lineTos.first.x, closeTo(50.0, 0.001));
      expect(lineTos.first.y, closeTo(50.0, 0.001));
    });

    test(
      'self-referencing composite throws FontParseException (cycle detection)',
      () {
        final Font font = Font.parse(_buildFontWithCyclicComposite());
        expect(
          () => font.generateGlyphPaths('B', fontSize: 24.0),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test('indirect cycle (A → B → A) throws FontParseException', () {
      final Font font = Font.parse(_buildFontWithIndirectCyclicComposite());
      expect(
        () => font.generateGlyphPaths('A', fontSize: 24.0),
        throwsA(isA<FontParseException>()),
      );
    });

    test(
      'nested composite (composite of composite) produces path commands',
      () {
        final Font font = Font.parse(_buildFontWithNestedComposite());
        final TextPathResult result = font.generateGlyphPaths(
          'C',
          fontSize: 24.0,
        );
        expect(result.commands, isNotEmpty);
      },
    );

    test(
      'composite expansion exceeding maxCompositeOutputCommands throws FontParseException',
      () {
        final Font font = Font.parse(_buildFontWithExplosiveComposite());
        expect(
          () => font.generateGlyphPaths('A', fontSize: 24.0),
          throwsA(isA<FontParseException>()),
        );
      },
    );
  });

  group('Font kerning', () {
    test('font without kern table parses without throwing', () {
      // _buildMinimalFont has no kern table
      expect(() => Font.parse(_buildMinimalFont()), returnsNormally);
    });

    test('kerning=true applies kern adjustment between glyph pair', () {
      // kern(1, 1) = -80, advance of glyph 1 = 600, unitsPerEm=1000 → scale=1.0
      // second 'A' starts at 600 + (-80) = 520
      final Font font = Font.parse(
        _buildFontWithKern(<(int, int, int)>[(1, 1, -80)]),
      );
      final TextPathResult result = font.generateGlyphPaths(
        'AA',
        fontSize: 1000.0,
      );
      final List<MoveTo> moveTos = result.commands.whereType<MoveTo>().toList();
      expect(moveTos.length, greaterThanOrEqualTo(2));
      expect(moveTos[1].x, closeTo(520.0, 0.001));
    });

    test('kerning=false skips kern adjustment', () {
      // Without kerning: second 'A' starts at advance width 600
      final Font font = Font.parse(
        _buildFontWithKern(<(int, int, int)>[(1, 1, -80)]),
      );
      final TextPathResult result = font.generateGlyphPaths(
        'AA',
        fontSize: 1000.0,
        kerning: false,
      );
      final List<MoveTo> moveTos = result.commands.whereType<MoveTo>().toList();
      expect(moveTos.length, greaterThanOrEqualTo(2));
      expect(moveTos[1].x, closeTo(600.0, 0.001));
    });

    test('single character returns normally with kerning=true', () {
      final Font font = Font.parse(
        _buildFontWithKern(<(int, int, int)>[(1, 1, -80)]),
      );
      expect(
        () => font.generateGlyphPaths('A', fontSize: 24.0),
        returnsNormally,
      );
    });

    test('pair without kern entry is unaffected', () {
      // kern only covers pair (1,1); 'AA' with no kern should give 600
      final Font font = Font.parse(
        _buildFontWithKern(<(int, int, int)>[(2, 2, -80)]),
      );
      final TextPathResult result = font.generateGlyphPaths(
        'AA',
        fontSize: 1000.0,
      );
      final List<MoveTo> moveTos = result.commands.whereType<MoveTo>().toList();
      expect(moveTos.length, greaterThanOrEqualTo(2));
      expect(moveTos[1].x, closeTo(600.0, 0.001));
    });

    test('corrupt kern table does not throw during Font.parse', () {
      expect(() => Font.parse(_buildFontWithCorruptKern()), returnsNormally);
    });

    test('corrupt kern table disables kerning (empty kerning map)', () {
      final Font font = Font.parse(_buildFontWithCorruptKern());
      // glyph 1 ('A') advance = 600; with no kerning second 'A' starts at 600.
      final TextPathResult result = font.generateGlyphPaths(
        'AA',
        fontSize: 1000.0,
      );
      final List<MoveTo> moveTos = result.commands.whereType<MoveTo>().toList();
      expect(moveTos.length, greaterThanOrEqualTo(2));
      expect(moveTos[1].x, closeTo(600.0, 0.001));
    });
  });

  group('Font ligature substitution', () {
    test('ligatures=true (default) applies fi ligature', () {
      // With GSUB: 'fi' → glyph 3 (single glyph path)
      // Without GSUB: 'fi' → glyph 1 + glyph 2 (two glyph paths)
      final Font font = Font.parse(_buildFontWithLigature());
      final TextPathResult resultLig = font.generateGlyphPaths(
        'fi',
        fontSize: 24.0,
      );
      final TextPathResult resultNoLig = font.generateGlyphPaths(
        'fi',
        fontSize: 24.0,
        ligatures: false,
      );
      // With ligature: only 1 glyph rendered → fewer ClosePath commands
      final int closeWithLig = resultLig.commands.whereType<ClosePath>().length;
      final int closeWithoutLig = resultNoLig.commands
          .whereType<ClosePath>()
          .length;
      expect(closeWithLig, lessThan(closeWithoutLig));
    });

    test('ligatures=false renders f and i as separate glyphs', () {
      final Font font = Font.parse(_buildFontWithLigature());
      final TextPathResult result = font.generateGlyphPaths(
        'fi',
        fontSize: 24.0,
        ligatures: false,
      );
      // Two glyphs → two ClosePath commands
      expect(result.commands.whereType<ClosePath>().length, equals(2));
    });

    test('ligatures=true renders fi as single ligature glyph', () {
      final Font font = Font.parse(_buildFontWithLigature());
      final TextPathResult result = font.generateGlyphPaths(
        'fi',
        fontSize: 24.0,
      );
      // One ligature glyph → one ClosePath
      expect(result.commands.whereType<ClosePath>().length, equals(1));
    });

    test('font without GSUB table: ligatures=true does not throw', () {
      final Font font = Font.parse(_buildMinimalFont());
      expect(
        () => font.generateGlyphPaths('A', fontSize: 24.0),
        returnsNormally,
      );
    });

    test(
      'font without GSUB table: generateGlyphPaths result is same with ligatures=true and false',
      () {
        final Font font = Font.parse(_buildMinimalFont());
        final TextPathResult withLig = font.generateGlyphPaths(
          'A',
          fontSize: 24.0,
        );
        final TextPathResult withoutLig = font.generateGlyphPaths(
          'A',
          fontSize: 24.0,
          ligatures: false,
        );
        expect(withLig.commands.length, equals(withoutLig.commands.length));
      },
    );

    test(
      'GSUB with more than maxLigaRules rules does not throw during Font.parse',
      () {
        // 10001 ligature rules > maxLigaRules (10000); GSUB is Non-Fatal so
        // Font.parse must succeed with ligatures silently disabled.
        expect(
          () => Font.parse(_buildFontWithManyGsubRules(ligCount: 10001)),
          returnsNormally,
        );
      },
    );

    test('GSUB with more than maxLigaRules rules disables the fi ligature', () {
      // Font has 4 glyphs, cmap: f→1, i→2.  GSUB has a valid fi→3 ligature
      // as rule 0, then 10000 padding rules (totalRules = 10001 > 10000).
      //
      // Without the maxLigaRules guard: parseGsub succeeds, the fi ligature
      // fires, 'fi' renders as glyph 3 → 1 ClosePath.
      // With the guard: parseGsub throws at rule 10001 (caught by
      // Font.parse's catch (_)), gsubTable = null, 'fi' renders as
      // two separate glyphs → 2 ClosePath.
      final Font font = Font.parse(
        _buildFontWithManyGsubRules(ligCount: 10001),
      );
      final TextPathResult result = font.generateGlyphPaths(
        'fi',
        fontSize: 24.0,
      );
      expect(result.commands.whereType<ClosePath>().length, equals(2));
    });
  });

  group('Font metric getters', () {
    test('unitsPerEm returns value from head table', () {
      final Font font = Font.parse(_buildMinimalFont(unitsPerEm: 2048));
      expect(font.unitsPerEm, equals(2048.0));
    });

    test('ascender returns value from hhea table', () {
      final Font font = Font.parse(_buildMinimalFont(ascender: 800));
      expect(font.ascender, equals(800.0));
    });

    test('descender returns value from hhea table', () {
      final Font font = Font.parse(_buildMinimalFont(descender: -200));
      expect(font.descender, equals(-200.0));
    });

    test('lineGap returns 0.0 for font with lineGap=0', () {
      final Font font = Font.parse(_buildMinimalFont());
      expect(font.lineGap, equals(0.0));
    });
  });

  group('Font.measureText', () {
    late Font font;

    setUp(() {
      font = Font.parse(_buildMinimalFont(unitsPerEm: 1000));
    });

    test('returns 0.0 for empty string', () {
      expect(font.measureText('', fontSize: 16.0).width, equals(0.0));
    });

    test('returns positive value for non-empty ASCII text', () {
      expect(font.measureText('A', fontSize: 16.0).width, greaterThan(0.0));
    });

    test(
      'kerning=false returns wider value than kerning=true for a kern-pair string',
      () {
        final Font kernFont = Font.parse(
          _buildFontWithKern(<(int, int, int)>[(1, 1, -80)]),
        );
        final double withKern = kernFont
            .measureText('AA', fontSize: 1000.0, kerning: true)
            .width;
        final double withoutKern = kernFont
            .measureText('AA', fontSize: 1000.0, kerning: false)
            .width;
        expect(withoutKern, greaterThan(withKern));
      },
    );
  });

  group('Font.measureText returns TextMeasurement', () {
    late Font font;

    setUp(() {
      font = Font.parse(_buildMinimalFont(unitsPerEm: 1000));
    });

    test('1.1 measureText returns TextMeasurement', () {
      final dynamic result = font.measureText('A', fontSize: 16.0);
      expect(result, isA<TextMeasurement>());
    });

    test('1.2 result.width matches previous double return value', () {
      final TextMeasurement result = font.measureText('A', fontSize: 16.0);
      expect(result.width, closeTo(600 * (16.0 / 1000.0), 0.001));
    });

    test('1.3 result.ascent is positive', () {
      final TextMeasurement result = font.measureText('A', fontSize: 16.0);
      expect(result.ascent, greaterThan(0.0));
    });

    test('1.4 result.descent is non-positive', () {
      final TextMeasurement result = font.measureText('A', fontSize: 16.0);
      expect(result.descent, lessThanOrEqualTo(0.0));
    });

    test(
      '1.5 result.ascent equals metrics.ascender * (fontSize / unitsPerEm)',
      () {
        const double fontSize = 16.0;
        final TextMeasurement result = font.measureText(
          'A',
          fontSize: fontSize,
        );
        final double expected =
            font.metrics.ascender * (fontSize / font.metrics.unitsPerEm);
        expect(result.ascent, closeTo(expected, 0.0001));
      },
    );

    test(
      '1.6 result.descent equals metrics.descender * (fontSize / unitsPerEm)',
      () {
        const double fontSize = 16.0;
        final TextMeasurement result = font.measureText(
          'A',
          fontSize: fontSize,
        );
        final double expected =
            font.metrics.descender * (fontSize / font.metrics.unitsPerEm);
        expect(result.descent, closeTo(expected, 0.0001));
      },
    );

    test('1.7 empty string returns TextMeasurement with width == 0.0', () {
      final TextMeasurement result = font.measureText('', fontSize: 16.0);
      expect(result, isA<TextMeasurement>());
      expect(result.width, equals(0.0));
      expect(result.ascent, greaterThanOrEqualTo(0.0));
      expect(result.descent, lessThanOrEqualTo(0.0));
    });

    test('1.8 doubling fontSize doubles ascent and descent', () {
      final TextMeasurement result16 = font.measureText('A', fontSize: 16.0);
      final TextMeasurement result32 = font.measureText('A', fontSize: 32.0);
      expect(result32.ascent, closeTo(result16.ascent * 2, 0.0001));
      expect(result32.descent, closeTo(result16.descent * 2, 0.0001));
    });
  });

  group('PathCommand sealed hierarchy', () {
    test('exhaustive switch compiles without default', () {
      final PathCommand cmd = MoveTo(0, 0);
      final String result = switch (cmd) {
        MoveTo() => 'moveTo',
        LineTo() => 'lineTo',
        QuadTo() => 'quadTo',
        CubicTo() => 'cubicTo',
        ClosePath() => 'close',
      };
      expect(result, equals('moveTo'));
    });
  });

  group('Font GPOS absent', () {
    test('parses font without GPOS table without throwing', () {
      // _buildMinimalFont() has no GPOS table.
      expect(() => Font.parse(_buildMinimalFont()), returnsNormally);
    });

    test('generateGlyphPaths works normally when GPOS table is absent', () {
      final Font font = Font.parse(_buildMinimalFont());
      expect(
        () => font.generateGlyphPaths('A', fontSize: 24.0),
        returnsNormally,
      );
    });
  });

  group('BinaryReader per-generateGlyphPaths reuse', () {
    test(
      '1.1 generateGlyphPaths with N uncached TrueType glyphs allocates one reader plus one slice per unique glyph parse',
      () {
        // _buildFontWithCompositeGlyph has 'A'→glyph1 (simple) and 'B'→glyph2 (composite).
        // generateGlyphPaths('AB'): _fetchRawCommands creates BinaryReader + slice per unique glyph.
        // A: 1 reader + 1 slice = 2. B: 1 reader + 1 slice = 2. A is cached for B's component.
        // Total = 4.
        final Font font = Font.parse(_buildFontWithCompositeGlyph());
        BinaryReader.resetDebugAllocationCount(); // isolate from parse-phase allocations
        font.generateGlyphPaths('AB', fontSize: 24.0);
        expect(BinaryReader.debugAllocationCount, equals(4));
      },
    );

    test(
      '3.2 BinaryReader per unique glyph parse across all glyphs in a generateGlyphPaths call (multiple simple glyphs)',
      () {
        // _buildFontWithGpos has 'A'→glyph1 and 'V'→glyph2, both simple TrueType glyphs.
        // 'AVA' = 3 rendered glyphs; A and V parsed once each → (1 reader + 1 slice) × 2 = 4.
        final Font font = Font.parse(_buildFontWithGpos(<(int, int, int)>[]));
        BinaryReader.resetDebugAllocationCount();
        font.generateGlyphPaths('AVA', fontSize: 24.0);
        expect(BinaryReader.debugAllocationCount, equals(4));
      },
    );
  });

  group('Shape cache after _scaledCache removal', () {
    test(
      '2.1 second generateGlyphPaths call at same fontSize reuses shape cache (numerically equal contours)',
      () {
        // Cache stores font-unit shapes; scaled Contour objects are new each call.
        // Identity is not expected, but numeric equality is.
        final Font font = Font.parse(_buildMinimalFont());
        final TextPathResult first = font.generateGlyphPaths(
          'A',
          fontSize: 24.0,
        );
        final TextPathResult second = font.generateGlyphPaths(
          'A',
          fontSize: 24.0,
        );
        expect(
          first.glyphs[0].contours.length,
          equals(second.glyphs[0].contours.length),
        );
        expect(font.debugShapeCacheTotalSize, equals(1));
      },
    );

    test(
      '2.2 repeated generateGlyphPaths at same fontSize produces numerically identical output',
      () {
        final Font font = Font.parse(_buildMinimalFont());
        final TextPathResult first = font.generateGlyphPaths(
          'A',
          fontSize: 24.0,
        );
        final TextPathResult second = font.generateGlyphPaths(
          'A',
          fontSize: 24.0,
        );
        expect(first.commands.length, equals(second.commands.length));
        for (int i = 0; i < first.commands.length; i++) {
          final PathCommand a = first.commands[i];
          final PathCommand b = second.commands[i];
          expect(a.runtimeType, equals(b.runtimeType));
          if (a is MoveTo && b is MoveTo) {
            expect(a.x, closeTo(b.x, 0.0001));
            expect(a.y, closeTo(b.y, 0.0001));
          } else if (a is LineTo && b is LineTo) {
            expect(a.x, closeTo(b.x, 0.0001));
            expect(a.y, closeTo(b.y, 0.0001));
          }
        }
      },
    );
  });

  group('Font GPOS kerning', () {
    test('GPOS kerning adjusts cursor between glyph pair', () {
      // glyph 1 ('A') advance = 600, GPOS kern(1, 2) = -80, scale = 1.0
      // 'V' (glyph 2) should start at 600 - 80 = 520.
      final Font font = Font.parse(
        _buildFontWithGpos(<(int, int, int)>[(1, 2, -80)]),
      );
      final TextPathResult result = font.generateGlyphPaths(
        'AV',
        fontSize: 1000.0,
      );
      final List<MoveTo> moveTos = result.commands.whereType<MoveTo>().toList();
      expect(moveTos.length, greaterThanOrEqualTo(2));
      expect(moveTos[1].x, closeTo(520.0, 0.001));
    });

    test('GPOS kerning=false skips GPOS adjustment', () {
      final Font font = Font.parse(
        _buildFontWithGpos(<(int, int, int)>[(1, 2, -80)]),
      );
      final TextPathResult result = font.generateGlyphPaths(
        'AV',
        fontSize: 1000.0,
        kerning: false,
      );
      final List<MoveTo> moveTos = result.commands.whereType<MoveTo>().toList();
      expect(moveTos.length, greaterThanOrEqualTo(2));
      // Without kerning: 'V' starts at glyph 1 advance = 600.
      expect(moveTos[1].x, closeTo(600.0, 0.001));
    });

    test('GPOS value overrides kern table value for the same pair', () {
      // kern table: (1, 2) = -40; GPOS: (1, 2) = -80 → GPOS wins.
      // 'V' (glyph 2) should start at 600 - 80 = 520.
      final Font font = Font.parse(
        _buildFontWithKernAndGpos(
          kernPairs: <(int, int, int)>[(1, 2, -40)],
          gposPairs: <(int, int, int)>[(1, 2, -80)],
        ),
      );
      final TextPathResult result = font.generateGlyphPaths(
        'AV',
        fontSize: 1000.0,
      );
      final List<MoveTo> moveTos = result.commands.whereType<MoveTo>().toList();
      expect(moveTos.length, greaterThanOrEqualTo(2));
      expect(moveTos[1].x, closeTo(520.0, 0.001));
    });

    test('font with only GPOS (no kern table) parses without throwing', () {
      expect(
        () => Font.parse(_buildFontWithGpos(<(int, int, int)>[(1, 2, -80)])),
        returnsNormally,
      );
    });
  });

  group('advanceWidth kern-free invariants', () {
    test('advanceWidth excludes kern value — equals glyph own advance only', () {
      // glyph 1 ('A') advance=600, glyph 2 ('V') advance=700, GPOS kern(1,2)=-80
      // 'V'.advanceWidth must be 700 (kern-free), not 700+(-80)=620
      final Font font = Font.parse(
        _buildFontWithGpos(<(int, int, int)>[(1, 2, -80)]),
      );
      final TextPathResult result = font.generateGlyphPaths(
        'AV',
        fontSize: 1000.0,
      );
      final List<GlyphPathResult> glyphs = result.glyphs;
      expect(glyphs[1].advanceWidth, closeTo(700.0, 0.001));
    });

    test('positionX + advanceWidth equals measureText for kerning=true', () {
      // measureText = 600 + (-80) + 700 = 1220
      // Buggy path total = positionX(520) + advanceWidth(620) = 1140 ≠ 1220
      // Fixed path total = positionX(520) + advanceWidth(700) = 1220 ✓
      final Font font = Font.parse(
        _buildFontWithGpos(<(int, int, int)>[(1, 2, -80)]),
      );
      final double measured = font
          .measureText('AV', fontSize: 1000.0, kerning: true)
          .width;
      final TextPathResult result = font.generateGlyphPaths(
        'AV',
        fontSize: 1000.0,
        kerning: true,
      );
      final List<GlyphPathResult> glyphs = result.glyphs;
      expect(
        glyphs.last.positionX + glyphs.last.advanceWidth,
        closeTo(measured, 0.001),
      );
    });

    test('positionX + advanceWidth equals measureText for kerning=false', () {
      // Without kern: total = 600 + 700 = 1300 (unaffected by bug, but documents invariant)
      final Font font = Font.parse(
        _buildFontWithGpos(<(int, int, int)>[(1, 2, -80)]),
      );
      final double measured = font
          .measureText('AV', fontSize: 1000.0, kerning: false)
          .width;
      final TextPathResult result = font.generateGlyphPaths(
        'AV',
        fontSize: 1000.0,
        kerning: false,
      );
      final List<GlyphPathResult> glyphs = result.glyphs;
      expect(
        glyphs.last.positionX + glyphs.last.advanceWidth,
        closeTo(measured, 0.001),
      );
    });
  });

  group('glyph outline cache', () {
    late Font font;

    setUp(() {
      font = Font.parse(_buildMinimalFont());
    });

    test(
      'repeated character in one generateGlyphPaths call produces correct commands',
      () {
        final TextPathResult result = font.generateGlyphPaths(
          'AA',
          fontSize: 24.0,
        );
        expect(result.commands, isNotEmpty);
        // Two 'A' glyphs → at least two MoveTo commands (one per glyph outline start)
        final List<MoveTo> moveTos = result.commands
            .whereType<MoveTo>()
            .toList();
        expect(moveTos.length, greaterThanOrEqualTo(2));
        // Second 'A' must be offset to the right of the first
        expect(moveTos[1].x, greaterThan(moveTos[0].x));
      },
    );

    test(
      'two generateGlyphPaths calls produce identical commands for the same input',
      () {
        final TextPathResult first = font.generateGlyphPaths(
          'A',
          fontSize: 24.0,
        );
        final TextPathResult second = font.generateGlyphPaths(
          'A',
          fontSize: 24.0,
        );

        expect(first.commands.length, equals(second.commands.length));
        for (int i = 0; i < first.commands.length; i++) {
          final PathCommand a = first.commands[i];
          final PathCommand b = second.commands[i];
          expect(a.runtimeType, equals(b.runtimeType));
          if (a is MoveTo && b is MoveTo) {
            expect(a.x, closeTo(b.x, 0.0001));
            expect(a.y, closeTo(b.y, 0.0001));
          } else if (a is LineTo && b is LineTo) {
            expect(a.x, closeTo(b.x, 0.0001));
            expect(a.y, closeTo(b.y, 0.0001));
          }
        }
      },
    );

    test(
      'generateGlyphPaths at double font size produces coordinates scaled by 2',
      () {
        final TextPathResult small = font.generateGlyphPaths(
          'A',
          fontSize: 12.0,
        );
        final TextPathResult large = font.generateGlyphPaths(
          'A',
          fontSize: 24.0,
        );

        expect(small.commands.length, equals(large.commands.length));
        for (int i = 0; i < small.commands.length; i++) {
          final PathCommand s = small.commands[i];
          final PathCommand l = large.commands[i];
          if (s is MoveTo && l is MoveTo) {
            expect(l.x, closeTo(s.x * 2.0, 0.001));
            expect(l.y, closeTo(s.y * 2.0, 0.001));
          } else if (s is LineTo && l is LineTo) {
            expect(l.x, closeTo(s.x * 2.0, 0.001));
            expect(l.y, closeTo(s.y * 2.0, 0.001));
          }
        }
      },
    );
  });

  group('Font GPOS malformed', () {
    // Builds a font with a malformed GPOS table that will raise a RangeError
    // during parseGpos (truncated buffer).
    Uint8List _buildFontWithMalformedGpos() {
      final Map<String, Uint8List> tables = _buildCommonTables(
        numGlyphs: 3,
        charMappings: <(int, int)>[(0x41, 1), (0x56, 2)],
      );
      final Uint8List glyfData = Uint8List.fromList(<int>[
        ..._simpleGlyphBytes,
        ..._simpleGlyphBytes,
      ]);
      tables['glyf'] = glyfData;
      final Uint8List loca = Uint8List(8);
      final ByteData lv = ByteData.sublistView(loca);
      lv.setUint16(0, 0, Endian.big);
      lv.setUint16(2, 0, Endian.big);
      lv.setUint16(4, _simpleGlyphBytes.length ~/ 2, Endian.big);
      lv.setUint16(6, _simpleGlyphBytes.length, Endian.big);
      tables['loca'] = loca;
      // Malformed GPOS: header claims featureListOffset=10 and lookupListOffset=26,
      // but the buffer ends at 40, so the PairPos subtable read is truncated and
      // raises a RangeError.
      final Uint8List malformedGpos = Uint8List(40);
      final ByteData gv = ByteData.sublistView(malformedGpos);
      gv.setUint16(0, 1, Endian.big); // majorVersion
      gv.setUint16(6, 10, Endian.big); // featureListOffset = 10
      gv.setUint16(8, 26, Endian.big); // lookupListOffset = 26
      gv.setUint16(10, 1, Endian.big); // featureCount = 1
      malformedGpos[12] = 0x6B;
      malformedGpos[13] = 0x65;
      malformedGpos[14] = 0x72;
      malformedGpos[15] = 0x6E; // 'kern'
      gv.setUint16(16, 8, Endian.big); // featureDataOffset
      gv.setUint16(20, 1, Endian.big); // lookupIndexCount = 1
      gv.setUint16(26, 1, Endian.big); // lookupCount = 1
      gv.setUint16(28, 4, Endian.big); // lookupRelOffset[0] → lookup at 30
      gv.setUint16(30, 2, Endian.big); // lookupType = 2 (PairPos)
      gv.setUint16(34, 1, Endian.big); // subTableCount = 1
      gv.setUint16(36, 8, Endian.big); // subtableRelOffset[0] → subtable at 38
      gv.setUint16(38, 1, Endian.big); // posFormat = 1 (then truncated)
      tables['GPOS'] = malformedGpos;
      return _assembleFont(tables: tables, sfVersion: 0x00010000);
    }

    // Builds a font with GPOS PairPos Format 2 where class1Count × class2Count = 65536,
    // exceeding maxGposMatrixCells and triggering FontParseException inside parseGpos.
    //
    // Buffer layout (54 bytes total):
    //   0  GPOS header: featureListOffset=10, lookupListOffset=24
    //  10  FeatureList: featureCount=1, tag='kern', featureRelOffset=8 → feature at 18
    //  18  Feature: featureParamsOffset=0, lookupIndexCount=1, lookupIndex[0]=0
    //  24  LookupList: lookupCount=1, lookupRelOffset[0]=6 → lookup at 30
    //  30  Lookup: type=2, flag=0, subTableCount=1, subtableRelOffset[0]=8 → subtable at 38
    //  38  PairPos Format 2 header: vf1=4, vf2=0, class1Count=256, class2Count=256
    Uint8List _buildFontWithGposMatrixOverflow() {
      final Map<String, Uint8List> tables = _buildCommonTables(
        numGlyphs: 2,
        charMappings: <(int, int)>[(0x41, 1)],
      );
      tables['glyf'] = _simpleGlyphBytes;
      final Uint8List loca = Uint8List(6);
      final ByteData lv = ByteData.sublistView(loca);
      lv.setUint16(0, 0, Endian.big);
      lv.setUint16(2, 0, Endian.big);
      lv.setUint16(4, _simpleGlyphBytes.length ~/ 2, Endian.big);
      tables['loca'] = loca;
      final Uint8List gpos = Uint8List(54);
      final ByteData d = ByteData.sublistView(gpos);
      d.setUint16(0, 1, Endian.big); // majorVersion
      d.setUint16(6, 10, Endian.big); // featureListOffset
      d.setUint16(8, 24, Endian.big); // lookupListOffset
      d.setUint16(10, 1, Endian.big); // featureCount
      gpos[12] = 0x6B;
      gpos[13] = 0x65;
      gpos[14] = 0x72;
      gpos[15] = 0x6E; // 'kern'
      d.setUint16(16, 8, Endian.big); // featureRelOffset → feature at 10+8=18
      d.setUint16(20, 1, Endian.big); // lookupIndexCount
      // lookupIndex[0]=0 (default)
      d.setUint16(24, 1, Endian.big); // lookupCount
      d.setUint16(26, 6, Endian.big); // lookupRelOffset[0] → lookup at 24+6=30
      d.setUint16(30, 2, Endian.big); // lookupType=2 (PairPos)
      d.setUint16(34, 1, Endian.big); // subTableCount
      d.setUint16(
        36,
        8,
        Endian.big,
      ); // subtableRelOffset[0] → subtable at 30+8=38
      d.setUint16(38, 2, Endian.big); // posFormat=2
      d.setUint16(42, 4, Endian.big); // valueFormat1=4 (XAdvance)
      // valueFormat2=0 (default)
      d.setUint16(50, 256, Endian.big); // class1Count=256
      d.setUint16(
        52,
        256,
        Endian.big,
      ); // class2Count=256 → 256*256=65536 > maxGposMatrixCells
      tables['GPOS'] = gpos;
      return _assembleFont(tables: tables, sfVersion: 0x00010000);
    }

    test(
      'RangeError from GPOS does not propagate: parse completes normally',
      () {
        final Uint8List fontBytes = _buildFontWithMalformedGpos();
        expect(() => Font.parse(fontBytes), returnsNormally);
        final Font font = Font.parse(fontBytes);
        expect(
          () => font.generateGlyphPaths('A', fontSize: 24.0),
          returnsNormally,
        );
      },
    );

    test(
      'FontParseException from GPOS does not propagate: parse completes normally',
      () {
        final Uint8List fontBytes = _buildFontWithGposMatrixOverflow();
        expect(() => Font.parse(fontBytes), returnsNormally);
      },
    );
  });

  group('Font GSUB malformed', () {
    test('Font.parse succeeds with best-effort when GSUB table is malformed', () {
      // Build a font with a GSUB table that is 9 bytes (too short for the 10-byte header).
      // Font.parse must not throw; GSUB is silently disabled (ligatures off).
      final Map<String, Uint8List> tables = _buildCommonTables(
        numGlyphs: 3,
        charMappings: <(int, int)>[(0x41, 1), (0x56, 2)],
      );
      final Uint8List glyfData = Uint8List.fromList(<int>[
        ..._simpleGlyphBytes,
        ..._simpleGlyphBytes,
      ]);
      tables['glyf'] = glyfData;
      final Uint8List loca = Uint8List(8);
      final ByteData lv = ByteData.sublistView(loca);
      lv.setUint16(0, 0, Endian.big);
      lv.setUint16(2, 0, Endian.big);
      lv.setUint16(4, _simpleGlyphBytes.length ~/ 2, Endian.big);
      lv.setUint16(6, _simpleGlyphBytes.length, Endian.big);
      tables['loca'] = loca;
      tables['GSUB'] = Uint8List(9); // 9 bytes < 10-byte minimum
      final Uint8List fontBytes = _assembleFont(
        tables: tables,
        sfVersion: 0x00010000,
      );
      expect(() => Font.parse(fontBytes), returnsNormally);
      final Font font = Font.parse(fontBytes);
      expect(
        () => font.generateGlyphPaths('AV', fontSize: 24.0),
        returnsNormally,
      );
    });

    test(
      'FontParseException from GSUB does not propagate: parse completes normally',
      () {
        // 9-byte GSUB triggers FontParseException('GSUB table too short') in parseGsub.
        // Font.parse must absorb it and return a valid instance (ligatures off).
        final Map<String, Uint8List> tables = _buildCommonTables(
          numGlyphs: 2,
          charMappings: <(int, int)>[(0x41, 1)],
        );
        tables['glyf'] = _simpleGlyphBytes;
        final Uint8List loca = Uint8List(6);
        final ByteData lv = ByteData.sublistView(loca);
        lv.setUint16(0, 0, Endian.big);
        lv.setUint16(2, 0, Endian.big);
        lv.setUint16(4, _simpleGlyphBytes.length ~/ 2, Endian.big);
        tables['loca'] = loca;
        tables['GSUB'] = Uint8List(
          9,
        ); // triggers FontParseException in parseGsub
        final Uint8List fontBytes = _assembleFont(
          tables: tables,
          sfVersion: 0x00010000,
        );
        expect(() => Font.parse(fontBytes), returnsNormally);
        final Font font = Font.parse(fontBytes);
        expect(
          () => font.generateGlyphPaths('A', fontSize: 24.0),
          returnsNormally,
        );
      },
    );

    test(
      'RangeError from truncated GSUB does not propagate: parse completes normally',
      () {
        // 10-byte GSUB with majorVersion=1 and featureListOffset=100 (past buffer end).
        // readUint16At(100) throws RangeError; Font.parse must absorb it (ligatures off).
        final Map<String, Uint8List> tables = _buildCommonTables(
          numGlyphs: 2,
          charMappings: <(int, int)>[(0x41, 1)],
        );
        tables['glyf'] = _simpleGlyphBytes;
        final Uint8List loca = Uint8List(6);
        final ByteData lv = ByteData.sublistView(loca);
        lv.setUint16(0, 0, Endian.big);
        lv.setUint16(2, 0, Endian.big);
        lv.setUint16(4, _simpleGlyphBytes.length ~/ 2, Endian.big);
        tables['loca'] = loca;
        final Uint8List gsub = Uint8List(10);
        ByteData.sublistView(gsub)
          ..setUint16(0, 1, Endian.big) // majorVersion = 1
          ..setUint16(
            6,
            100,
            Endian.big,
          ); // featureListOffset = 100 → out of bounds
        tables['GSUB'] = gsub;
        final Uint8List fontBytes = _assembleFont(
          tables: tables,
          sfVersion: 0x00010000,
        );
        expect(() => Font.parse(fontBytes), returnsNormally);
        final Font font = Font.parse(fontBytes);
        expect(
          () => font.generateGlyphPaths('A', fontSize: 24.0),
          returnsNormally,
        );
      },
    );
  });

  group('Font all-off-curve contour start point', () {
    test('all-off-curve contour starts MoveTo at wrap midpoint', () {
      // off1=(0,0), off2=(50,0), off3=(100,0)
      // wrap midpoint = midpoint(off3, off1) = (50, 0)
      // current code produces MoveTo(25, 0) — this test is Red until the fix
      final Font font = Font.parse(_buildFontWithAllOffCurveGlyph());
      final TextPathResult result = font.generateGlyphPaths(
        'A',
        fontSize: 1000.0,
      );
      final List<MoveTo> moveTos = result.commands.whereType<MoveTo>().toList();
      expect(moveTos, isNotEmpty);
      expect(moveTos.first.x, closeTo(50.0, 0.001));
      expect(moveTos.first.y, closeTo(0.0, 0.001));
    });
  });
}

// Builds a font with a single glyph (mapped to 'A') that has a 3-point
// all-off-curve contour: off1=(0,0), off2=(50,0), off3=(100,0).
// wrap midpoint = midpoint(off3, off1) = (50, 0).
Uint8List _buildFontWithAllOffCurveGlyph() {
  // Flags: off-curve (bit0=0), x-short-positive (bit1=1,bit4=1), y-same (bit2=0,bit5=1)
  // = 0b00110010 = 0x32
  final Uint8List glyphData = Uint8List.fromList(<int>[
    0x00, 0x01, // numberOfContours = 1
    0x00, 0x00, 0x00, 0x00, 0x00, 0x64, 0x00, 0x00, // bounds
    0x00, 0x02, // endPts[0] = 2 (3 points: 0, 1, 2)
    0x00, 0x00, // instructionLength = 0
    0x32, 0x32, 0x32, // flags: off-curve, x-short+positive, y-same
    0x00, 0x32, 0x32, // x deltas: 0, 50, 50 → absolute x: 0, 50, 100
    // no y bytes: y-same consumes no bytes, all y = 0
  ]);

  final Uint8List loca = Uint8List(4);
  final ByteData lv = ByteData.sublistView(loca);
  lv.setUint16(0, 0, Endian.big);
  lv.setUint16(2, glyphData.length ~/ 2, Endian.big);

  final Map<String, Uint8List> tables = _buildCommonTables(
    numGlyphs: 1,
    charMappings: <(int, int)>[(0x41, 0)],
  );
  tables['glyf'] = glyphData;
  tables['loca'] = loca;

  return _assembleFont(tables: tables, sfVersion: 0x00010000);
}
