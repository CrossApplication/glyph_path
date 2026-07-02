import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/font_header.dart';
import 'package:glyph_path/src/tables/cff.dart';
import 'package:glyph_path/src/path_commands.dart';

// Builds a minimal CFF binary (53 bytes):
//   Header + Name INDEX ("Test") + Top DICT INDEX + String INDEX + Global Subr INDEX
//   + charset (format 0, 1 SID) + CharStrings INDEX (2 glyphs)
//
// Glyph 0 (.notdef): empty — just endchar (0x0E)
// Glyph 1: rmoveto(0,0) rlineto(100,0) rlineto(0,100) endchar
//          → triangle with on-curve points at (0,0), (100,0), (100,100)
//
// Offsets (0-based):
//   0  : Header (4 bytes)
//   4  : Name INDEX (9 bytes)
//   13 : Top DICT INDEX (16 bytes) — charset=33, CharStrings=36, Private=(0,0)
//   29 : String INDEX (2 bytes, count=0)
//   31 : Global Subr INDEX (2 bytes, count=0)
//   33 : charset (3 bytes, format=0, SID=36)
//   36 : CharStrings INDEX (17 bytes, count=2)
Uint8List buildMinimalCff() {
  return Uint8List.fromList(<int>[
    // Header
    0x01, 0x00, 0x04, 0x01,
    // Name INDEX (count=1, offSize=1, offsets=[1,5], data="Test")
    0x00, 0x01, 0x01, 0x01, 0x05, 0x54, 0x65, 0x73, 0x74,
    // Top DICT INDEX (count=1, offSize=1, offsets=[1,12], 11 bytes of DICT)
    0x00, 0x01, 0x01, 0x01, 0x0C,
    //   charset=33 (0x21), key 0x0F
    0x1C, 0x00, 0x21, 0x0F,
    //   CharStrings=36 (0x24), key 0x11
    0x1C, 0x00, 0x24, 0x11,
    //   Private: size=0, offset=0, key 0x12
    0x8B, 0x8B, 0x12,
    // String INDEX (count=0)
    0x00, 0x00,
    // Global Subr INDEX (count=0)
    0x00, 0x00,
    // charset: format=0, 1 SID (glyph1 → SID 36)
    0x00, 0x00, 0x24,
    // CharStrings INDEX (count=2, offSize=1, offsets=[1,2,12])
    0x00, 0x02, 0x01, 0x01, 0x02, 0x0C,
    //   glyph0: endchar
    0x0E,
    //   glyph1: 0 0 rmoveto  100 0 rlineto  0 100 rlineto  endchar
    0x8B, 0x8B, 0x15, 0xEF, 0x8B, 0x05, 0x8B, 0xEF, 0x05, 0x0E,
  ]);
}

// Builds a CFF with a Private DICT encoding defaultWidthX=200, nominalWidthX=150.
//
// Layout (59 bytes total):
//   0-3  : Header
//   4-12 : Name INDEX ("Test")
//   13-28: Top DICT INDEX — charset=33, CharStrings=36, Private=(6, 53)
//   29-30: String INDEX (empty)
//   31-32: Global Subr INDEX (empty)
//   33-35: charset
//   36-52: CharStrings INDEX (same 2 glyphs as buildMinimalCff)
//   53-58: Private DICT [200 defaultWidthX 150 nominalWidthX]
Uint8List buildCffWithPrivateDict() {
  return Uint8List.fromList(<int>[
    // Header
    0x01, 0x00, 0x04, 0x01,
    // Name INDEX
    0x00, 0x01, 0x01, 0x01, 0x05, 0x54, 0x65, 0x73, 0x74,
    // Top DICT INDEX (count=1, offSize=1, offsets=[1,12])
    0x00, 0x01, 0x01, 0x01, 0x0C,
    //   charset=33, key 0x0F
    0x1C, 0x00, 0x21, 0x0F,
    //   CharStrings=36, key 0x11
    0x1C, 0x00, 0x24, 0x11,
    //   Private: size=6 (0x91=145=6+139), offset=53 (0xC0=192=53+139), key 0x12
    0x91, 0xC0, 0x12,
    // String INDEX (empty)
    0x00, 0x00,
    // Global Subr INDEX (empty)
    0x00, 0x00,
    // charset: format=0, 1 SID
    0x00, 0x00, 0x24,
    // CharStrings INDEX (identical to buildMinimalCff)
    0x00, 0x02, 0x01, 0x01, 0x02, 0x0C,
    0x0E,
    0x8B, 0x8B, 0x15, 0xEF, 0x8B, 0x05, 0x8B, 0xEF, 0x05, 0x0E,
    // Private DICT at offset 53 (6 bytes):
    //   200 → [0xF7, 0x5C], key 20 (defaultWidthX)
    //   150 → [0xF7, 0x2A], key 21 (nominalWidthX)
    0xF7, 0x5C, 0x14, 0xF7, 0x2A, 0x15,
  ]);
}

