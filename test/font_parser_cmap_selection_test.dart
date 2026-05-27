import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/font_parser.dart';
import 'package:glyph_path/src/path_commands.dart';

// ---------------------------------------------------------------------------
// cmap subtable builders
// ---------------------------------------------------------------------------

/// Builds a cmap format 4 subtable that maps [charCode] → glyph 1.
///
/// Produces a 2-segment table: one segment for [charCode] and a sentinel.
Uint8List _buildFormat4Subtable(int charCode) {
  // segCount=2, header=14, arrays=(2*4+1)*2=18, total=32 bytes
  const int segCount = 2;
  const int length = 14 + (segCount * 4 + 1) * 2; // = 32
  final Uint8List b = Uint8List(length);
  final ByteData v = ByteData.sublistView(b);
  int p = 0;
  v.setUint16(p, 4, Endian.big);
  p += 2; // format
  v.setUint16(p, length, Endian.big);
  p += 2; // length
  v.setUint16(p, 0, Endian.big);
  p += 2; // language
  v.setUint16(p, segCount * 2, Endian.big);
  p += 2; // segCountX2
  v.setUint16(p, 0, Endian.big);
  p += 2; // searchRange
  v.setUint16(p, 0, Endian.big);
  p += 2; // entrySelector
  v.setUint16(p, 0, Endian.big);
  p += 2; // rangeShift
  // endCode[0]=charCode, endCode[1]=0xFFFF
  v.setUint16(p, charCode, Endian.big);
  p += 2;
  v.setUint16(p, 0xFFFF, Endian.big);
  p += 2;
  v.setUint16(p, 0, Endian.big);
  p += 2; // reservedPad
  // startCode[0]=charCode, startCode[1]=0xFFFF
  v.setUint16(p, charCode, Endian.big);
  p += 2;
  v.setUint16(p, 0xFFFF, Endian.big);
  p += 2;
  // idDelta[0] = 1 - charCode, idDelta[1] = 1
  v.setInt16(p, 1 - charCode, Endian.big);
  p += 2;
  v.setInt16(p, 1, Endian.big);
  p += 2;
  // idRangeOffset[0]=0, idRangeOffset[1]=0
  v.setUint16(p, 0, Endian.big);
  p += 2;
  v.setUint16(p, 0, Endian.big);
  return b;
}

/// Builds a cmap format 12 subtable that maps [charCode] → glyph 1.
Uint8List _buildFormat12Subtable(int charCode) {
  // header=16 + 1 group * 12 = 28 bytes
  const int length = 28;
  final Uint8List b = Uint8List(length);
  final ByteData v = ByteData.sublistView(b);
  v.setUint16(0, 12, Endian.big); // format
  v.setUint16(2, 0, Endian.big); // reserved
  v.setUint32(4, length, Endian.big); // length
  v.setUint32(8, 0, Endian.big); // language
  v.setUint32(12, 1, Endian.big); // numGroups
  v.setUint32(16, charCode, Endian.big); // startCharCode
  v.setUint32(20, charCode, Endian.big); // endCharCode
  v.setUint32(24, 1, Endian.big); // startGlyphID
  return b;
}

/// Builds a cmap subtable whose first two bytes are format=2 (unsupported).
Uint8List _buildUnsupportedFormatSubtable() {
  // Minimal 8-byte buffer starting with format=2 to trigger unsupported-format rejection.
  final Uint8List b = Uint8List(8);
  ByteData.sublistView(b).setUint16(0, 2, Endian.big);
  return b;
}

/// Builds a complete cmap table from a list of
/// (platformID, encodingID, subtableBytes) tuples.
Uint8List _buildCmapTable(List<(int, int, Uint8List)> records) {
  final int numTables = records.length;
  // cmap header: version(2) + numTables(2) = 4 bytes
  // each record: platformID(2) + encodingID(2) + offset(4) = 8 bytes
  final int headerSize = 4 + numTables * 8;

  // Compute subtable offsets
  final List<int> subtableOffsets = <int>[];
  int currentOffset = headerSize;
  for (int i = 0; i < numTables; i++) {
    subtableOffsets.add(currentOffset);
    currentOffset += records[i].$3.length;
  }
  final int totalSize = currentOffset;

  final Uint8List b = Uint8List(totalSize);
  final ByteData v = ByteData.sublistView(b);
  v.setUint16(0, 0, Endian.big); // version
  v.setUint16(2, numTables, Endian.big);

  int recPos = 4;
  for (int i = 0; i < numTables; i++) {
    final (int pid, int eid, Uint8List _) = records[i];
    v.setUint16(recPos, pid, Endian.big);
    recPos += 2; // platformID
    v.setUint16(recPos, eid, Endian.big);
    recPos += 2; // encodingID
    v.setUint32(recPos, subtableOffsets[i], Endian.big);
    recPos += 4; // offset
  }

  for (int i = 0; i < numTables; i++) {
    final Uint8List sub = records[i].$3;
    b.setRange(subtableOffsets[i], subtableOffsets[i] + sub.length, sub);
  }
  return b;
}

