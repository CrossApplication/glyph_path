/// Tests for CFF table parsing.
///
/// Covers CFF INDEX offSize validation, FDSelect format 3 sentinel validation,
/// and interpretCharstring operator correctness.
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/font_header.dart';
import 'package:glyph_path/src/path_commands.dart';
import 'package:glyph_path/src/tables/cff.dart';

// ---------------------------------------------------------------------------
// Helpers – CFF INDEX offSize
// ---------------------------------------------------------------------------

/// Minimal 9-byte CFF buffer where the Top DICT INDEX has [offSize] as its
/// offSize field. Used to test rejection of invalid offSize values.
///
/// Layout: CFF header | Name INDEX (empty) | Top DICT count=1 | offSize byte
Uint8List _topDictOffSizeBytes(int offSize) => Uint8List.fromList(<int>[
  1, 0, 4, 1, // CFF header: major=1, minor=0, hdrSize=4, globalOffSize=1
  0, 0, // Name INDEX: count=0
  0, 1, // Top DICT INDEX: count=1
  offSize, // offSize field under test
]);

/// Minimal 7-byte CFF buffer where the Name INDEX has [offSize] as its offSize
/// field.  Used to test that [_skipIndex] rejects invalid offSize values.
///
/// Layout: CFF header | Name INDEX count=1 | offSize byte
Uint8List _nameIndexOffSizeBytes(int offSize) => Uint8List.fromList(<int>[
  1, 0, 4, 1, // CFF header: major=1, minor=0, hdrSize=4, globalOffSize=1
  0, 1, // Name INDEX: count=1 (non-zero so _skipIndex reads offSize)
  offSize, // offSize field under test
]);

/// Minimal valid CFF buffer with Top DICT INDEX offSize = 1.
///
/// charstrings at offset 17, one glyph (endchar).
final Uint8List _validCffOffSize1 = Uint8List.fromList(<int>[
  // CFF header
  1, 0, 4, 1,
  // Name INDEX (count=0)
  0, 0,
  // Top DICT INDEX: count=1, offSize=1, offsets=[1,3]
  0, 1, 1, 1, 3,
  // Top DICT data: push(17=156-139) key=17 (CharStrings)
  156, 17,
  // String INDEX (count=0)
  0, 0,
  // Global Subr INDEX (count=0)
  0, 0,
  // CharStrings INDEX at offset 17: count=1, offSize=1, offsets=[1,2], data=[14]
  0, 1, 1, 1, 2, 14,
]);

/// Minimal valid CFF buffer with Top DICT INDEX offSize = 4.
///
/// charstrings at offset 23 (same structure, wider offset fields).
final Uint8List _validCffOffSize4 = Uint8List.fromList(<int>[
  // CFF header
  1, 0, 4, 1,
  // Name INDEX (count=0)
  0, 0,
  // Top DICT INDEX: count=1, offSize=4
  0, 1, 4,
  0, 0, 0, 1, // offset[0] = 1 (4 bytes)
  0, 0, 0, 3, // offset[1] = 3 (4 bytes)
  // Top DICT data: push(23=162-139) key=17 (CharStrings)
  162, 17,
  // String INDEX (count=0)
  0, 0,
  // Global Subr INDEX (count=0)
  0, 0,
  // CharStrings INDEX at offset 23: count=1, offSize=1, offsets=[1,2], data=[14]
  0, 1, 1, 1, 2, 14,
]);

// ---------------------------------------------------------------------------
// Helpers – FDSelect format 3
// ---------------------------------------------------------------------------

/// Base CFF buffer (33 bytes) for FDSelect format 3 tests.
///
/// CID-keyed font:
///   charStringsOffset = 23 (3 glyphs)
///   fdSelectOffset    = 33
///   fdArrayOffset     = 44
const List<int> _fdSelectBase = <int>[
  // CFF header
  1, 0, 4, 1,
  // Name INDEX (count=0)
  0, 0,
  // Top DICT INDEX: count=1, offSize=1, offsets=[1,9]
  0, 1, 1, 1, 9,
  // Top DICT data (8 bytes):
  //   push(23=162-139) key=17       → charStringsOffset=23
  //   push(44=183-139) key=12,36    → fdArrayOffset=44
  //   push(33=172-139) key=12,37    → fdSelectOffset=33
  162, 17,
  183, 12, 36,
  172, 12, 37,
  // String INDEX (count=0)
  0, 0,
  // Global Subr INDEX (count=0)
  0, 0,
  // CharStrings at offset 23: count=3, offSize=1, offsets=[1,2,3,4], data=[14,14,14]
  0, 3, 1, 1, 2, 3, 4, 14, 14, 14,
  // FDSelect data follows at byte 33...
];

