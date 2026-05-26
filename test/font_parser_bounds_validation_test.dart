import 'dart:io';
import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/font_parser.dart';
import 'package:glyph_path/src/path_commands.dart';
import 'package:glyph_path/src/tables/cff.dart';

// ─── Font builder helpers ────────────────────────────────────────────────────

// Assembles a complete font binary from named table byte arrays.
// Tables are sorted by name and placed after the table directory.
Uint8List _assembleFont(
  Map<String, Uint8List> tables, {
  int sfVersion = 0x00010000,
}) {
  final List<String> names = tables.keys.toList()..sort();
  final int numTables = names.length;
  int pos = 12 + numTables * 16;
  final Map<String, int> offsets = <String, int>{};
  for (final String name in names) {
    offsets[name] = pos;
    pos += tables[name]!.length;
    if (pos % 4 != 0) pos += 4 - (pos % 4);
  }
  final Uint8List font = Uint8List(pos);
  final ByteData v = ByteData.sublistView(font);
  v.setUint32(0, sfVersion, Endian.big);
  v.setUint16(4, numTables, Endian.big);
  int dp = 12;
  for (final String name in names) {
    for (int i = 0; i < 4; i++) {
      font[dp + i] = name.codeUnitAt(i);
    }
    v.setUint32(dp + 4, 0, Endian.big);
    v.setUint32(dp + 8, offsets[name]!, Endian.big);
    v.setUint32(dp + 12, tables[name]!.length, Endian.big);
    dp += 16;
  }
  for (final String name in names) {
    final int off = offsets[name]!;
    font.setRange(off, off + tables[name]!.length, tables[name]!);
  }
  return font;
}

Uint8List _buildHead({int indexToLocFormat = 0, int unitsPerEm = 1000}) {
  final Uint8List b = Uint8List(54);
  final ByteData v = ByteData.sublistView(b);
  v.setUint32(0, 0x00010000, Endian.big);
  v.setUint32(12, 0x5F0F3CF5, Endian.big);
  v.setUint16(18, unitsPerEm, Endian.big);
  v.setInt16(50, indexToLocFormat, Endian.big);
  return b;
}

Uint8List _buildHhea({int numHMetrics = 2}) {
  final Uint8List b = Uint8List(36);
  final ByteData v = ByteData.sublistView(b);
  v.setUint32(0, 0x00010000, Endian.big);
  v.setInt16(4, 800, Endian.big);
  v.setInt16(6, -200, Endian.big);
  v.setUint16(34, numHMetrics, Endian.big);
  return b;
}

Uint8List _buildMaxp({int numGlyphs = 2}) {
  final Uint8List b = Uint8List(6);
  final ByteData v = ByteData.sublistView(b);
  v.setUint32(0, 0x00005000, Endian.big);
  v.setUint16(4, numGlyphs, Endian.big);
  return b;
}

// Valid cmap: format 4 with U+0041 ('A') → glyph 1 (platform 3, encoding 1).
Uint8List _buildValidCmap() {
  const int segCount = 2;
  const int arraysSize = (segCount * 4 + 1) * 2;
  const int subtableLength = 14 + arraysSize;
  const int cmapHeaderSize = 12; // version(2) + numTables(2) + 1 record(8)
  final Uint8List b = Uint8List(cmapHeaderSize + subtableLength);
  final ByteData v = ByteData.sublistView(b);
  int p = 0;
  v.setUint16(p, 0, Endian.big);
  p += 2; // version
  v.setUint16(p, 1, Endian.big);
  p += 2; // numTables
  v.setUint16(p, 3, Endian.big);
  p += 2; // platformId
  v.setUint16(p, 1, Endian.big);
  p += 2; // encodingId
  v.setUint32(p, cmapHeaderSize, Endian.big);
  p += 4; // subtable offset = 12
  // format 4 subtable
  v.setUint16(p, 4, Endian.big);
  p += 2; // format
  v.setUint16(p, subtableLength, Endian.big);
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
  v.setUint16(p, 0x0041, Endian.big);
  p += 2; // endCode[0] = 'A'
  v.setUint16(p, 0xFFFF, Endian.big);
  p += 2; // endCode[1] = sentinel
  v.setUint16(p, 0, Endian.big);
  p += 2; // reservedPad
  v.setUint16(p, 0x0041, Endian.big);
  p += 2; // startCode[0]
  v.setUint16(p, 0xFFFF, Endian.big);
  p += 2; // startCode[1]
  v.setInt16(p, 1 - 0x41, Endian.big);
  p += 2; // idDelta[0]: 'A'+delta=1
  v.setInt16(p, 1, Endian.big);
  p += 2; // idDelta[1]: sentinel
  v.setUint16(p, 0, Endian.big);
  p += 2; // idRangeOffset[0]
  v.setUint16(p, 0, Endian.big);
  p += 2; // idRangeOffset[1]
  return b;
}

