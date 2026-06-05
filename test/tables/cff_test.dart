/// Tests for CFF table parsing.
///
/// Covers CFF INDEX offSize validation and FDSelect format 3 sentinel validation.
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/font_header.dart';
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
}