/// FDArray INDEX (5 bytes) to append after an 11-byte FDSelect payload.
///
/// Placed at offset 44 (= 33 + 11), matching fdArrayOffset=44 in
/// [_fdSelectBase].  Contains one empty FD DICT entry (0 bytes).
const List<int> _fdArrayEmpty = <int>[
  0, 1, // count=1
  1, // offSize=1
  1, 1, // offsets=[1,1] → 0-byte FD DICT
];

/// Builds a complete CFF buffer: base (33 bytes) + [fdSelectBytes] + FDArray.
///
/// For the valid happy-path test [fdSelectBytes] must be exactly 11 bytes so
/// that [_fdArrayEmpty] lands at fdArrayOffset=44.  For invalid tests the
/// buffer is structurally complete but [_fdArrayEmpty] is never reached.
Uint8List _buildFdSelectBuffer(List<int> fdSelectBytes) => Uint8List.fromList(
  <int>[..._fdSelectBase, ...fdSelectBytes, ..._fdArrayEmpty],
);

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  group('CFF INDEX offSize validation', () {
    test('throws FontParseException for offSize = 0', () {
      expect(
        () => parseCff(BinaryReader(_topDictOffSizeBytes(0))),
        throwsA(isA<FontParseException>()),
      );
    });

    test('throws FontParseException for offSize = 5', () {
      expect(
        () => parseCff(BinaryReader(_topDictOffSizeBytes(5))),
        throwsA(isA<FontParseException>()),
      );
    });

    test('throws FontParseException for offSize = 255', () {
      expect(
        () => parseCff(BinaryReader(_topDictOffSizeBytes(255))),
        throwsA(isA<FontParseException>()),
      );
    });

    test('does not throw for offSize = 1 (lower boundary)', () {
      expect(() => parseCff(BinaryReader(_validCffOffSize1)), returnsNormally);
    });

    test('does not throw for offSize = 4 (upper boundary)', () {
      expect(() => parseCff(BinaryReader(_validCffOffSize4)), returnsNormally);
    });
  });

  group('_skipIndex offSize validation', () {
    test('throws FontParseException for offSize = 0 in Name INDEX', () {
      expect(
        () => parseCff(BinaryReader(_nameIndexOffSizeBytes(0))),
        throwsA(isA<FontParseException>()),
      );
    });

    test('throws FontParseException for offSize = 5 in Name INDEX', () {
      expect(
        () => parseCff(BinaryReader(_nameIndexOffSizeBytes(5))),
        throwsA(isA<FontParseException>()),
      );
    });

    test('throws FontParseException for offSize = 255 in Name INDEX', () {
      expect(
        () => parseCff(BinaryReader(_nameIndexOffSizeBytes(255))),
        throwsA(isA<FontParseException>()),
      );
    });
  });

  group('CFF FDSelect format 0 bounds validation', () {
    test('fewer than glyphCount bytes remaining throws FontParseException '
        'instead of a raw RangeError', () {
      // _fdSelectBase declares glyphCount=3 (CharStrings INDEX count=3).
      // Appending only the format byte (0x00) with no per-glyph FD data
      // leaves 0 bytes available for the 3 required reads, so the buffer
      // runs out inside _parseFdSelect itself — before FDArray is ever
      // reached. Every other Fatal-table CFF bounds violation raises
      // FontParseException directly at the point of failure; this format 0
      // path must do the same instead of leaking a raw RangeError.
      final Uint8List bytes = Uint8List.fromList(<int>[..._fdSelectBase, 0]);
      expect(
        () => parseCff(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });
  });

  group('CFF FDSelect format 3 sentinel validation', () {
    test('throws FontParseException when range.first > sentinel', () {
      // range0=(0,fd=0), range1=(4,fd=0) — first=4 > sentinel=3
      final Uint8List bytes = _buildFdSelectBuffer(<int>[
        3, 0, 2, // format=3, nRanges=2
        0, 0, 0, // range0: first=0, fd=0
        0, 4, 0, // range1: first=4 > sentinel=3, fd=0
        0, 3, // sentinel=3
      ]);
      expect(
        () => parseCff(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });

    test('throws FontParseException when range.first == sentinel', () {
      // range0=(0,fd=0), range1=(3,fd=0) — first=3 == sentinel=3
      final Uint8List bytes = _buildFdSelectBuffer(<int>[
        3, 0, 2,
        0, 0, 0, // range0: first=0
        0, 3, 0, // range1: first=3 == sentinel
        0, 3, // sentinel=3
      ]);
      expect(
        () => parseCff(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });

    test('throws FontParseException when first range.first != 0', () {
      // range0=(1,fd=0) — first range must start at glyph 0; pad to 11 bytes
      final Uint8List bytes = _buildFdSelectBuffer(<int>[
        3, 0, 1, // format=3, nRanges=1
        0, 1, 0, // range0: first=1 (invalid), fd=0
        0, 3, // sentinel=3
        0, 0, // padding to 11 bytes so _fdArrayEmpty lands at offset 44
      ]);
      expect(
        () => parseCff(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });

    test('does not throw when all ranges are valid', () {
      // range0=(0,fd=0), range1=(1,fd=0), sentinel=3
      final Uint8List bytes = _buildFdSelectBuffer(<int>[
        3, 0, 2,
        0, 0, 0, // range0: first=0, fd=0
        0, 1, 0, // range1: first=1, fd=0
        0, 3, // sentinel=3
      ]);
      expect(() => parseCff(BinaryReader(bytes)), returnsNormally);
    });

    test('throws FontParseException when range[1].first == range[0].first', () {
      // range0=(0,fd=0), range1=(0,fd=0) — duplicate first values (non-monotonic)
      final Uint8List bytes = _buildFdSelectBuffer(<int>[
        3, 0, 2,
        0, 0, 0, // range0: first=0, fd=0
        0, 0, 0, // range1: first=0 == range0.first (duplicate)
        0, 3, // sentinel=3
      ]);
      expect(
        () => parseCff(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });

    test('throws FontParseException when range[1].first < range[0].first', () {
      // 3 ranges needed since range[0].first must be 0:
      //   range0=(0,fd=0), range1=(2,fd=0), range2=(1,fd=0) — range2 reverses.
      // FDSelect payload is 14 bytes, longer than the 11-byte window baked into
      // _fdSelectBase, so we build the buffer manually. The monotonicity check
      // fires during FDSelect parsing — before FDArray is reached — so the
      // mismatched FDArray offset never matters.
      final List<int> raw = <int>[
        ..._fdSelectBase,
        3, 0, 3, // format=3, nRanges=3
        0, 0, 0, // range0: first=0, fd=0
        0, 2, 0, // range1: first=2, fd=0
        0, 1, 0, // range2: first=1 < range1.first=2 → should throw
        0, 3, // sentinel=3
        0, 1, 1, 1, 2, 0, // dummy FDArray (unreachable)
      ];
      expect(
        () => parseCff(BinaryReader(Uint8List.fromList(raw))),
        throwsA(isA<FontParseException>()),
      );
    });
  });

  group('_parseFontDictPrivate truncated multi-byte integer', () {
    // Each test builds a CID CFF where the FDArray contains one FD DICT
    // that is exactly 1 byte long.  When that byte is 28, 29, or 247–254,
    // [_parseFontDictPrivate] must read one or more following bytes that
    // don't exist → currently throws RangeError (implicit), should throw
    // FontParseException (explicit, after the fix).

    // FDSelect format 3: 2 ranges, sentinel=3 (11 bytes).
    // range0: first=0, range1: first=1 — both < sentinel=3, passes validation.
    const List<int> _fdSelectValid = <int>[
      3, 0, 2, // format=3, nRanges=2
      0, 0, 0, // range0: first=0, fd=0
      0, 1, 0, // range1: first=1, fd=0 (< sentinel=3, passes validation)
      0, 3, // sentinel=3 (== glyphCount)
    ];

    Uint8List _buildCidCffTruncatedFdDict(int lastByte) {
      // FDArray at offset 44 (= 33 + 11): 1 FD with 1-byte FD DICT = [lastByte]
      return Uint8List.fromList(<int>[
        ..._fdSelectBase, // 33 bytes
        ..._fdSelectValid, // 11 bytes → FDArray lands at offset 44
        // FDArray INDEX: count=1, offSize=1, offsets=[1,2], data=[lastByte]
        0, 1, 1, 1, 2, lastByte,
      ]);
    }

    test('byte 28 (shortint) at end of FD DICT throws FontParseException', () {
      expect(
        () => parseCff(BinaryReader(_buildCidCffTruncatedFdDict(0x1C))),
        throwsA(isA<FontParseException>()),
      );
    });

    test('byte 29 (longint) at end of FD DICT throws FontParseException', () {
      expect(
        () => parseCff(BinaryReader(_buildCidCffTruncatedFdDict(0x1D))),
        throwsA(isA<FontParseException>()),
      );
    });

    test(
      'byte 247 (2-byte int) at end of FD DICT throws FontParseException',
      () {
        expect(
          () => parseCff(BinaryReader(_buildCidCffTruncatedFdDict(0xF7))),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test('real number (byte 30) in FD DICT does not corrupt the '
        'Private DICT size/offset operands', () {
      // FD DICT (7 bytes): a real number [30, 29, 0x00, 0xFF] (terminated by
      // the 0xFF low nibble) followed by push(4) push(56) key=18 (Private).
      // Without byte-30 handling, byte 29 inside the real number is
      // misread as a longint opcode that consumes the next 4 bytes,
      // leaving only 1 operand on the stack when the real `Private`
      // operator (18) is reached — so size/offset silently default to
      // (0, 0) instead of (4, 56).
      final Uint8List bytes = Uint8List.fromList(<int>[
        ..._fdSelectBase, // 33 bytes
        ..._fdSelectValid, // 11 bytes → FDArray lands at offset 44
        // FDArray INDEX: count=1, offSize=1, offsets=[1,8], 7-byte FD DICT
        0, 1, 1, 1, 8,
        // FD DICT (7 bytes) at offset 49
        30, 29, 0x00, 0xFF, 143, 195, 18,
        // Private DICT (4 bytes) at absolute offset 56:
        //   defaultWidthX=77 (216-139), key 20
        //   nominalWidthX=88 (227-139), key 21
        216, 20, 227, 21,
      ]);
      final CffFont cff = parseCff(BinaryReader(bytes));
      expect(cff.defaultWidthXForGlyph(0), equals(77));
      expect(cff.nominalWidthXForGlyph(0), equals(88));
    });
  });

  group('CFF INDEX 1-based offset validation', () {
    test('offsets[0] = 0 throws FontParseException (not RangeError)', () {
      // CFF header + Name INDEX(empty) + Top DICT with offsets[0]=0 (1-based violation)
      final Uint8List bytes = Uint8List.fromList(<int>[
        1, 0, 4, 1, // CFF header
        0, 0, // Name INDEX count=0
        0, 1, // Top DICT count=1
        1, // offSize=1
        0, 2, // offsets=[0, 2] — offsets[0]=0 is the 1-based violation
      ]);
      expect(
        () => parseCff(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });

    test(
      'offsets[1] = 0 (middle entry) throws FontParseException (not RangeError)',
      () {
        // Top DICT with count=2 and offsets=[1, 0, 3] — offsets[1]=0 is a violation
        final Uint8List bytes = Uint8List.fromList(<int>[
          1, 0, 4, 1, // CFF header
          0, 0, // Name INDEX count=0
          0, 2, // Top DICT count=2
          1, // offSize=1
          1, 0, 3, // offsets=[1, 0, 3] — offsets[1]=0 is the violation
        ]);
        expect(
          () => parseCff(BinaryReader(bytes)),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test('all offsets >= 1 parses successfully', () {
      expect(() => parseCff(BinaryReader(_validCffOffSize1)), returnsNormally);
    });
  });

  // -------------------------------------------------------------------------
  // interpretCharstring operator tests
  // -------------------------------------------------------------------------

  group('vvcurveto (opcode 26)', () {
    test('single group with leading dx1', () {
      // Stack: [dx1=5, dy1=10, dx2=3, dy2=4, dy3=8]
      // c1=(5,10), c2=(8,14), end=(8,22)
      final List<int> cs = <int>[
        _csEnc(5),
        _csEnc(10),
        _csEnc(3),
        _csEnc(4),
        _csEnc(8),
        26,
        14,
      ];
      final List<CubicTo> cmds = _csRun(cs).whereType<CubicTo>().toList();
      expect(cmds.length, 1);
      expect(cmds[0].control1X, closeTo(5.0, 0.001));
      expect(cmds[0].control1Y, closeTo(10.0, 0.001));
      expect(cmds[0].x, closeTo(8.0, 0.001));
      expect(cmds[0].y, closeTo(22.0, 0.001));
    });

    test('multi-group without leading dx1', () {
      // Stack: [dy1=10, dx2=3, dy2=4, dy3=8,  dy1=10, dx2=3, dy2=4, dy3=8]
      // Group 1: c1=(0,10), c2=(3,14), end=(3,22)
      // Group 2: c1=(3,32), c2=(6,36), end=(6,44)
      final List<int> cs = <int>[
        _csEnc(10),
        _csEnc(3),
        _csEnc(4),
        _csEnc(8),
        _csEnc(10),
        _csEnc(3),
        _csEnc(4),
        _csEnc(8),
        26,
        14,
      ];
      final List<CubicTo> cmds = _csRun(cs).whereType<CubicTo>().toList();
      expect(cmds.length, 2);
      expect(cmds[0].control1X, closeTo(0.0, 0.001));
      expect(cmds[0].control1Y, closeTo(10.0, 0.001));
      expect(cmds[0].x, closeTo(3.0, 0.001));
      expect(cmds[0].y, closeTo(22.0, 0.001));
      expect(cmds[1].control1X, closeTo(3.0, 0.001));
      expect(cmds[1].control1Y, closeTo(32.0, 0.001));
      expect(cmds[1].x, closeTo(6.0, 0.001));
      expect(cmds[1].y, closeTo(44.0, 0.001));
    });

    test('multi-group with leading dx1: both groups are emitted', () {
      // Stack: [dx1=5, dy1=10, dx2=3, dy2=4, dy3=8,  dy1=10, dx2=3, dy2=4, dy3=8]
      // Bug: only 1 CubicTo produced (if instead of while). Fix: 2 CubicTo.
      final List<int> cs = <int>[
        _csEnc(5), // dx1
        _csEnc(10), _csEnc(3), _csEnc(4), _csEnc(8), // group 1
        _csEnc(10), _csEnc(3), _csEnc(4), _csEnc(8), // group 2
        26, 14, // vvcurveto, endchar
      ];
      final List<CubicTo> cmds = _csRun(cs).whereType<CubicTo>().toList();
      expect(cmds.length, 2);
      // Group 1: start (0,0), c1=(5,10), c2=(8,14), end=(8,22)
      expect(cmds[0].control1X, closeTo(5.0, 0.001));
      expect(cmds[0].control1Y, closeTo(10.0, 0.001));
      expect(cmds[0].control2X, closeTo(8.0, 0.001));
      expect(cmds[0].control2Y, closeTo(14.0, 0.001));
      expect(cmds[0].x, closeTo(8.0, 0.001));
      expect(cmds[0].y, closeTo(22.0, 0.001));
      // Group 2: start (8,22), dx1 must be 0 → c1x stays at 8
      expect(cmds[1].control1X, closeTo(8.0, 0.001));
      expect(cmds[1].control1Y, closeTo(32.0, 0.001));
      expect(cmds[1].control2X, closeTo(11.0, 0.001));
      expect(cmds[1].control2Y, closeTo(36.0, 0.001));
      expect(cmds[1].x, closeTo(11.0, 0.001));
      expect(cmds[1].y, closeTo(44.0, 0.001));
    });
  });

  group('hhcurveto (opcode 27)', () {
    test('single group with leading dy1', () {
      // Stack: [dy1=2, dx1=10, dx2=3, dy2=4, dx3=8]
      // c1=(10,2), c2=(13,6), end=(21,6)
      final List<int> cs = <int>[
        _csEnc(2),
        _csEnc(10),
        _csEnc(3),
        _csEnc(4),
        _csEnc(8),
        27,
        14,
      ];
      final List<CubicTo> cmds = _csRun(cs).whereType<CubicTo>().toList();
      expect(cmds.length, 1);
      expect(cmds[0].control1X, closeTo(10.0, 0.001));
      expect(cmds[0].control1Y, closeTo(2.0, 0.001));
      expect(cmds[0].x, closeTo(21.0, 0.001));
      expect(cmds[0].y, closeTo(6.0, 0.001));
    });

    test('multi-group without leading dy1', () {
      // Stack: [dx1=10, dx2=3, dy2=4, dx3=8,  dx1=10, dx2=3, dy2=4, dx3=8]
      // Group 1: c1=(10,0), c2=(13,4), end=(21,4)
      // Group 2: c1=(31,4), c2=(34,8), end=(42,8)
      final List<int> cs = <int>[
        _csEnc(10),
        _csEnc(3),
        _csEnc(4),
        _csEnc(8),
        _csEnc(10),
        _csEnc(3),
        _csEnc(4),
        _csEnc(8),
        27,
        14,
      ];
      final List<CubicTo> cmds = _csRun(cs).whereType<CubicTo>().toList();
      expect(cmds.length, 2);
      expect(cmds[0].control1X, closeTo(10.0, 0.001));
      expect(cmds[0].control1Y, closeTo(0.0, 0.001));
      expect(cmds[0].x, closeTo(21.0, 0.001));
      expect(cmds[0].y, closeTo(4.0, 0.001));
      expect(cmds[1].control1X, closeTo(31.0, 0.001));
      expect(cmds[1].control1Y, closeTo(4.0, 0.001));
      expect(cmds[1].x, closeTo(42.0, 0.001));
      expect(cmds[1].y, closeTo(8.0, 0.001));
    });

    test('multi-group with leading dy1: dy1 applies only to first group', () {
      // Stack: [dy1=2, dx1=10, dx2=3, dy2=4, dx3=8,  dx1=10, dx2=3, dy2=4, dx3=8]
      // Group 1: c1y = 0+2=2, Group 2: c1y = 6+0=6 (not 6+2=8)
      final List<int> cs = <int>[
        _csEnc(2), // dy1
        _csEnc(10), _csEnc(3), _csEnc(4), _csEnc(8), // group 1
        _csEnc(10), _csEnc(3), _csEnc(4), _csEnc(8), // group 2
        27, 14, // hhcurveto, endchar
      ];
      final List<CubicTo> cmds = _csRun(cs).whereType<CubicTo>().toList();
      expect(cmds.length, 2);
      // Group 1: start (0,0), c1=(10,2), c2=(13,6), end=(21,6)
      expect(cmds[0].control1X, closeTo(10.0, 0.001));
      expect(cmds[0].control1Y, closeTo(2.0, 0.001));
      expect(cmds[0].control2X, closeTo(13.0, 0.001));
      expect(cmds[0].control2Y, closeTo(6.0, 0.001));
      expect(cmds[0].x, closeTo(21.0, 0.001));
      expect(cmds[0].y, closeTo(6.0, 0.001));
      // Group 2: start (21,6), dy1 must be 0 → c1y stays at 6
      expect(cmds[1].control1X, closeTo(31.0, 0.001));
      expect(cmds[1].control1Y, closeTo(6.0, 0.001));
      expect(cmds[1].control2X, closeTo(34.0, 0.001));
      expect(cmds[1].control2Y, closeTo(10.0, 0.001));
      expect(cmds[1].x, closeTo(42.0, 0.001));
      expect(cmds[1].y, closeTo(10.0, 0.001));
    });
  });

  // ---------------------------------------------------------------------------
  // Flex operators (escape prefix 12): hflex, flex, hflex1, flex1
  // ---------------------------------------------------------------------------

  group('hflex (opcode 12 34)', () {
    test('emits two CubicTo with correct coordinates', () {
      // args: dx1=10 dx2=3 dy2=4 dx3=8 dx4=10 dx5=3 dx6=8
      // Entry (x=0, y=0).
      // curve1: cp1=(10,0) cp2=(13,4) end=(21,4)
      // curve2: cp1=(31,4) cp2=(34,0) end=(42,0)
      final List<int> cs = <int>[
        _csEnc(10), _csEnc(3), _csEnc(4), _csEnc(8),
        _csEnc(10), _csEnc(3), _csEnc(8),
        12, 34, // hflex
        14, // endchar
      ];
      final List<CubicTo> cmds = _csRun(cs).whereType<CubicTo>().toList();
      expect(cmds.length, 2);
      // curve 1
      expect(cmds[0].control1X, closeTo(10.0, 0.001));
      expect(cmds[0].control1Y, closeTo(0.0, 0.001));
      expect(cmds[0].control2X, closeTo(13.0, 0.001));
      expect(cmds[0].control2Y, closeTo(4.0, 0.001));
      expect(cmds[0].x, closeTo(21.0, 0.001));
      expect(cmds[0].y, closeTo(4.0, 0.001));
      // curve 2
      expect(cmds[1].control1X, closeTo(31.0, 0.001));
      expect(cmds[1].control1Y, closeTo(4.0, 0.001));
      expect(cmds[1].control2X, closeTo(34.0, 0.001));
      expect(cmds[1].control2Y, closeTo(0.0, 0.001));
      expect(cmds[1].x, closeTo(42.0, 0.001));
      expect(cmds[1].y, closeTo(0.0, 0.001));
    });
  });

  group('flex (opcode 12 35)', () {
    test('emits two CubicTo; fd argument is consumed and ignored', () {
      // args: dx1=5 dy1=2 dx2=3 dy2=4 dx3=7 dy3=-2  dx4=5 dy4=2 dx5=3 dy5=4 dx6=7 dy6=-2  fd=1
      // curve1: rrcurveto(5,2 3,4 7,-2) → cp1=(5,2) cp2=(8,6) end=(15,4)
      // curve2: rrcurveto(5,2 3,4 7,-2) → cp1=(20,6) cp2=(23,10) end=(30,8)
      final List<int> cs = <int>[
        _csEnc(5), _csEnc(2), _csEnc(3), _csEnc(4), _csEnc(7), _csEnc(-2),
        _csEnc(5), _csEnc(2), _csEnc(3), _csEnc(4), _csEnc(7), _csEnc(-2),
        _csEnc(1), // fd — ignored
        12, 35, // flex
        14, // endchar
      ];
      final List<CubicTo> cmds = _csRun(cs).whereType<CubicTo>().toList();
      expect(cmds.length, 2);
      // curve 1
      expect(cmds[0].control1X, closeTo(5.0, 0.001));
      expect(cmds[0].control1Y, closeTo(2.0, 0.001));
      expect(cmds[0].control2X, closeTo(8.0, 0.001));
      expect(cmds[0].control2Y, closeTo(6.0, 0.001));
      expect(cmds[0].x, closeTo(15.0, 0.001));
      expect(cmds[0].y, closeTo(4.0, 0.001));
      // curve 2
      expect(cmds[1].control1X, closeTo(20.0, 0.001));
      expect(cmds[1].control1Y, closeTo(6.0, 0.001));
      expect(cmds[1].control2X, closeTo(23.0, 0.001));
      expect(cmds[1].control2Y, closeTo(10.0, 0.001));
      expect(cmds[1].x, closeTo(30.0, 0.001));
      expect(cmds[1].y, closeTo(8.0, 0.001));
    });
  });

  group('hflex1 (opcode 12 36)', () {
    test('endpoint returns to entry y', () {
      // args: dx1=5 dy1=3 dx2=3 dy2=4 dx3=8  dx4=10 dx5=3 dy5=-4 dx6=8
      // curve1: cp1=(5,3) cp2=(8,7) end=(16,7)
      // curve2: cp1=(26,7) cp2=(29,3) end=(37,0) ← p2.y = entry y = 0
      final List<int> cs = <int>[
        _csEnc(5), _csEnc(3), _csEnc(3), _csEnc(4), _csEnc(8),
        _csEnc(10), _csEnc(3), _csEnc(-4), _csEnc(8),
        12, 36, // hflex1
        14, // endchar
      ];
      final List<CubicTo> cmds = _csRun(cs).whereType<CubicTo>().toList();
      expect(cmds.length, 2);
      // curve 1
      expect(cmds[0].control1X, closeTo(5.0, 0.001));
      expect(cmds[0].control1Y, closeTo(3.0, 0.001));
      expect(cmds[0].control2X, closeTo(8.0, 0.001));
      expect(cmds[0].control2Y, closeTo(7.0, 0.001));
      expect(cmds[0].x, closeTo(16.0, 0.001));
      expect(cmds[0].y, closeTo(7.0, 0.001));
      // curve 2 — endpoint must return to entry y=0
      expect(cmds[1].control1X, closeTo(26.0, 0.001));
      expect(cmds[1].control1Y, closeTo(7.0, 0.001));
      expect(cmds[1].control2X, closeTo(29.0, 0.001));
      expect(cmds[1].control2Y, closeTo(3.0, 0.001));
      expect(cmds[1].x, closeTo(37.0, 0.001));
      expect(cmds[1].y, closeTo(0.0, 0.001));
    });
  });

  group('flex1 (opcode 12 37)', () {
    test(
      'horizontal axis selection: |sumDx| > |sumDy| → endpoint returns to entry y',
      () {
        // dx1=10 dy1=2 dx2=3 dy2=1 dx3=5 dy3=2 dx4=3 dy4=1 dx5=5 dy5=2 d6=8
        // sumDx=26 sumDy=8  → |sumDx|>|sumDy| → horizontal → p6.y = entry y = 0
        // p3=(18,5)  p5=(26,8)  p6=(34,0)
        final List<int> cs = <int>[
          _csEnc(10), _csEnc(2), _csEnc(3), _csEnc(1), _csEnc(5), _csEnc(2),
          _csEnc(3), _csEnc(1), _csEnc(5), _csEnc(2),
          _csEnc(8), // d6
          12, 37, // flex1
          14, // endchar
        ];
        final List<CubicTo> cmds = _csRun(cs).whereType<CubicTo>().toList();
        expect(cmds.length, 2);
        // curve 1: cp1=p1, cp2=p2, end=p3
        expect(cmds[0].control1X, closeTo(10.0, 0.001));
        expect(cmds[0].control1Y, closeTo(2.0, 0.001));
        expect(cmds[0].control2X, closeTo(13.0, 0.001));
        expect(cmds[0].control2Y, closeTo(3.0, 0.001));
        expect(cmds[0].x, closeTo(18.0, 0.001));
        expect(cmds[0].y, closeTo(5.0, 0.001));
        // curve 2: cp1=p4, cp2=p5, end=p6 — p6.y must be entry y=0
        expect(cmds[1].control1X, closeTo(21.0, 0.001));
        expect(cmds[1].control1Y, closeTo(6.0, 0.001));
        expect(cmds[1].control2X, closeTo(26.0, 0.001));
        expect(cmds[1].control2Y, closeTo(8.0, 0.001));
        expect(cmds[1].x, closeTo(34.0, 0.001));
        expect(cmds[1].y, closeTo(0.0, 0.001));
      },
    );

    test(
      'vertical axis selection: |sumDy| >= |sumDx| → endpoint returns to entry x',
      () {
        // dx1=2 dy1=10 dx2=1 dy2=3 dx3=2 dy3=5 dx4=1 dy4=3 dx5=2 dy5=5 d6=8
        // sumDx=8 sumDy=26  → |sumDy|>=|sumDx| → vertical → p6.x = entry x = 0
        // p3=(5,18)  p5=(8,26)  p6=(0,34)
        final List<int> cs = <int>[
          _csEnc(2), _csEnc(10), _csEnc(1), _csEnc(3), _csEnc(2), _csEnc(5),
          _csEnc(1), _csEnc(3), _csEnc(2), _csEnc(5),
          _csEnc(8), // d6
          12, 37, // flex1
          14, // endchar
        ];
        final List<CubicTo> cmds = _csRun(cs).whereType<CubicTo>().toList();
        expect(cmds.length, 2);
        // curve 1
        expect(cmds[0].control1X, closeTo(2.0, 0.001));
        expect(cmds[0].control1Y, closeTo(10.0, 0.001));
        expect(cmds[0].control2X, closeTo(3.0, 0.001));
        expect(cmds[0].control2Y, closeTo(13.0, 0.001));
        expect(cmds[0].x, closeTo(5.0, 0.001));
        expect(cmds[0].y, closeTo(18.0, 0.001));
        // curve 2 — p6.x must be entry x=0
        expect(cmds[1].control1X, closeTo(6.0, 0.001));
        expect(cmds[1].control1Y, closeTo(21.0, 0.001));
        expect(cmds[1].control2X, closeTo(8.0, 0.001));
        expect(cmds[1].control2Y, closeTo(26.0, 0.001));
        expect(cmds[1].x, closeTo(0.0, 0.001));
        expect(cmds[1].y, closeTo(34.0, 0.001));
      },
    );
  });

  group('unknown escape opcode (default branch of case 12)', () {
    test('clears stack silently without crash', () {
      // 12 9 = abs (arithmetic escape) — not a drawing operator, must be a no-op
      final List<int> cs = <int>[_csEnc(5), 12, 9, 14];
      final List<PathCommand> cmds = _csRun(cs);
      expect(cmds.whereType<CubicTo>(), isEmpty);
      expect(cmds.whereType<LineTo>(), isEmpty);
    });
  });
}

// ---------------------------------------------------------------------------
// Helpers for interpretCharstring tests
// ---------------------------------------------------------------------------

// Encode integer n (range -107..107) as a single Type 2 charstring byte.
int _csEnc(int n) => n + 139;

// Run a charstring at scale=1.0, offsetX=0.0 and return the commands.
List<PathCommand> _csRun(List<int> cs) => interpretCharstring(cs, 1.0, 0.0);