// cmap table with [totalBytes] bytes declaring [numSubtables] encoding records.
// Insufficient bytes trigger the bounds check after reading numSubtables.
Uint8List _buildTruncatedCmap({
  required int numSubtables,
  required int totalBytes,
}) {
  final Uint8List b = Uint8List(totalBytes);
  final ByteData v = ByteData.sublistView(b);
  v.setUint16(0, 0, Endian.big); // version
  v.setUint16(2, numSubtables, Endian.big);
  return b;
}

Uint8List _buildHmtx({int numGlyphs = 2}) {
  final Uint8List b = Uint8List(numGlyphs * 4);
  final ByteData v = ByteData.sublistView(b);
  for (int i = 0; i < numGlyphs; i++) {
    v.setUint16(i * 4, 500, Endian.big);
  }
  return b;
}

Uint8List _buildLongLoca(List<int> entries) {
  final Uint8List b = Uint8List(entries.length * 4);
  final ByteData v = ByteData.sublistView(b);
  for (int i = 0; i < entries.length; i++) {
    v.setUint32(i * 4, entries[i], Endian.big);
  }
  return b;
}

// Builds a minimal 5-table font (no glyf/loca) with the supplied cmap bytes.
// FontParser.parse() fails at cmap parsing before needing glyf/loca.
Uint8List _buildFontWithCustomCmap(Uint8List cmapBytes) {
  return _assembleFont(<String, Uint8List>{
    'head': _buildHead(),
    'hhea': _buildHhea(),
    'hmtx': _buildHmtx(),
    'maxp': _buildMaxp(),
    'cmap': cmapBytes,
  });
}

// Builds a 7-table TrueType font with long-format loca entries.
// Maps U+0041 ('A') to glyph 1.
Uint8List _buildFontWithLongLoca({
  required List<int> locaEntries,
  required int glyfSize,
}) {
  final int numGlyphs = locaEntries.length - 1;
  return _assembleFont(<String, Uint8List>{
    'head': _buildHead(indexToLocFormat: 1),
    'hhea': _buildHhea(numHMetrics: numGlyphs),
    'maxp': _buildMaxp(numGlyphs: numGlyphs),
    'cmap': _buildValidCmap(),
    'hmtx': _buildHmtx(numGlyphs: numGlyphs),
    'loca': _buildLongLoca(locaEntries),
    'glyf': Uint8List(glyfSize),
  });
}

