import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/font_parser.dart';

// Builds a minimal 74-byte OS/2 table with the given values.
Uint8List _buildOs2Table({
  int fsSelection = 0x00,
  int sTypoAscender = 800,
  int sTypoDescender = -200,
  int sTypoLineGap = 0,
}) {
  final Uint8List b = Uint8List(74);
  final ByteData v = ByteData.sublistView(b);
  v.setUint16(62, fsSelection, Endian.big); // fsSelection at OpenType offset 62
  v.setInt16(68, sTypoAscender, Endian.big);
  v.setInt16(70, sTypoDescender, Endian.big);
  v.setInt16(72, sTypoLineGap, Endian.big);
  return b;
}

// Builds a minimal TrueType font binary with an optional OS/2 table.
// hhea.ascender = hheaAscender, hhea.descender = hheaDescender
Uint8List _buildFontWithOs2({
  int hheaAscender = 800,
  int hheaDescender = -200,
  Uint8List? os2Bytes,
}) {
  const int unitsPerEm = 1000;
  final Map<String, Uint8List> tableData = <String, Uint8List>{};

  // head (54 bytes)
  {
    final Uint8List b = Uint8List(54);
    final ByteData v = ByteData.sublistView(b);
    v.setUint32(0, 0x00010000, Endian.big);
    v.setUint32(12, 0x5F0F3CF5, Endian.big);
    v.setUint16(18, unitsPerEm, Endian.big);
    v.setInt16(50, 0, Endian.big); // indexToLocFormat = short
    tableData['head'] = b;
  }

  // hhea (36 bytes)
  {
    final Uint8List b = Uint8List(36);
    final ByteData v = ByteData.sublistView(b);
    v.setUint32(0, 0x00010000, Endian.big);
    v.setInt16(4, hheaAscender, Endian.big);
    v.setInt16(6, hheaDescender, Endian.big);
    v.setUint16(34, 2, Endian.big); // numberOfHMetrics
    tableData['hhea'] = b;
  }

  // maxp (6 bytes, v0.5)
  {
    final Uint8List b = Uint8List(6);
    final ByteData v = ByteData.sublistView(b);
    v.setUint32(0, 0x00005000, Endian.big);
    v.setUint16(4, 2, Endian.big); // numGlyphs
    tableData['maxp'] = b;
  }

  // cmap (format 4, U+0041 → glyph 1)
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
    pos += 2; // platformID
    v.setUint16(pos, 1, Endian.big);
    pos += 2; // encodingID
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
    v.setUint16(pos, 0x0041, Endian.big);
    pos += 2; // endCode[0]
    v.setUint16(pos, 0xFFFF, Endian.big);
    pos += 2; // endCode[1]
    v.setUint16(pos, 0, Endian.big);
    pos += 2; // reservedPad
    v.setUint16(pos, 0x0041, Endian.big);
    pos += 2; // startCode[0]
    v.setUint16(pos, 0xFFFF, Endian.big);
    pos += 2; // startCode[1]
    v.setInt16(pos, 1 - 0x41, Endian.big);
    pos += 2; // idDelta[0]
    v.setInt16(pos, 1, Endian.big);
    pos += 2; // idDelta[1]
    v.setUint16(pos, 0, Endian.big);
    pos += 2;
    v.setUint16(pos, 0, Endian.big);
    tableData['cmap'] = b;
  }

  // glyf (simple triangle glyph for glyph 1)
  {
    final List<int> bytes = <int>[
      0x00, 0x01, // numberOfContours = 1
      0x00, 0x00, 0x00, 0x00, 0x03, 0xE8, 0x03, 0xE8, // bounds
      0x00, 0x02, // endPtsOfContours[0] = 2
      0x00, 0x00, // instructionLength = 0
      0x37, 0x37, 0x37, // flags
      0x00, 0x64, 0x64, // x coords
      0x00, 0x64, 0x00, // y coords
    ];
    Uint8List glyfBytes = Uint8List.fromList(bytes);
    if (glyfBytes.length % 2 != 0) {
      glyfBytes = Uint8List.fromList(<int>[...glyfBytes, 0]);
    }
    tableData['glyf'] = glyfBytes;
  }

  // loca (short format, 3 entries)
  {
    final int glyfLen = tableData['glyf']!.length;
    final Uint8List b = Uint8List(6);
    final ByteData v = ByteData.sublistView(b);
    v.setUint16(0, 0, Endian.big);
    v.setUint16(2, 0, Endian.big); // notdef empty
    v.setUint16(4, glyfLen ~/ 2, Endian.big);
    tableData['loca'] = b;
  }

  // hmtx
  {
    final Uint8List b = Uint8List(8);
    final ByteData v = ByteData.sublistView(b);
    v.setUint16(0, 500, Endian.big);
    v.setUint16(4, 600, Endian.big);
    tableData['hmtx'] = b;
  }

  if (os2Bytes != null) {
    tableData['OS/2'] = os2Bytes;
  }

  final List<String> tableNames = <String>[...tableData.keys.toList()..sort()];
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
    final List<int> tag = name.codeUnits;
    font[dirPos] = tag[0];
    font[dirPos + 1] = tag[1];
    font[dirPos + 2] = tag[2];
    font[dirPos + 3] = tag[3];
    fontView.setUint32(dirPos + 4, 0, Endian.big);
    fontView.setUint32(dirPos + 8, tableOffsets[name]!, Endian.big);
    fontView.setUint32(dirPos + 12, tableData[name]!.length, Endian.big);
    dirPos += 16;
  }

  for (final String name in tableNames) {
    final int offset = tableOffsets[name]!;
    final Uint8List data = tableData[name]!;
    font.setRange(offset, offset + data.length, data);
  }

  return font;
}

void main() {
  group('OS/2 metric resolution', () {
    test('USE_TYPO_METRICS set: Font.ascender returns sTypoAscender', () {
      final Font font = Font.parse(
        _buildFontWithOs2(
          hheaAscender: 800,
          hheaDescender: -200,
          os2Bytes: _buildOs2Table(
            fsSelection: 0x80, // USE_TYPO_METRICS bit set
            sTypoAscender: 900,
            sTypoDescender: -100,
            sTypoLineGap: 50,
          ),
        ),
      );
      expect(font.ascender, equals(900.0));
      expect(font.descender, equals(-100.0));
      expect(font.lineGap, equals(50.0));
    });

    test('USE_TYPO_METRICS unset: Font.ascender returns hhea.ascender', () {
      final Font font = Font.parse(
        _buildFontWithOs2(
          hheaAscender: 800,
          hheaDescender: -200,
          os2Bytes: _buildOs2Table(
            fsSelection: 0x00, // USE_TYPO_METRICS bit not set
            sTypoAscender: 900,
            sTypoDescender: -100,
            sTypoLineGap: 50,
          ),
        ),
      );
      expect(font.ascender, equals(800.0));
      expect(font.descender, equals(-200.0));
      expect(font.lineGap, equals(0.0));
    });

    test(
      'OS/2 table < 74 bytes (corrupt): Font.parse succeeds, ascender == hhea.ascender',
      () {
        final Uint8List corruptOs2 = Uint8List(10); // too short
        final Font font = Font.parse(
          _buildFontWithOs2(
            hheaAscender: 800,
            hheaDescender: -200,
            os2Bytes: corruptOs2,
          ),
        );
        expect(font.ascender, equals(800.0));
        expect(font.descender, equals(-200.0));
      },
    );
  });
}
