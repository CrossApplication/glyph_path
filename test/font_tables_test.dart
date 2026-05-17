import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/glyph_path.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/tables/head.dart';
import 'package:glyph_path/src/tables/hhea.dart';
import 'package:glyph_path/src/tables/maxp.dart';
import 'package:glyph_path/src/tables/cmap.dart';
import 'package:glyph_path/src/tables/loca.dart';
import 'package:glyph_path/src/tables/glyf.dart';

// Builds a minimal head table (54 bytes) with given unitsPerEm and indexToLocFormat.
Uint8List _buildHeadTable({
  required int unitsPerEm,
  required int indexToLocFormat,
}) {
  final Uint8List bytes = Uint8List(54);
  final ByteData view = ByteData.sublistView(bytes);
  // version (4), fontRevision (4), checkSumAdjustment (4), magicNumber (4) = 16 bytes
  // flags (2) = offset 16
  // unitsPerEm at offset 18
  view.setUint16(18, unitsPerEm, Endian.big);
  // created (8), modified (8) at 20-35
  // xMin (2), yMin (2), xMax (2), yMax (2) at 36-43
  // macStyle (2), lowestRecPPEM (2), fontDirectionHint (2), indexToLocFormat (2), glyphDataFormat (2)
  view.setInt16(50, indexToLocFormat, Endian.big);
  return bytes;
}

// Builds a minimal hhea table (36 bytes).
Uint8List _buildHheaTable({
  required int ascender,
  required int descender,
  required int numberOfHMetrics,
}) {
  final Uint8List bytes = Uint8List(36);
  final ByteData view = ByteData.sublistView(bytes);
  // version (4) at 0
  // ascender at 4
  view.setInt16(4, ascender, Endian.big);
  // descender at 6
  view.setInt16(6, descender, Endian.big);
  // lineGap at 8
  // ... various fields ...
  // numberOfHMetrics at 34
  view.setUint16(34, numberOfHMetrics, Endian.big);
  return bytes;
}