// Minimal CFF bytes (identical to cff_table_test.dart's buildMinimalCff()).
Uint8List _buildMinimalCffBytes() {
  return Uint8List.fromList(<int>[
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
}

// Builds a minimal OTF (CFF) font and falsifies the CFF table's declared length.
Uint8List _buildOtfFontWithFalsifiedCffLength(int falsifiedLength) {
  final Uint8List cffBytes = _buildMinimalCffBytes();
  final Uint8List font = _assembleFont(
    <String, Uint8List>{
      'CFF ': cffBytes,
      'cmap': _buildValidCmap(),
      'head': _buildHead(),
      'hhea': _buildHhea(),
      'hmtx': _buildHmtx(),
      'maxp': _buildMaxp(),
    },
    sfVersion: 0x4F54544F, // 'OTTO'
  );
  // Find the 'CFF ' entry in the table directory and overwrite its length.
  final ByteData v = ByteData.sublistView(font);
  final int numTables = v.getUint16(4, Endian.big);
  for (int i = 0; i < numTables; i++) {
    final int base = 12 + i * 16;
    if (font[base] == 0x43 && // 'C'
        font[base + 1] == 0x46 && // 'F'
        font[base + 2] == 0x46 && // 'F'
        font[base + 3] == 0x20) {
      // ' '
      v.setUint32(base + 12, falsifiedLength, Endian.big);
      break;
    }
  }
  return font;
}

// ─── Tests ───────────────────────────────────────────────────────────────────

void main() {
  // ── 1. cmap ディレクトリヘッダーの事前バイト数検証 ──────────────────────────

  group('1. cmap directory header bounds check', () {
    test(
      '1.1: numSubtables=2 with 12 bytes (< 20 required) throws FontParseException',
      () {
        // 4 + 2*8 = 20 bytes required; providing only 12 → bounds check fires.
        final Uint8List cmap = _buildTruncatedCmap(
          numSubtables: 2,
          totalBytes: 12,
        );
        final Uint8List font = _buildFontWithCustomCmap(cmap);
        expect(
          () => FontParser.parse(font),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test(
      '1.3: numSubtables=0 with 4 bytes does not trigger bounds-check exception',
      () {
        // 4 + 0*8 = 4 bytes required; providing exactly 4 → bounds check passes.
        // Fails later with 'No supported cmap subtable found' (not bounds error).
        final Uint8List cmap = _buildTruncatedCmap(
          numSubtables: 0,
          totalBytes: 4,
        );
        final Uint8List font = _buildFontWithCustomCmap(cmap);
        expect(
          () => FontParser.parse(font),
          throwsA(
            isA<FontParseException>().having(
              (FontParseException e) => e.message,
              'message',
              isNot(contains('too short')),
            ),
          ),
        );
      },
    );

    test(
      '1.4: numSubtables=1 with 11 bytes (1 byte short of 12) throws FontParseException',
      () {
        // 4 + 1*8 = 12 bytes required; providing 11 → bounds check fires.
        final Uint8List cmap = _buildTruncatedCmap(
          numSubtables: 1,
          totalBytes: 11,
        );
        final Uint8List font = _buildFontWithCustomCmap(cmap);
        expect(
          () => FontParser.parse(font),
          throwsA(isA<FontParseException>()),
        );
      },
    );
  });

  // ── 2. テーブルディレクトリの事前バイト数検証 ────────────────────────────────

  group('2. Table directory truncation guard', () {
    test(
      '2.1: numTables=3 with only 47 bytes after offset table throws FontParseException',
      () {
        // Need 3*16=48 bytes; providing 47 → truncation guard fires.
        final Uint8List bytes = Uint8List(12 + 47);
        final ByteData v = ByteData.sublistView(bytes);
        v.setUint32(0, 0x00010000, Endian.big); // TrueType sfVersion
        v.setUint16(4, 3, Endian.big); // numTables = 3
        expect(
          () => FontParser.parse(bytes),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test(
      '2.3: numTables=1 with only 15 bytes after offset table throws FontParseException',
      () {
        // Need 1*16=16 bytes; providing 15 → truncation guard fires.
        final Uint8List bytes = Uint8List(12 + 15);
        final ByteData v = ByteData.sublistView(bytes);
        v.setUint32(0, 0x00010000, Endian.big);
        v.setUint16(4, 1, Endian.big); // numTables = 1
        expect(
          () => FontParser.parse(bytes),
          throwsA(isA<FontParseException>()),
        );
      },
    );
  });

  // ── 3. loca 降順範囲の検出 ───────────────────────────────────────────────────

  group('3. loca descending range guard', () {
    test(
      '3.1: start=100 > end=50 throws FontParseException when rendering glyph',
      () {
        // glyph 0 (notdef): loca[0]=100, loca[1]=100 → empty (start==end) ✓
        // glyph 1 ('A'):   loca[1]=100, loca[2]=50  → descending → exception
        final Uint8List font = _buildFontWithLongLoca(
          locaEntries: <int>[100, 100, 50],
          glyfSize: 200,
        );
        final FontParser parser = FontParser.parse(font);
        expect(
          () => parser.generateGlyphPaths('A', fontSize: 12.0),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test(
      '3.3: start==end (empty glyph) does not throw; glyph is silently skipped',
      () {
        // Both glyphs empty: loca[0]=loca[1]=loca[2]=0 → no exception.
        final Uint8List font = _buildFontWithLongLoca(
          locaEntries: <int>[0, 0, 0],
          glyfSize: 10,
        );
        final FontParser parser = FontParser.parse(font);
        expect(
          () => parser.generateGlyphPaths('A', fontSize: 12.0),
          returnsNormally,
        );
      },
    );

    test(
      '3.4: start=200, end=100 both within glyfSize=210 throws FontParseException',
      () {
        // Both offsets are within glyf bounds but still descending → exception.
        final Uint8List font = _buildFontWithLongLoca(
          locaEntries: <int>[200, 200, 100],
          glyfSize: 210,
        );
        final FontParser parser = FontParser.parse(font);
        expect(
          () => parser.generateGlyphPaths('A', fontSize: 12.0),
          throwsA(isA<FontParseException>()),
        );
      },
    );
  });

  // ── 4. parseCff スコープ付きリーダー ────────────────────────────────────────

  group('4. parseCff scoped reader', () {
    test('4.1: parseCff with scoped reader (offset 0) parses correctly', () {
      final Uint8List bytes = _buildMinimalCffBytes();
      final CffFont cff = parseCff(BinaryReader(bytes));
      expect(cff.glyphCount, equals(2));
      expect(cff.charstrings.length, equals(2));
    });

    test(
      '4.5: CFF table declared length 1 (too small) throws FontParseException',
      () {
        // The CFF table entry's length is falsified to 1 byte.
        // reader.slice(..., 1) limits reads; parseCff throws RangeError, converted
        // to FontParseException by the try-catch in _parseCffFont.
        final Uint8List font = _buildOtfFontWithFalsifiedCffLength(1);
        expect(
          () => FontParser.parse(font),
          throwsA(isA<FontParseException>()),
        );
      },
    );
  });

  // ── 5. loca スコープ付きグリフリーダー ────────────────────────────────────────

  // Builds a minimal TrueType font whose glyph 1 ('A') has a repeat-flag byte
  // that claims a repeat count (100) that inflates the flag list to 101 entries.
  // The glyph's loca range is only 16 bytes, but reading coordinates for
  // 101 flags requires 404 more bytes — overflowing the declared range.
  // The glyf table itself is 300 bytes so reads succeed silently WITHOUT the fix.
  Uint8List buildRepeatFlagOverflowFont() {
    const int glyfSize = 300;
    final Uint8List glyf = Uint8List(glyfSize);
    final ByteData v = ByteData.sublistView(glyf);
    int p = 0;
    v.setInt16(p, 1, Endian.big);
    p += 2; // numberOfContours
    v.setInt16(p, 0, Endian.big);
    p += 2; // xMin
    v.setInt16(p, 0, Endian.big);
    p += 2; // yMin
    v.setInt16(p, 100, Endian.big);
    p += 2; // xMax
    v.setInt16(p, 100, Endian.big);
    p += 2; // yMax
    v.setUint16(p, 0, Endian.big);
    p += 2; // endPtsOfContours[0]=0 (1 point)
    v.setUint16(p, 0, Endian.big);
    p += 2; // instructionLength=0
    glyf[p++] = 0x09; // ON_CURVE | REPEAT_FLAG → inflates to 101 flags
    glyf[p++] = 100; // repeatCount=100
    // p==16; loca declares [0,16); reading coords for 101 flags overflows

    return _assembleFont(<String, Uint8List>{
      'head': _buildHead(indexToLocFormat: 1),
      'hhea': _buildHhea(numHMetrics: 2),
      'maxp': _buildMaxp(numGlyphs: 2),
      'cmap': _buildValidCmap(),
      'hmtx': _buildHmtx(numGlyphs: 2),
      'loca': _buildLongLoca(<int>[0, 0, 16]),
      'glyf': glyf,
    });
  }

  // Builds a minimal TrueType font whose glyph 1 ('A') has 10 points
  // (endPtsOfContours[0]=9) and flags that each require 2-byte coordinate deltas.
  // The loca range (24 bytes) covers only the header+endpoint+flags section;
  // reading the first x-coordinate (10*2=20 bytes needed) overflows the range.
  Uint8List buildEndpointCoordinateOverflowFont() {
    const int glyfSize = 300;
    final Uint8List glyf = Uint8List(glyfSize);
    final ByteData v = ByteData.sublistView(glyf);
    int p = 0;
    v.setInt16(p, 1, Endian.big);
    p += 2; // numberOfContours
    v.setInt16(p, 0, Endian.big);
    p += 2; // xMin
    v.setInt16(p, 0, Endian.big);
    p += 2; // yMin
    v.setInt16(p, 500, Endian.big);
    p += 2; // xMax
    v.setInt16(p, 500, Endian.big);
    p += 2; // yMax
    v.setUint16(p, 9, Endian.big);
    p += 2; // endPtsOfContours[0]=9 (10 points)
    v.setUint16(p, 0, Endian.big);
    p += 2; // instructionLength=0
    for (int i = 0; i < 10; i++) glyf[p++] = 0x00; // flags: 2-byte delta coords
    // p==24; loca declares [0,24); reading x-coords (10*2=20 bytes) overflows

    return _assembleFont(<String, Uint8List>{
      'head': _buildHead(indexToLocFormat: 1),
      'hhea': _buildHhea(numHMetrics: 2),
      'maxp': _buildMaxp(numGlyphs: 2),
      'cmap': _buildValidCmap(),
      'hmtx': _buildHmtx(numGlyphs: 2),
      'loca': _buildLongLoca(<int>[0, 0, 24]),
      'glyf': glyf,
    });
  }

  group('5. loca-scoped glyph reader', () {
    test(
      '5.1: repeat-flag overflow past loca end throws FontParseException',
      () {
        final Uint8List font = buildRepeatFlagOverflowFont();
        final FontParser parser = FontParser.parse(font);
        expect(
          () => parser.generateGlyphPaths('A', fontSize: 12.0),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test(
      '5.2: endpoint index implies coordinate bytes beyond loca end throws FontParseException',
      () {
        final Uint8List font = buildEndpointCoordinateOverflowFont();
        final FontParser parser = FontParser.parse(font);
        expect(
          () => parser.generateGlyphPaths('A', fontSize: 12.0),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test(
      '5.3: valid TrueType font still parses all glyphs correctly after fix',
      () {
        final Uint8List fontBytes = File(
          'test/fixtures/NotoSans-Regular.ttf',
        ).readAsBytesSync();
        final FontParser parser = FontParser.parse(fontBytes);
        final TextPathResult result = parser.generateGlyphPaths(
          'Hello',
          fontSize: 24.0,
        );
        expect(result.glyphs, hasLength(5));
        for (final GlyphPathResult glyph in result.glyphs) {
          expect(glyph.commands, isNotEmpty);
        }
      },
    );
  });
}