/// Builds a minimal CFF where the Top DICT data is exactly one byte: [lastByte].
///
/// When [lastByte] is 28 (0x1C), 29 (0x1D), or in the range 247–254 (0xF7–0xFE),
/// the DICT parser must read one or more following bytes that don't exist,
/// triggering a bounds violation.
Uint8List _buildCffTruncatedTopDict(int lastByte) => Uint8List.fromList(<int>[
  // Header: major=1, minor=0, hdrSize=4, offSize=1
  0x01, 0x00, 0x04, 0x01,
  // Name INDEX: count=1, offSize=1, offsets=[1,5], data="Test"
  0x00, 0x01, 0x01, 0x01, 0x05, 0x54, 0x65, 0x73, 0x74,
  // Top DICT INDEX: count=1, offSize=1, offsets=[1,2], data=[lastByte]
  0x00, 0x01, 0x01, 0x01, 0x02, lastByte,
]);

/// Builds a CFF where the Private DICT referenced by the Top DICT is exactly
/// one byte: [lastByte].
///
/// The Top DICT declares Private=(size=1, offset=53). The byte at offset 53 is
/// [lastByte]. If [lastByte] is 28, 29, or 247–254, [_parsePrivateDict]
/// attempts to read past the end of the 1-byte data slice.
Uint8List _buildCffTruncatedPrivateDict(int lastByte) => Uint8List.fromList(
  <int>[
    // Header
    0x01, 0x00, 0x04, 0x01,
    // Name INDEX: count=1, offSize=1, offsets=[1,5], data="Test"
    0x00, 0x01, 0x01, 0x01, 0x05, 0x54, 0x65, 0x73, 0x74,
    // Top DICT INDEX: count=1, offSize=1, offsets=[1,12] (11-byte data)
    0x00, 0x01, 0x01, 0x01, 0x0C,
    //   charset=33 (0x21), key 0x0F
    0x1C, 0x00, 0x21, 0x0F,
    //   CharStrings=36 (0x24), key 0x11
    0x1C, 0x00, 0x24, 0x11,
    //   Private: size=1 (0x8C=140=1+139), offset=53 (0xC0=192=53+139), key 0x12
    0x8C, 0xC0, 0x12,
    // String INDEX (empty)
    0x00, 0x00,
    // Global Subr INDEX (empty)
    0x00, 0x00,
    // charset: format=0, 1 SID (glyph1 → SID 36)
    0x00, 0x00, 0x24,
    // CharStrings INDEX: count=2, offSize=1, offsets=[1,2,12]
    0x00, 0x02, 0x01, 0x01, 0x02, 0x0C,
    0x0E, // glyph0: endchar
    0x8B, 0x8B, 0x15, 0xEF, 0x8B, 0x05, 0x8B, 0xEF, 0x05, 0x0E, // glyph1
    // Private DICT at offset 53: exactly 1 byte
    lastByte,
  ],
);

/// Builds a minimal CFF binary whose Top DICT INDEX contains exactly
/// [dictData] as its only entry (no further structure is needed, since
/// [_parseTopDict] is invoked immediately after the Top DICT INDEX is read).
Uint8List _buildCffTopDictOnly(List<int> dictData) {
  final int totalLen = dictData.length;
  final int offSize = (1 + totalLen) > 255 ? 2 : 1;
  List<int> encodeOffset(int value) =>
      offSize == 1 ? <int>[value] : <int>[(value >> 8) & 0xFF, value & 0xFF];

  return Uint8List.fromList(<int>[
    // Header
    0x01, 0x00, 0x04, 0x01,
    // Name INDEX
    0x00, 0x01, 0x01, 0x01, 0x05, 0x54, 0x65, 0x73, 0x74,
    // Top DICT INDEX: count=1, offSize, offsets=[1, 1+len], data
    0x00, 0x01, offSize,
    ...encodeOffset(1),
    ...encodeOffset(1 + totalLen),
    ...dictData,
  ]);
}