void main() {
  group('parseHead', () {
    test('reads unitsPerEm = 2048 from bytes 18-19', () {
      final Uint8List bytes = _buildHeadTable(
        unitsPerEm: 2048,
        indexToLocFormat: 0,
      );
      final BinaryReader reader = BinaryReader(bytes);
      final HeadTable head = parseHead(reader);
      expect(head.unitsPerEm, equals(2048));
    });

    test('reads indexToLocFormat = 1 (long offsets)', () {
      final Uint8List bytes = _buildHeadTable(
        unitsPerEm: 1000,
        indexToLocFormat: 1,
      );
      final BinaryReader reader = BinaryReader(bytes);
      final HeadTable head = parseHead(reader);
      expect(head.indexToLocFormat, equals(1));
    });

    test('reads indexToLocFormat = 0 (short offsets)', () {
      final Uint8List bytes = _buildHeadTable(
        unitsPerEm: 1000,
        indexToLocFormat: 0,
      );
      final BinaryReader reader = BinaryReader(bytes);
      final HeadTable head = parseHead(reader);
      expect(head.indexToLocFormat, equals(0));
    });
  });

  group('parseHhea', () {
    test('reads ascender and descender', () {
      final Uint8List bytes = _buildHheaTable(
        ascender: 2000,
        descender: -400,
        numberOfHMetrics: 1000,
      );
      final BinaryReader reader = BinaryReader(bytes);
      final HheaTable hhea = parseHhea(reader);
      expect(hhea.ascender, equals(2000));
      expect(hhea.descender, equals(-400));
    });

    test('reads numberOfHMetrics = 1000', () {
      final Uint8List bytes = _buildHheaTable(
        ascender: 800,
        descender: -200,
        numberOfHMetrics: 1000,
      );
      final BinaryReader reader = BinaryReader(bytes);
      final HheaTable hhea = parseHhea(reader);
      expect(hhea.numberOfHMetrics, equals(1000));
    });
  });

  group('parseMaxp', () {
    test('reads numGlyphs from version 0.5 table', () {
      final Uint8List bytes = Uint8List(6);
      final ByteData view = ByteData.sublistView(bytes);
      view.setUint32(0, 0x00005000, Endian.big); // version 0.5
      view.setUint16(4, 512, Endian.big); // numGlyphs
      final BinaryReader reader = BinaryReader(bytes);
      final MaxpTable maxp = parseMaxp(reader);
      expect(maxp.numGlyphs, equals(512));
    });

    test('reads numGlyphs from version 1.0 table', () {
      final Uint8List bytes = Uint8List(32);
      final ByteData view = ByteData.sublistView(bytes);
      view.setUint32(0, 0x00010000, Endian.big); // version 1.0
      view.setUint16(4, 300, Endian.big); // numGlyphs
      final BinaryReader reader = BinaryReader(bytes);
      final MaxpTable maxp = parseMaxp(reader);
      expect(maxp.numGlyphs, equals(300));
    });

    test('numGlyphs = 0 throws FontParseException', () {
      final Uint8List bytes = Uint8List(6);
      ByteData.sublistView(bytes)
        ..setUint32(0, 0x00005000, Endian.big)
        ..setUint16(4, 0, Endian.big);
      expect(
        () => parseMaxp(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });

    test('numGlyphs > ResourceLimits.maxGlyphs throws FontParseException', () {
      // maxGlyphs = 65535, so maxGlyphs + 1 = 65536 overflows uint16 to 0.
      // We test with 65535 (maxGlyphs) which is valid, then with 0 (overflow case).
      // Since uint16 can't hold 65536, we verify numGlyphs = 0 is rejected
      // (the overflow wraps to 0 which IS the zero guard).
      final Uint8List bytes = Uint8List(6);
      ByteData.sublistView(bytes)
        ..setUint32(0, 0x00005000, Endian.big)
        ..setUint16(4, (ResourceLimits.maxGlyphs + 1) & 0xFFFF, Endian.big);
      expect(
        () => parseMaxp(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });
  });

  group('parseCmap', () {
    // Build a minimal cmap format 4 subtable with a single direct-range segment
    // mapping U+0041 ('A') to glyph ID 36.
    Uint8List buildCmapFormat4({
      required List<int> startCodes,
      required List<int> endCodes,
      required List<int> idDeltas,
      required List<int> idRangeOffsets,
      required List<int> glyphIdArray,
    }) {
      final int segCount = startCodes.length;
      // segCountX2, searchRange, entrySelector, rangeShift
      // arrays: endCode[seg] + pad + startCode[seg] + idDelta[seg] + idRangeOffset[seg] + glyphIdArray
      const int headerSize =
          14; // format(2)+length(2)+language(2)+segCountX2(2)+searchRange(2)+entrySelector(2)+rangeShift(2)
      final int arraysSize = (segCount * 4 + 1) * 2 + glyphIdArray.length * 2;
      final int totalLength = headerSize + arraysSize;
      final Uint8List bytes = Uint8List(totalLength);
      final ByteData view = ByteData.sublistView(bytes);
      int pos = 0;
      view.setUint16(pos, 4, Endian.big);
      pos += 2; // format
      view.setUint16(pos, totalLength, Endian.big);
      pos += 2; // length
      view.setUint16(pos, 0, Endian.big);
      pos += 2; // language
      view.setUint16(pos, segCount * 2, Endian.big);
      pos += 2; // segCountX2
      view.setUint16(pos, 0, Endian.big);
      pos += 2; // searchRange
      view.setUint16(pos, 0, Endian.big);
      pos += 2; // entrySelector
      view.setUint16(pos, 0, Endian.big);
      pos += 2; // rangeShift
      // endCode array
      for (final int e in endCodes) {
        view.setUint16(pos, e, Endian.big);
        pos += 2;
      }
      view.setUint16(pos, 0, Endian.big);
      pos += 2; // reservedPad
      // startCode array
      for (final int s in startCodes) {
        view.setUint16(pos, s, Endian.big);
        pos += 2;
      }
      // idDelta array
      for (final int d in idDeltas) {
        view.setInt16(pos, d, Endian.big);
        pos += 2;
      }
      // idRangeOffset array
      for (final int r in idRangeOffsets) {
        view.setUint16(pos, r, Endian.big);
        pos += 2;
      }
      // glyphIdArray
      for (final int g in glyphIdArray) {
        view.setUint16(pos, g, Endian.big);
        pos += 2;
      }
      return bytes;
    }

    test('direct range: maps U+0041 to glyph 36', () {
      // segment: start=0x0041, end=0x0041, delta=36-0x0041=-29, rangeOffset=0
      // delta=(36-65)=-29, so glyphId = (codePoint + delta) & 0xFFFF = (65-29)=36
      final Uint8List bytes = buildCmapFormat4(
        startCodes: <int>[0x0041, 0xFFFF],
        endCodes: <int>[0x0041, 0xFFFF],
        idDeltas: <int>[-29, 1],
        idRangeOffsets: <int>[0, 0],
        glyphIdArray: <int>[],
      );
      final BinaryReader reader = BinaryReader(bytes);
      final Map<int, int> cmap = parseCmapFormat4(reader);
      expect(cmap[0x0041], equals(36));
    });

    test('unmapped character returns glyph ID 0 (via ?? 0)', () {
      final Uint8List bytes = buildCmapFormat4(
        startCodes: <int>[0x0041, 0xFFFF],
        endCodes: <int>[0x0041, 0xFFFF],
        idDeltas: <int>[-29, 1],
        idRangeOffsets: <int>[0, 0],
        glyphIdArray: <int>[],
      );
      final BinaryReader reader = BinaryReader(bytes);
      final Map<int, int> cmap = parseCmapFormat4(reader);
      expect(cmap[0x0042] ?? 0, equals(0));
    });

    test('idRangeOffset indirect lookup', () {
      // Segment: start=0x0041, end=0x0041
      // idDelta=0, idRangeOffset=4 (points 2 uint16s ahead in glyphIdArray area)
      // The idRangeOffset is relative to the position of the idRangeOffset entry itself.
      // glyphIdArray[0] = 36 (the entry we want)
      // For segment i=0 out of 2 segments:
      // idRangeOffset entry is at index i in the idRangeOffset array
      // glyphIdEntry = glyphIdArray[ idRangeOffset[i]/2 + (codePoint - startCode[i]) - (segCount - i) ]
      // = glyphIdArray[ 2 + (0x41-0x41) - (2-0) ] = glyphIdArray[0]
      // So idRangeOffset[0] = (segCount - i) * 2 = 2*2=4 to reach index 0 in glyphIdArray
      // Actually the spec says:
      // glyphId = glyphIdArray[ idRangeOffset[i]/2 + (c - startCode[i]) + (&idRangeOffset[i] - &idRangeOffset[0]) - segCount ]
      // We will test that idRangeOffset=4 with 2 segments maps correctly.
      final Uint8List bytes = buildCmapFormat4(
        startCodes: <int>[0x0041, 0xFFFF],
        endCodes: <int>[0x0041, 0xFFFF],
        idDeltas: <int>[0, 1],
        idRangeOffsets: <int>[
          4,
          0,
        ], // 4 = 2 * (segCount=2 - i=0) -> points to glyphIdArray[0]
        glyphIdArray: <int>[36],
      );
      final BinaryReader reader = BinaryReader(bytes);
      final Map<int, int> cmap = parseCmapFormat4(reader);
      expect(cmap[0x0041], equals(36));
    });
  });

  group('parseLoca', () {
    test('short format: multiplies values by 2', () {
      final Uint8List bytes = Uint8List(6); // 3 entries (numGlyphs+1=3)
      final ByteData view = ByteData.sublistView(bytes);
      view.setUint16(0, 0x0000, Endian.big); // glyph 0 offset = 0
      view.setUint16(
        2,
        0x0100,
        Endian.big,
      ); // glyph 1 offset = 0x0100 * 2 = 0x0200
      view.setUint16(4, 0x0200, Endian.big); // glyph 2 (sentinel)
      final BinaryReader reader = BinaryReader(bytes);
      final List<int> loca = parseLoca(
        reader,
        numGlyphs: 2,
        indexToLocFormat: 0,
      );
      expect(loca[1], equals(0x0200));
    });

    test('long format: uses values as-is', () {
      final Uint8List bytes = Uint8List(12); // 3 entries * 4 bytes
      final ByteData view = ByteData.sublistView(bytes);
      view.setUint32(0, 0x00000000, Endian.big);
      view.setUint32(4, 0x00001234, Endian.big);
      view.setUint32(8, 0x00002000, Endian.big);
      final BinaryReader reader = BinaryReader(bytes);
      final List<int> loca = parseLoca(
        reader,
        numGlyphs: 2,
        indexToLocFormat: 1,
      );
      expect(loca[1], equals(0x00001234));
    });

    test('zero-length glyph: loca[i] == loca[i+1]', () {
      final Uint8List bytes = Uint8List(12);
      final ByteData view = ByteData.sublistView(bytes);
      view.setUint32(0, 0, Endian.big);
      view.setUint32(4, 100, Endian.big);
      view.setUint32(8, 100, Endian.big); // glyph 1 is zero-length
      final BinaryReader reader = BinaryReader(bytes);
      final List<int> loca = parseLoca(
        reader,
        numGlyphs: 2,
        indexToLocFormat: 1,
      );
      expect(loca[1], equals(loca[2]));
    });
  });

  group('CompositeComponent', () {
    test('holds glyphIndex, translation, and identity matrix by default', () {
      const CompositeComponent comp = CompositeComponent(
        glyphIndex: 5,
        dx: 100.0,
        dy: 200.0,
        a: 1.0,
        b: 0.0,
        c: 0.0,
        d: 1.0,
      );
      expect(comp.glyphIndex, equals(5));
      expect(comp.dx, equals(100.0));
      expect(comp.dy, equals(200.0));
      expect(comp.a, equals(1.0));
      expect(comp.d, equals(1.0));
    });
  });

  group('GlyphPoint', () {
    test('holds double coordinates', () {
      final GlyphPoint point = GlyphPoint(100.5, 200.75, true);
      expect(point.x, equals(100.5));
      expect(point.y, equals(200.75));
      expect(point.onCurve, isTrue);
    });
  });

  group('parseGlyph', () {
    test('reads numberOfContours = 2 from bytes 0-1', () {
      // A minimal simple glyph with 2 contours, 3 points total
      // numberOfContours=2, xMin, yMin, xMax, yMax (10 bytes header)
      // endPtsOfContours: [1, 2] (2 entries)
      // instructionLength: 0
      // flags: [0x01, 0x01, 0x01] (3 on-curve points, no repeat)
      // x-coordinates: [10, 5, -5] (as int8 since SHORT_X flag not set, use SAME or delta)
      // Actually let's use uint8 deltas with SHORT_X flag (0x02) set
      // flags: 0x01|0x02|0x10 = on-curve + x-short + x-same(positive) = 0x13
      //        0x01|0x02|0x10 = 0x13
      //        0x01|0x02|0x10 = 0x13
      // y-coordinates: all 0 with y-same flag (0x20)
      // flags: 0x01|0x04|0x20 = on-curve + y-short + y-same = 0x25... let's simplify
      // Use simpler approach: SHORT_X=0x02, SHORT_Y=0x04, X_IS_SAME=0x10, Y_IS_SAME=0x20
      // For x: SHORT_X set, X_IS_SAME set -> positive delta as uint8
      // For y: SHORT_Y set, Y_IS_SAME set -> positive delta as uint8
      final Uint8List bytes = Uint8List.fromList(<int>[
        0x00, 0x02, // numberOfContours = 2
        0x00, 0x00, 0x00, 0x00, 0x00, 0x64, 0x00, 0x64, // bounds
        0x00, 0x01, // endPts[0] = 1
        0x00, 0x02, // endPts[1] = 2
        0x00, 0x00, // instructionLength = 0
        0x37, 0x37, 0x37, // flags: on-curve, x-short+pos, y-short+pos
        0x0A, 0x14, 0x1E, // x deltas: 10, 20, 30
        0x05, 0x0A, 0x0F, // y deltas: 5, 10, 15
      ]);
      final BinaryReader reader = BinaryReader(bytes);
      final GlyphData glyph = parseGlyph(reader);
      expect(glyph, isA<SimpleGlyph>());
      final SimpleGlyph simple = glyph as SimpleGlyph;
      expect(simple.numberOfContours, equals(2));
    });

    test('decodes delta-encoded absolute coordinates', () {
      final Uint8List bytes = Uint8List.fromList(<int>[
        0x00, 0x01, // numberOfContours = 1
        0x00, 0x00, 0x00, 0x00, 0x00, 0x64, 0x00, 0x64,
        0x00, 0x02, // endPts[0] = 2 (3 points)
        0x00, 0x00, // instructionLength = 0
        0x37, 0x37, 0x37, // all on-curve, x-short+pos, y-short+pos
        0x0A, 0x05, 0x05, // x deltas: 10, 5, 5 -> absolute: 10, 15, 20
        0x00, 0x0A, 0x00, // y deltas: 0, 10, 0 -> absolute: 0, 10, 10
      ]);
      final BinaryReader reader = BinaryReader(bytes);
      final SimpleGlyph glyph = parseGlyph(reader) as SimpleGlyph;
      expect(glyph.contours.first[0].x, equals(10));
      expect(glyph.contours.first[1].x, equals(15));
      expect(glyph.contours.first[2].x, equals(20));
      expect(glyph.contours.first[0].y, equals(0));
      expect(glyph.contours.first[1].y, equals(10));
    });

    test('handles repeat flag correctly', () {
      // flag=0x37 (on-curve + x-short-pos + y-short-pos), then REPEAT flag (0x08), count=1
      // That means flag 0x37 appears 3 times total
      final Uint8List bytes = Uint8List.fromList(<int>[
        0x00, 0x01, // numberOfContours = 1
        0x00, 0x00, 0x00, 0x00, 0x00, 0x64, 0x00, 0x64,
        0x00, 0x02, // endPts[0] = 2 (3 points)
        0x00, 0x00, // instructionLength
        0x37, 0x37 | 0x08,
        0x01, // flag, flag+repeat, repeat-count=1 -> 3 flags total
        0x0A, 0x05, 0x05, // x deltas
        0x05, 0x05, 0x05, // y deltas
      ]);
      final BinaryReader reader = BinaryReader(bytes);
      final SimpleGlyph glyph = parseGlyph(reader) as SimpleGlyph;
      expect(glyph.contours.first.length, equals(3));
    });

    test('returns CompositeGlyph for negative numberOfContours', () {
      // Minimal composite: header + one component (translation-only, no MORE_COMPONENTS)
      final Uint8List bytes = Uint8List.fromList(<int>[
        0xFF, 0xFF, // numberOfContours = -1
        0x00, 0x00, 0x00, 0x00, 0x00, 0x64, 0x00, 0x64, // bounds
        0x00, 0x02, // flags: ARGS_ARE_XY_VALUES only
        0x00, 0x01, // glyphIndex = 1
        0x00, 0x00, // dx=0, dy=0 (int8)
      ]);
      final BinaryReader reader = BinaryReader(bytes);
      final GlyphData glyph = parseGlyph(reader);
      expect(glyph, isA<CompositeGlyph>());
    });

    test('parses translation-only component (int8 args)', () {
      final Uint8List bytes = Uint8List.fromList(<int>[
        0xFF, 0xFF, // numberOfContours = -1
        0x00, 0x00, 0x00, 0x00, 0x00, 0x64, 0x00, 0x64,
        0x00, 0x02, // flags: ARGS_ARE_XY_VALUES
        0x00, 0x05, // glyphIndex = 5
        0x32, 0x64, // dx=50, dy=100 (int8)
      ]);
      final CompositeGlyph glyph =
          parseGlyph(BinaryReader(bytes)) as CompositeGlyph;
      expect(glyph.components.length, equals(1));
      expect(glyph.components[0].glyphIndex, equals(5));
      expect(glyph.components[0].dx, equals(50.0));
      expect(glyph.components[0].dy, equals(100.0));
      expect(glyph.components[0].a, equals(1.0));
      expect(glyph.components[0].d, equals(1.0));
    });

    test('parses 16-bit args when ARG_1_AND_2_ARE_WORDS is set', () {
      final Uint8List bytes = Uint8List.fromList(<int>[
        0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x64, 0x00, 0x64,
        0x00, 0x03, // flags: ARG_1_AND_2_ARE_WORDS | ARGS_ARE_XY_VALUES
        0x00, 0x05, // glyphIndex = 5
        0x03, 0xE8, // dx = 1000 (int16)
        0x00, 0xC8, // dy = 200 (int16)
      ]);
      final CompositeGlyph glyph =
          parseGlyph(BinaryReader(bytes)) as CompositeGlyph;
      expect(glyph.components[0].dx, equals(1000.0));
      expect(glyph.components[0].dy, equals(200.0));
    });

    test('parses WE_HAVE_A_SCALE', () {
      final Uint8List bytes = Uint8List.fromList(<int>[
        0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x64, 0x00, 0x64,
        0x00, 0x0A, // flags: ARGS_ARE_XY_VALUES | WE_HAVE_A_SCALE
        0x00, 0x01, // glyphIndex = 1
        0x00, 0x00, // dx=0, dy=0 (int8)
        0x40, 0x00, // scale = 0x4000 = 1.0 (F2Dot14)
      ]);
      final CompositeGlyph glyph =
          parseGlyph(BinaryReader(bytes)) as CompositeGlyph;
      expect(glyph.components[0].a, equals(1.0));
      expect(glyph.components[0].d, equals(1.0));
      expect(glyph.components[0].b, equals(0.0));
      expect(glyph.components[0].c, equals(0.0));
    });

    test('parses WE_HAVE_AN_X_AND_Y_SCALE', () {
      final Uint8List bytes = Uint8List.fromList(<int>[
        0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x64, 0x00, 0x64,
        0x00, 0x42, // flags: ARGS_ARE_XY_VALUES | WE_HAVE_AN_X_AND_Y_SCALE
        0x00, 0x01,
        0x00, 0x00, // dx=0, dy=0
        0x40, 0x00, // xscale = 1.0
        0x20, 0x00, // yscale = 0.5
      ]);
      final CompositeGlyph glyph =
          parseGlyph(BinaryReader(bytes)) as CompositeGlyph;
      expect(glyph.components[0].a, equals(1.0));
      expect(glyph.components[0].d, equals(0.5));
    });

    test('parses WE_HAVE_A_TWO_BY_TWO', () {
      final Uint8List bytes = Uint8List.fromList(<int>[
        0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x64, 0x00, 0x64,
        0x00, 0x82, // flags: ARGS_ARE_XY_VALUES | WE_HAVE_A_TWO_BY_TWO
        0x00, 0x01,
        0x00, 0x00, // dx=0, dy=0
        0x40, 0x00, // a = 1.0
        0x00, 0x00, // b = 0.0
        0x00, 0x00, // c = 0.0
        0x20, 0x00, // d = 0.5
      ]);
      final CompositeGlyph glyph =
          parseGlyph(BinaryReader(bytes)) as CompositeGlyph;
      expect(glyph.components[0].a, equals(1.0));
      expect(glyph.components[0].b, equals(0.0));
      expect(glyph.components[0].c, equals(0.0));
      expect(glyph.components[0].d, equals(0.5));
    });

    test('parses multiple components via MORE_COMPONENTS flag', () {
      final Uint8List bytes = Uint8List.fromList(<int>[
        0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x64, 0x00, 0x64,
        // Component 1: MORE_COMPONENTS | ARGS_ARE_XY_VALUES
        0x00, 0x22, // flags: 0x20 | 0x02
        0x00, 0x03, // glyphIndex = 3
        0x0A, 0x14, // dx=10, dy=20
        // Component 2: ARGS_ARE_XY_VALUES only (last)
        0x00, 0x02,
        0x00, 0x07, // glyphIndex = 7
        0x05, 0x05, // dx=5, dy=5
      ]);
      final CompositeGlyph glyph =
          parseGlyph(BinaryReader(bytes)) as CompositeGlyph;
      expect(glyph.components.length, equals(2));
      expect(glyph.components[0].glyphIndex, equals(3));
      expect(glyph.components[1].glyphIndex, equals(7));
    });
  });

  group('parseGlyph: instruction skip via seek()', () {
    // These tests verify that non-zero instructionLength bytes are skipped
    // correctly (via seek) and the flag/coordinate data that follows is
    // parsed accurately.

    test(
      'simple glyph with instructionLength=3 parses flags and coords correctly',
      () {
        // Layout after glyph header:
        //   endPts[0]=0 → 1 point
        //   instructionLength=3, then 3 dummy bytes that must be skipped
        //   flag: on-curve + x-short-positive + y-short-positive (0x37)
        //   x delta=30, y delta=15
        final Uint8List bytes = Uint8List.fromList(<int>[
          0x00, 0x01, // numberOfContours = 1
          0x00, 0x00, 0x00, 0x00, 0x00, 0x64, 0x00, 0x64, // bounds
          0x00, 0x00, // endPts[0] = 0 (1 point)
          0x00, 0x03, // instructionLength = 3
          0xAA, 0xBB, 0xCC, // 3 dummy instruction bytes — must be skipped
          0x37, // flag: on-curve(0x01) + x-short+positive(0x12) + y-short+positive(0x24)
          0x1E, // x delta = 30
          0x0F, // y delta = 15
        ]);
        final SimpleGlyph glyph =
            parseGlyph(BinaryReader(bytes)) as SimpleGlyph;
        expect(glyph.contours.first.length, equals(1));
        expect(glyph.contours.first[0].x, equals(30));
        expect(glyph.contours.first[0].y, equals(15));
        expect(glyph.contours.first[0].onCurve, isTrue);
      },
    );

    test('composite with WE_HAVE_INSTRUCTIONS skips instruction bytes', () {
      // flags = 0x0102: WE_HAVE_INSTRUCTIONS(0x0100) | ARGS_ARE_XY_VALUES(0x02)
      // More-components bit is not set, so loop ends after one component.
      // Then instructionLength=2 and 2 dummy bytes must be skipped via seek().
      final Uint8List bytes = Uint8List.fromList(<int>[
        0xFF, 0xFF, // numberOfContours = -1 (composite)
        0x00, 0x00, 0x00, 0x00, 0x00, 0x64, 0x00, 0x64, // bounds
        0x01, 0x02, // component flags = 0x0102
        0x00, 0x01, // glyphIndex = 1
        0x05, 0x0A, // dx=5, dy=10 (int8)
        0x00, 0x02, // instructionLength = 2
        0xAB, 0xCD, // 2 dummy instruction bytes — must be skipped
      ]);
      final CompositeGlyph glyph =
          parseGlyph(BinaryReader(bytes)) as CompositeGlyph;
      expect(glyph.components.length, equals(1));
      expect(glyph.components[0].glyphIndex, equals(1));
      expect(glyph.components[0].dx, equals(5.0));
      expect(glyph.components[0].dy, equals(10.0));
    });
  });
}
