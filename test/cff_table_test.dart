import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/binary_reader.dart';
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

void main() {
  group('parseCff', () {
    test('returns CffFont with glyphCount = 2', () {
      final Uint8List bytes = buildMinimalCff();
      final BinaryReader reader = BinaryReader(bytes);
      final CffFont cff = parseCff(reader, 0);
      expect(cff.glyphCount, equals(2));
    });

    test('glyph 0 charstring is 1 byte (just endchar)', () {
      final Uint8List bytes = buildMinimalCff();
      final BinaryReader reader = BinaryReader(bytes);
      final CffFont cff = parseCff(reader, 0);
      expect(cff.charstrings[0], equals(<int>[0x0E]));
    });

    test('glyph 1 charstring has 10 bytes', () {
      final Uint8List bytes = buildMinimalCff();
      final BinaryReader reader = BinaryReader(bytes);
      final CffFont cff = parseCff(reader, 0);
      expect(cff.charstrings[1].length, equals(10));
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
}