/// Builds a minimal CFF binary whose Private DICT (referenced by the Top
/// DICT's Private operator) contains exactly [privateData].
///
/// Fixed layout: Header(4) + Name INDEX(9) + Top DICT INDEX(20, 15-byte
/// data using shortint encoding throughout) + String INDEX(2) + Global Subr
/// INDEX(2) + charset(3) + CharStrings INDEX(17, 2 glyphs) + Private DICT.
/// CharStrings absolute offset = 40; Private DICT absolute offset = 57.
Uint8List _buildCffWithPrivateDictData(List<int> privateData) {
  final List<int> topDictData = <int>[
    0x1C, 0x00, 0x21, 0x0F, // charset = 33
    0x1C, 0x00, 0x28, 0x11, // CharStrings = 40
    0x1C, (privateData.length >> 8) & 0xFF, privateData.length & 0xFF,
    0x1C, 0x00, 0x39, // Private offset = 57
    0x12, // Private key
  ];
  return Uint8List.fromList(<int>[
    // Header
    0x01, 0x00, 0x04, 0x01,
    // Name INDEX
    0x00, 0x01, 0x01, 0x01, 0x05, 0x54, 0x65, 0x73, 0x74,
    // Top DICT INDEX: count=1, offSize=1, offsets=[1,16]
    0x00, 0x01, 0x01, 0x01, 0x10,
    ...topDictData,
    // String INDEX (empty)
    0x00, 0x00,
    // Global Subr INDEX (empty)
    0x00, 0x00,
    // charset: format=0, 1 SID
    0x00, 0x00, 0x24,
    // CharStrings INDEX (2 glyphs, identical to buildMinimalCff)
    0x00, 0x02, 0x01, 0x01, 0x02, 0x0C,
    0x0E,
    0x8B, 0x8B, 0x15, 0xEF, 0x8B, 0x05, 0x8B, 0xEF, 0x05, 0x0E,
    // Private DICT data
    ...privateData,
  ]);
}