// ---------------------------------------------------------------------------
// Minimal font builder
// ---------------------------------------------------------------------------

/// Builds a minimal TrueType font binary with the given [cmap] table bytes.
///
/// The font has 2 glyphs: glyph 0 (.notdef, empty) and glyph 1 ('A').
Uint8List _buildMinimalFontWithCmap(Uint8List cmap) {
  final Map<String, Uint8List> tableData = <String, Uint8List>{};

  // head (54 bytes)
  {
    final Uint8List b = Uint8List(54);
    final ByteData v = ByteData.sublistView(b);
    v.setUint32(0, 0x00010000, Endian.big);
    v.setUint32(12, 0x5F0F3CF5, Endian.big); // magicNumber
    v.setUint16(18, 1000, Endian.big); // unitsPerEm
    v.setInt16(50, 0, Endian.big); // indexToLocFormat = 0 (short)
    tableData['head'] = b;
  }

  // hhea (36 bytes)
  {
    final Uint8List b = Uint8List(36);
    final ByteData v = ByteData.sublistView(b);
    v.setUint32(0, 0x00010000, Endian.big);
    v.setInt16(4, 800, Endian.big); // ascender
    v.setInt16(6, -200, Endian.big); // descender
    v.setUint16(34, 2, Endian.big); // numberOfHMetrics
    tableData['hhea'] = b;
  }

  // maxp (6 bytes, version 0.5)
  {
    final Uint8List b = Uint8List(6);
    final ByteData v = ByteData.sublistView(b);
    v.setUint32(0, 0x00005000, Endian.big);
    v.setUint16(4, 2, Endian.big); // numGlyphs
    tableData['maxp'] = b;
  }

  tableData['cmap'] = cmap;

  // glyf (simple 3-point triangle for glyph 1)
  {
    final List<int> g = <int>[
      0x00, 0x01, // numberOfContours = 1
      0x00, 0x00, 0x00, 0x00, 0x03, 0xE8, 0x03, 0xE8, // bounds
      0x00, 0x02, // endPtsOfContours: [2]
      0x00, 0x00, // instructionLength = 0
      0x37, 0x37, 0x37, // flags
      0x00, 0x64, 0x64, // x coords
      0x00, 0x64, 0x00, // y coords
    ];
    Uint8List glyf = Uint8List.fromList(g);
    if (glyf.length % 2 != 0) {
      glyf = Uint8List.fromList(<int>[...glyf, 0]);
    }
    tableData['glyf'] = glyf;
  }

  // loca (short, 3 entries)
  {
    final int glyfLen = tableData['glyf']!.length;
    final Uint8List b = Uint8List(6);
    final ByteData v = ByteData.sublistView(b);
    v.setUint16(0, 0, Endian.big); // glyph 0 at 0
    v.setUint16(2, 0, Endian.big); // glyph 1 at 0 (notdef empty)
    v.setUint16(4, glyfLen ~/ 2, Endian.big); // end
    tableData['loca'] = b;
  }

  // hmtx (2 glyphs)
  {
    final Uint8List b = Uint8List(8);
    final ByteData v = ByteData.sublistView(b);
    v.setUint16(0, 500, Endian.big);
    v.setUint16(4, 600, Endian.big);
    tableData['hmtx'] = b;
  }

  // Assemble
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
  final Map<String, int> tableOffsets = <String, int>{};
  int currentOffset = dirOffset;
  for (final String name in tableNames) {
    tableOffsets[name] = currentOffset;
    currentOffset += tableData[name]!.length;
    if (currentOffset % 4 != 0) currentOffset += 4 - currentOffset % 4;
  }

  final Uint8List font = Uint8List(currentOffset);
  final ByteData fontView = ByteData.sublistView(font);
  fontView.setUint32(0, 0x00010000, Endian.big);
  fontView.setUint16(4, numTables, Endian.big);

  int dirPos = 12;
  for (final String name in tableNames) {
    final List<int> nc = name.codeUnits;
    font[dirPos] = nc[0];
    font[dirPos + 1] = nc[1];
    font[dirPos + 2] = nc[2];
    font[dirPos + 3] = nc[3];
    fontView.setUint32(dirPos + 4, 0, Endian.big);
    fontView.setUint32(dirPos + 8, tableOffsets[name]!, Endian.big);
    fontView.setUint32(dirPos + 12, tableData[name]!.length, Endian.big);
    dirPos += 16;
  }
  for (final String name in tableNames) {
    final int off = tableOffsets[name]!;
    final Uint8List data = tableData[name]!;
    font.setRange(off, off + data.length, data);
  }
  return font;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  group(
    '_parseCmapTable: preflight — reader.length < 4 → FontParseException',
    () {
      test('3-byte cmap → FontParseException instead of RangeError', () {
        final Uint8List cmap = Uint8List(3);
        final Uint8List font = _buildMinimalFontWithCmap(cmap);
        expect(
          () => FontParser.parse(font),
          throwsA(isA<FontParseException>()),
        );
      });

      test('0-byte cmap → FontParseException instead of RangeError', () {
        final Uint8List cmap = Uint8List(0);
        final Uint8List font = _buildMinimalFontWithCmap(cmap);
        expect(
          () => FontParser.parse(font),
          throwsA(isA<FontParseException>()),
        );
      });

      test('4-byte cmap (numSubtables=0) → parses without exception', () {
        // version=0, numSubtables=0 — exactly 4 bytes, preflight must pass
        final Uint8List cmap = Uint8List(4);
        final Uint8List font = _buildMinimalFontWithCmap(cmap);
        expect(() => FontParser.parse(font), returnsNormally);
      });
    },
  );

  group(
    '_parseCmapTable: format 12 (platform 3/enc 10) and format 4 coexist — format 12 is returned',
    () {
      test(
        'platform 3/enc 10/format 12 first, platform 3/enc 1/format 4 second → format 12 selected',
        () {
          // Both format 12 (full Unicode, enc 10) and format 4 (BMP, enc 1) are present.
          // format 12 maps 0x41 (A) → glyph 1; format 4 maps 0x42 (B) → glyph 1.
          // format 12 must win: 'A' resolves to glyph 1 (non-empty paths).
          final Uint8List cmap = _buildCmapTable(<(int, int, Uint8List)>[
            (3, 10, _buildFormat12Subtable(0x41)), // format 12 full Unicode
            (3, 1, _buildFormat4Subtable(0x42)), // format 4 BMP
          ]);
          final Uint8List font = _buildMinimalFontWithCmap(cmap);
          final FontParser parser = FontParser.parse(font);
          final TextPathResult result = parser.generateGlyphPaths('A');
          expect(result.glyphs.first.commands, isNotEmpty);
        },
      );
    },
  );

  group(
    '_parseCmapTable: format 12 only (platform 3/10) — format 12 is selected',
    () {
      test('platform 3/10: format 12 only → parses successfully', () {
        final Uint8List cmap = _buildCmapTable(<(int, int, Uint8List)>[
          (
            3,
            10,
            _buildFormat12Subtable(0x41),
          ), // format 12 only, full-Unicode encoding
        ]);
        final Uint8List font = _buildMinimalFontWithCmap(cmap);
        expect(() => FontParser.parse(font), returnsNormally);
      });
    },
  );

  group(
    '_parseCmapTable: format 12 (platform 3/enc 10) wins over format 4 when both present',
    () {
      test(
        'platform 3/enc 10/format 12 and platform 3/enc 1/format 4 → format 12 selected',
        () {
          // format 12 maps 0x41 (A) → glyph 1 (triangle).
          // format 4 maps 0x42 (B) → glyph 1 (triangle).
          // After fix: format 12 is preferred → A has non-empty path, B maps to .notdef.
          final Uint8List cmap = _buildCmapTable(<(int, int, Uint8List)>[
            (3, 10, _buildFormat12Subtable(0x41)), // format 12: full Unicode
            (3, 1, _buildFormat4Subtable(0x42)), // format 4: BMP
          ]);
          final Uint8List font = _buildMinimalFontWithCmap(cmap);
          final FontParser parser = FontParser.parse(font);
          final TextPathResult result = parser.generateGlyphPaths('A');
          expect(result.glyphs.first.commands, isNotEmpty);
        },
      );
    },
  );

  group(
    '_parseCmapTable: no supported subtable — throws FontParseException',
    () {
      test('platform 3/1: format 2 only → throws FontParseException', () {
        final Uint8List cmap = _buildCmapTable(<(int, int, Uint8List)>[
          (3, 1, _buildUnsupportedFormatSubtable()), // format 2 (unsupported)
        ]);
        final Uint8List font = _buildMinimalFontWithCmap(cmap);
        expect(
          () => FontParser.parse(font),
          throwsA(isA<FontParseException>()),
        );
      });
    },
  );
}