void main() {
  group('parseCff', () {
    test('returns CffFont with glyphCount = 2', () {
      final Uint8List bytes = buildMinimalCff();
      final BinaryReader reader = BinaryReader(bytes);
      final CffFont cff = parseCff(reader);
      expect(cff.glyphCount, equals(2));
    });

    test('glyph 0 charstring is 1 byte (just endchar)', () {
      final Uint8List bytes = buildMinimalCff();
      final BinaryReader reader = BinaryReader(bytes);
      final CffFont cff = parseCff(reader);
      expect(cff.charstrings[0], equals(<int>[0x0E]));
    });

    test('glyph 1 charstring has 10 bytes', () {
      final Uint8List bytes = buildMinimalCff();
      final BinaryReader reader = BinaryReader(bytes);
      final CffFont cff = parseCff(reader);
      expect(cff.charstrings[1].length, equals(10));
    });

    test('glyph 1 charstring bytes are exact (bulk copy correctness)', () {
      final CffFont cff = parseCff(BinaryReader(buildMinimalCff()));
      // 0 0 rmoveto  100 0 rlineto  0 100 rlineto  endchar
      expect(
        cff.charstrings[1],
        equals(<int>[
          0x8B, 0x8B, 0x15, // 0 0 rmoveto
          0xEF, 0x8B, 0x05, // 100 0 rlineto
          0x8B, 0xEF, 0x05, // 0 100 rlineto
          0x0E, // endchar
        ]),
      );
    });

    test('reads defaultWidthX from Private DICT', () {
      final CffFont cff = parseCff(BinaryReader(buildCffWithPrivateDict()));
      expect(cff.defaultWidthX, equals(200));
    });

    test('reads nominalWidthX from Private DICT', () {
      final CffFont cff = parseCff(BinaryReader(buildCffWithPrivateDict()));
      expect(cff.nominalWidthX, equals(150));
    });
  });

  group('interpretCharstring', () {
    test('rmoveto emits MoveTo command', () {
      // 0 0 rmoveto endchar → MoveTo(0, 0), ClosePath
      final List<int> cs = <int>[0x8B, 0x8B, 0x15, 0x0E];
      final List<PathCommand> commands = interpretCharstring(cs, 1.0, 0.0);
      expect(commands.whereType<MoveTo>(), isNotEmpty);
      final MoveTo mt = commands.whereType<MoveTo>().first;
      expect(mt.x, closeTo(0.0, 0.001));
      expect(mt.y, closeTo(0.0, 0.001));
    });

    test('rlineto emits LineTo command', () {
      // 0 0 rmoveto  100 0 rlineto  endchar
      final List<int> cs = <int>[0x8B, 0x8B, 0x15, 0xEF, 0x8B, 0x05, 0x0E];
      final List<PathCommand> commands = interpretCharstring(cs, 1.0, 0.0);
      expect(commands.whereType<LineTo>(), isNotEmpty);
      final LineTo lt = commands.whereType<LineTo>().first;
      expect(lt.x, closeTo(100.0, 0.001));
      expect(lt.y, closeTo(0.0, 0.001));
    });

    test('rrcurveto emits CubicTo command', () {
      // 0 0 rmoveto  10 20 30 40 50 60 rrcurveto  endchar
      // 10 = 0x8B+10-0 ... actually 10+139=149=0x95
      // 20=159=0x9F, 30=169=0xA9, 40=179=0xB3, 50=189=0xBD, 60=199=0xC7
      final List<int> cs = <int>[
        0x8B, 0x8B, 0x15, // 0 0 rmoveto
        0x95, 0x9F, 0xA9, 0xB3, 0xBD, 0xC7, 0x08, // 10 20 30 40 50 60 rrcurveto
        0x0E,
      ];
      final List<PathCommand> commands = interpretCharstring(cs, 1.0, 0.0);
      expect(commands.whereType<CubicTo>(), isNotEmpty);
      final CubicTo ct = commands.whereType<CubicTo>().first;
      expect(ct.control1X, closeTo(10.0, 0.001));
      expect(ct.control1Y, closeTo(20.0, 0.001));
      expect(ct.control2X, closeTo(40.0, 0.001)); // 10+30
      expect(ct.control2Y, closeTo(60.0, 0.001)); // 20+40
      expect(ct.x, closeTo(90.0, 0.001)); // 10+30+50
      expect(ct.y, closeTo(120.0, 0.001)); // 20+40+60
    });

    test('endchar closes the path', () {
      final List<int> cs = <int>[0x8B, 0x8B, 0x15, 0x0E];
      final List<PathCommand> commands = interpretCharstring(cs, 1.0, 0.0);
      expect(commands.last, isA<ClosePath>());
    });

    test('scale factor 1.0 preserves raw coordinates', () {
      final List<int> cs = <int>[0x8B, 0x8B, 0x15, 0xEF, 0x8B, 0x05, 0x0E];
      final List<PathCommand> cmds = interpretCharstring(cs, 1.0, 0.0);
      final LineTo lt = cmds.whereType<LineTo>().first;
      expect(lt.x, closeTo(100.0, 0.001));
    });

    test('scale factor 0.5 halves coordinates', () {
      final List<int> cs = <int>[0x8B, 0x8B, 0x15, 0xEF, 0x8B, 0x05, 0x0E];
      final List<PathCommand> cmds = interpretCharstring(cs, 0.5, 0.0);
      final LineTo lt = cmds.whereType<LineTo>().first;
      expect(lt.x, closeTo(50.0, 0.001));
    });

    test('offsetX shifts all x coordinates', () {
      final List<int> cs = <int>[0x8B, 0x8B, 0x15, 0x0E];
      final List<PathCommand> cmds = interpretCharstring(cs, 1.0, 200.0);
      final MoveTo mt = cmds.whereType<MoveTo>().first;
      expect(mt.x, closeTo(200.0, 0.001));
    });
  });

  group('interpretCharstring: multi-pair line operators', () {
    // These tests verify the index-based stack consumption (si variable).
    // Each operator must consume ALL argument pairs from the stack, not just the first.

    test('rlineto with 2 pairs emits 2 LineTo commands', () {
      // 0 0 rmoveto  10 5 20 15 rlineto  endchar
      // Encoding: 10→0x95, 5→0x90, 20→0x9F, 15→0x9A
      final List<int> cs = <int>[
        0x8B, 0x8B, 0x15, // 0 0 rmoveto
        0x95, 0x90, 0x9F, 0x9A, 0x05, // 10 5 20 15 rlineto
        0x0E,
      ];
      final List<LineTo> lines = interpretCharstring(
        cs,
        1.0,
        0.0,
      ).whereType<LineTo>().toList();
      expect(lines.length, equals(2));
      // First pair: dx=10, dy=5 → absolute (10, 5)
      expect(lines[0].x, closeTo(10.0, 0.001));
      expect(lines[0].y, closeTo(5.0, 0.001));
      // Second pair: dx=20, dy=15 → absolute (30, 20)
      expect(lines[1].x, closeTo(30.0, 0.001));
      expect(lines[1].y, closeTo(20.0, 0.001));
    });

    test('hlineto with 2 values alternates x then y', () {
      // 0 0 rmoveto  100 50 hlineto  endchar
      // Encoding: 100→0xEF, 50→0xBD
      final List<int> cs = <int>[
        0x8B, 0x8B, 0x15, // 0 0 rmoveto
        0xEF, 0xBD, 0x06, // 100 50 hlineto
        0x0E,
      ];
      final List<LineTo> lines = interpretCharstring(
        cs,
        1.0,
        0.0,
      ).whereType<LineTo>().toList();
      expect(lines.length, equals(2));
      // First (horizontal): x += 100 → (100, 0)
      expect(lines[0].x, closeTo(100.0, 0.001));
      expect(lines[0].y, closeTo(0.0, 0.001));
      // Second (vertical): y += 50 → (100, 50)
      expect(lines[1].x, closeTo(100.0, 0.001));
      expect(lines[1].y, closeTo(50.0, 0.001));
    });

    test('vlineto with 2 values alternates y then x', () {
      // 0 0 rmoveto  80 40 vlineto  endchar
      // Encoding: 80→0xDB, 40→0xB3
      final List<int> cs = <int>[
        0x8B, 0x8B, 0x15, // 0 0 rmoveto
        0xDB, 0xB3, 0x07, // 80 40 vlineto
        0x0E,
      ];
      final List<LineTo> lines = interpretCharstring(
        cs,
        1.0,
        0.0,
      ).whereType<LineTo>().toList();
      expect(lines.length, equals(2));
      // First (vertical): y += 80 → (0, 80)
      expect(lines[0].x, closeTo(0.0, 0.001));
      expect(lines[0].y, closeTo(80.0, 0.001));
      // Second (horizontal): x += 40 → (40, 80)
      expect(lines[1].x, closeTo(40.0, 0.001));
      expect(lines[1].y, closeTo(80.0, 0.001));
    });

    test('rrcurveto with 2 groups emits 2 CubicTo commands', () {
      // 0 0 rmoveto  [10 20 30 40 50 60] × 2  rrcurveto  endchar
      // Encoding: 10→0x95, 20→0x9F, 30→0xA9, 40→0xB3, 50→0xBD, 60→0xC7
      final List<int> cs = <int>[
        0x8B, 0x8B, 0x15, // 0 0 rmoveto
        0x95, 0x9F, 0xA9, 0xB3, 0xBD, 0xC7, // group 1
        0x95, 0x9F, 0xA9, 0xB3, 0xBD, 0xC7, // group 2
        0x08, // rrcurveto
        0x0E,
      ];
      final List<CubicTo> curves = interpretCharstring(
        cs,
        1.0,
        0.0,
      ).whereType<CubicTo>().toList();
      expect(curves.length, equals(2));
      // Group 1: c1=(10,20), c2=(40,60), end=(90,120)
      expect(curves[0].control1X, closeTo(10.0, 0.001));
      expect(curves[0].control1Y, closeTo(20.0, 0.001));
      expect(curves[0].control2X, closeTo(40.0, 0.001));
      expect(curves[0].control2Y, closeTo(60.0, 0.001));
      expect(curves[0].x, closeTo(90.0, 0.001));
      expect(curves[0].y, closeTo(120.0, 0.001));
      // Group 2: c1=(100,140), c2=(130,180), end=(180,240)
      expect(curves[1].control1X, closeTo(100.0, 0.001));
      expect(curves[1].control1Y, closeTo(140.0, 0.001));
      expect(curves[1].x, closeTo(180.0, 0.001));
      expect(curves[1].y, closeTo(240.0, 0.001));
    });
  });

  group('interpretCharstring: curve operators', () {
    test('hhcurveto (4 args, no leading dy) emits correct CubicTo', () {
      // 0 0 rmoveto  10 20 30 40 hhcurveto  endchar
      // dx1=10, dx2=20, dy2=30, dx3=40 — dy1=0, dy3=0
      // c1=(10,0), c2=(30,30), end=(70,30)
      final List<int> cs = <int>[
        0x8B, 0x8B, 0x15, // 0 0 rmoveto
        0x95, 0x9F, 0xA9, 0xB3, 0x1B, // 10 20 30 40 hhcurveto
        0x0E,
      ];
      final CubicTo ct = interpretCharstring(
        cs,
        1.0,
        0.0,
      ).whereType<CubicTo>().first;
      expect(ct.control1X, closeTo(10.0, 0.001));
      expect(ct.control1Y, closeTo(0.0, 0.001));
      expect(ct.control2X, closeTo(30.0, 0.001));
      expect(ct.control2Y, closeTo(30.0, 0.001));
      expect(ct.x, closeTo(70.0, 0.001));
      expect(ct.y, closeTo(30.0, 0.001));
    });

    test('vvcurveto (4 args, no leading dx) emits correct CubicTo', () {
      // 0 0 rmoveto  10 20 30 40 vvcurveto  endchar
      // dy1=10, dx2=20, dy2=30, dy3=40 — dx1=0, dx3=0
      // c1=(0,10), c2=(20,40), end=(20,80)
      final List<int> cs = <int>[
        0x8B, 0x8B, 0x15, // 0 0 rmoveto
        0x95, 0x9F, 0xA9, 0xB3, 0x1A, // 10 20 30 40 vvcurveto
        0x0E,
      ];
      final CubicTo ct = interpretCharstring(
        cs,
        1.0,
        0.0,
      ).whereType<CubicTo>().first;
      expect(ct.control1X, closeTo(0.0, 0.001));
      expect(ct.control1Y, closeTo(10.0, 0.001));
      expect(ct.control2X, closeTo(20.0, 0.001));
      expect(ct.control2Y, closeTo(40.0, 0.001));
      expect(ct.x, closeTo(20.0, 0.001));
      expect(ct.y, closeTo(80.0, 0.001));
    });

    test('vhcurveto (4 args, vFirst) emits correct CubicTo', () {
      // 0 0 rmoveto  20 30 40 50 vhcurveto  endchar
      // dy1=20, dx2=30, dy2=40, dx3=50, dx1=0, dy3=0 (no trailing)
      // c1=(0,20), c2=(30,60), end=(80,60)
      final List<int> cs = <int>[
        0x8B, 0x8B, 0x15, // 0 0 rmoveto
        0x9F, 0xA9, 0xB3, 0xBD, 0x1E, // 20 30 40 50 vhcurveto
        0x0E,
      ];
      final CubicTo ct = interpretCharstring(
        cs,
        1.0,
        0.0,
      ).whereType<CubicTo>().first;
      expect(ct.control1X, closeTo(0.0, 0.001));
      expect(ct.control1Y, closeTo(20.0, 0.001));
      expect(ct.control2X, closeTo(30.0, 0.001));
      expect(ct.control2Y, closeTo(60.0, 0.001));
      expect(ct.x, closeTo(80.0, 0.001));
      expect(ct.y, closeTo(60.0, 0.001));
    });

    test('hvcurveto (4 args, hFirst) emits correct CubicTo', () {
      // 0 0 rmoveto  30 40 50 60 hvcurveto  endchar
      // dx1=30, dx2=40, dy2=50, dy3=60, dy1=0, dx3=0 (no trailing)
      // c1=(30,0), c2=(70,50), end=(70,110)
      final List<int> cs = <int>[
        0x8B, 0x8B, 0x15, // 0 0 rmoveto
        0xA9, 0xB3, 0xBD, 0xC7, 0x1F, // 30 40 50 60 hvcurveto
        0x0E,
      ];
      final CubicTo ct = interpretCharstring(
        cs,
        1.0,
        0.0,
      ).whereType<CubicTo>().first;
      expect(ct.control1X, closeTo(30.0, 0.001));
      expect(ct.control1Y, closeTo(0.0, 0.001));
      expect(ct.control2X, closeTo(70.0, 0.001));
      expect(ct.control2Y, closeTo(50.0, 0.001));
      expect(ct.x, closeTo(70.0, 0.001));
      expect(ct.y, closeTo(110.0, 0.001));
    });

    test('consumeWidth: width arg before rmoveto is consumed, not drawn', () {
      // width=300 dx=10 dy=20 rmoveto  endchar
      // Stack before rmoveto: [300, 10, 20] — extra element signals width
      // Expected: MoveTo(10, 20), not MoveTo(300+...) or similar
      // Encoding: 300 → [0xF7, 0xC0] (=(247-247)*256+192+108=300)
      final List<int> cs = <int>[
        0xF7, 0xC0, // 300 (width delta)
        0x95, 0x9F, // 10 20
        0x15, // rmoveto
        0x0E,
      ];
      final MoveTo mt = interpretCharstring(
        cs,
        1.0,
        0.0,
      ).whereType<MoveTo>().first;
      expect(mt.x, closeTo(10.0, 0.001));
      expect(mt.y, closeTo(20.0, 0.001));
    });
  });

  group('interpretCharstring: subr bias', () {
    // Build a CffFont with global subrs and test callgsubr
    test('callgsubr resolves with bias 107 for small count', () {
      // Global subr INDEX with 1 entry (count=1, bias=107)
      // Subr number in charstring: -107 → index = -107 + 107 = 0 → first subr
      // The subr contains: 100 0 rlineto  return (opcode 11)
      final List<List<int>> globalSubrs = <List<int>>[
        <int>[0xEF, 0x8B, 0x05, 0x0B], // 100 0 rlineto return
      ];
      // charstring: 0 0 rmoveto  (-107) callgsubr  endchar
      // -107 + 139 = 32 → 0x20 (single byte encoding)
      final List<int> cs = <int>[0x8B, 0x8B, 0x15, 0x20, 0x1D, 0x0E];
      final List<PathCommand> cmds = interpretCharstring(
        cs,
        1.0,
        0.0,
        globalSubrs: globalSubrs,
      );
      expect(cmds.whereType<LineTo>(), isNotEmpty);
    });

    test('callsubr resolves with bias 107 for small count', () {
      final List<List<int>> localSubrs = <List<int>>[
        <int>[0xEF, 0x8B, 0x05, 0x0B], // 100 0 rlineto return
      ];
      // (-107) callsubr → index 0
      final List<int> cs = <int>[0x8B, 0x8B, 0x15, 0x20, 0x0A, 0x0E];
      final List<PathCommand> cmds = interpretCharstring(
        cs,
        1.0,
        0.0,
        localSubrs: localSubrs,
      );
      expect(cmds.whereType<LineTo>(), isNotEmpty);
    });
  });

  group('CFF DICT explicit bounds checks', () {
    group('_parseTopDict truncated multi-byte integer', () {
      test(
        'byte 28 (shortint) at end of Top DICT throws FontParseException',
        () {
          expect(
            () => parseCff(BinaryReader(_buildCffTruncatedTopDict(0x1C))),
            throwsA(isA<FontParseException>()),
          );
        },
      );

      test(
        'byte 29 (longint) at end of Top DICT throws FontParseException',
        () {
          expect(
            () => parseCff(BinaryReader(_buildCffTruncatedTopDict(0x1D))),
            throwsA(isA<FontParseException>()),
          );
        },
      );

      test(
        'byte 247 (2-byte int) at end of Top DICT throws FontParseException',
        () {
          expect(
            () => parseCff(BinaryReader(_buildCffTruncatedTopDict(0xF7))),
            throwsA(isA<FontParseException>()),
          );
        },
      );

      test(
        'byte 12 (escape) at end of Top DICT throws FontParseException (M2)',
        () {
          // The escape opcode (12) reads a following operator-selector byte.
          // Without a bounds guard, `data[i++]` indexes past the end of the
          // DICT data and raises a RangeError instead of FontParseException.
          expect(
            () => parseCff(BinaryReader(_buildCffTruncatedTopDict(0x0C))),
            throwsA(isA<FontParseException>()),
          );
        },
      );
    });

    group('_parsePrivateDict truncated multi-byte integer', () {
      test(
        'byte 28 (shortint) at end of Private DICT throws FontParseException',
        () {
          expect(
            () => parseCff(BinaryReader(_buildCffTruncatedPrivateDict(0x1C))),
            throwsA(isA<FontParseException>()),
          );
        },
      );

      test(
        'byte 29 (longint) at end of Private DICT throws FontParseException',
        () {
          expect(
            () => parseCff(BinaryReader(_buildCffTruncatedPrivateDict(0x1D))),
            throwsA(isA<FontParseException>()),
          );
        },
      );

      test(
        'byte 247 (2-byte int) at end of Private DICT throws FontParseException',
        () {
          expect(
            () => parseCff(BinaryReader(_buildCffTruncatedPrivateDict(0xF7))),
            throwsA(isA<FontParseException>()),
          );
        },
      );
    });

    group('operand stack depth limit (L2)', () {
      test(
        'Top DICT with more than maxCffStackDepth operand pushes throws',
        () {
          // 514 single-byte operand pushes (each byte=139 → value 0), no
          // operator. Without a stack-depth guard this completes silently
          // (Top DICT ends up with no operators set, surfacing later as an
          // unrelated "no CharStrings offset" error) instead of rejecting
          // the unbounded operand growth directly.
          final List<int> dictData = List<int>.filled(514, 139);
          expect(
            () => parseCff(BinaryReader(_buildCffTopDictOnly(dictData))),
            throwsA(
              isA<FontParseException>().having(
                (FontParseException e) => e.message,
                'message',
                contains('operand stack depth'),
              ),
            ),
          );
        },
      );

      test(
        'Private DICT with more than maxCffStackDepth operand pushes throws',
        () {
          final List<int> privateData = List<int>.filled(514, 139);
          expect(
            () => parseCff(
              BinaryReader(_buildCffWithPrivateDictData(privateData)),
            ),
            throwsA(
              isA<FontParseException>().having(
                (FontParseException e) => e.message,
                'message',
                contains('operand stack depth'),
              ),
            ),
          );
        },
      );
    });
  });

  group('parseCff – INDEX offset monotonicity', () {
    // Header(4) + Name INDEX (count=0, 2 bytes) + Top DICT INDEX
    // (count=2, offSize=1, offsets=[1,5,3] — non-monotonic since 3 < 5).
    // A well-formed CFF INDEX always has non-decreasing offsets; offsets[i+1]
    // < offsets[i] implies a negative-length entry.
    Uint8List buildCffWithNonMonotonicTopDictOffsets() {
      return Uint8List.fromList(<int>[
        // Header
        0x01, 0x00, 0x04, 0x01,
        // Name INDEX (count=0)
        0x00, 0x00,
        // Top DICT INDEX (count=2, offSize=1, offsets=[1,5,3])
        0x00, 0x02, 0x01, 0x01, 0x05, 0x03,
        // filler data (never validly consumed; offsets above are non-monotonic)
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
      ]);
    }

    test('[Red→Green] throws FontParseException when INDEX offsets are not '
        'monotonically non-decreasing', () {
      final Uint8List bytes = buildCffWithNonMonotonicTopDictOffsets();
      expect(
        () => parseCff(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });

    test('monotonic offsets in a valid CFF parse without error', () {
      expect(() => parseCff(BinaryReader(buildMinimalCff())), returnsNormally);
    });
  });

  group('parseCff – raw sublist bounds sanitization', () {
    // _readIndexEntries validates that INDEX offsets are >= 1 and
    // non-decreasing, but previously read entry byte ranges via
    // `reader.bytes.sublist(...)` without checking that the resulting range
    // fits within the buffer. A crafted or truncated font whose declared
    // Top DICT INDEX entry length exceeds the actual remaining buffer bytes
    // must raise FontParseException, not a raw RangeError.
    test('[Red→Green] INDEX entry range beyond the buffer throws '
        'FontParseException (not RangeError)', () {
      // buildMinimalCff()'s Top DICT INDEX declares offsets=[1,12] (an
      // 11-byte entry starting at buffer position 18). Truncating the
      // buffer to 20 bytes leaves only 2 of those 11 bytes actually present.
      final Uint8List truncated = buildMinimalCff().sublist(0, 20);
      expect(
        () => parseCff(BinaryReader(truncated)),
        throwsA(isA<FontParseException>()),
      );
    });

    // _parsePrivateDict likewise read `reader.bytes.sublist(start, start +
    // size)` using the Top DICT's declared (offset, size) operands without
    // checking that the range fits within the buffer.
    test('[Red→Green] Private DICT declared size beyond the buffer throws '
        'FontParseException (not RangeError)', () {
      // _buildCffWithPrivateDictData encodes a Private DICT declared size
      // equal to privateData.length; truncating the returned buffer after
      // encoding leaves the declared size larger than the actual remaining
      // bytes at the Private DICT's absolute offset.
      final Uint8List full = _buildCffWithPrivateDictData(<int>[
        216,
        20,
        227,
        21,
      ]);
      final Uint8List truncated = full.sublist(0, full.length - 2);
      expect(
        () => parseCff(BinaryReader(truncated)),
        throwsA(isA<FontParseException>()),
      );
    });
  });
}
