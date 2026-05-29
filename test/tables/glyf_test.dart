/// Tests for glyf table parsing.
///
/// Verifies resource limit validation and composite glyph argument mode handling.
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/font_header.dart';
import 'package:glyph_path/src/tables/glyf.dart';

/// Builds a minimal composite glyph byte buffer.
///
/// [flags] is the component flags field; [extraBytes] is appended after glyphIndex.
Uint8List _compositeBytes(int flags, {List<int> extraBytes = const <int>[]}) {
  // Header: numberOfContours=-1 (2B) + bounding box (8B) = 10B
  // Component: flags (2B) + glyphIndex (2B) = 4B
  final int size = 10 + 4 + extraBytes.length;
  final Uint8List bytes = Uint8List(size);
  final ByteData bd = ByteData.sublistView(bytes);
  bd.setInt16(0, -1, Endian.big); // numberOfContours = -1 → composite
  bd.setUint16(10, flags, Endian.big);
  bd.setUint16(12, 0, Endian.big); // glyphIndex = 0
  for (int i = 0; i < extraBytes.length; i++) {
    bytes[14 + i] = extraBytes[i];
  }
  return bytes;
}

void main() {
  group('glyf resource limit validation', () {
    test(
      'throws FontParseException when numberOfContours exceeds maxContoursPerGlyph',
      () {
        // numberOfContours = 257 > ResourceLimits.maxContoursPerGlyph (256)
        final Uint8List bytes = Uint8List(10);
        ByteData.sublistView(bytes).setInt16(0, 257, Endian.big);
        final BinaryReader reader = BinaryReader(bytes);
        expect(() => parseGlyph(reader), throwsA(isA<FontParseException>()));
      },
    );

    test(
      'throws FontParseException when numPoints exceeds maxPointsPerGlyph',
      () {
        // numberOfContours = 1, endPtsOfContours[0] = 32768
        // → numPoints = 32769 > ResourceLimits.maxPointsPerGlyph (32768)
        final Uint8List bytes = Uint8List(12);
        final ByteData bd = ByteData.sublistView(bytes);
        bd.setInt16(0, 1, Endian.big); // numberOfContours = 1
        // xMin, yMin, xMax, yMax = 0 (bytes 2–9)
        bd.setUint16(10, 32768, Endian.big); // endPtsOfContours[0] = 32768
        final BinaryReader reader = BinaryReader(bytes);
        expect(() => parseGlyph(reader), throwsA(isA<FontParseException>()));
      },
    );
  });

  group('SimpleGlyph flag/coordinate consistency', () {
    // Header shared by all SimpleGlyph tests:
    //   numberOfContours=1, bbox zeros (8 bytes), endPtsOfContours[0]=4
    //   (→ numPoints=5), instructionLength=0.
    // Flags start at byte 14.
    const List<int> _simpleHeader = <int>[
      0, 1, // numberOfContours = 1
      0, 0, 0, 0, 0, 0, 0, 0, // bbox (xMin yMin xMax yMax)
      0, 4, // endPtsOfContours[0] = 4  →  numPoints = 5
      0, 0, // instructionLength = 0
    ];

    test(
      'throws FontParseException when flags.length < numPoints (truncated buffer)',
      () {
        // Only 2 flag bytes provided; 5 are required.
        final Uint8List bytes = Uint8List.fromList(<int>[
          ..._simpleHeader,
          0x00, 0x00, // 2 flags (no repeat bit), buffer ends here
        ]);
        final BinaryReader reader = BinaryReader(bytes);
        expect(() => parseGlyph(reader), throwsA(isA<FontParseException>()));
      },
    );

    test(
      'throws FontParseException when flags.length > numPoints (repeat over-expansion)',
      () {
        // One flag byte with repeat bit + repeatCount=255 → 256 flags > 5.
        final Uint8List bytes = Uint8List.fromList(<int>[
          ..._simpleHeader,
          0x08, // flag with repeat bit set
          0xFF, // repeatCount = 255  →  total flags = 1 + 255 = 256
        ]);
        final BinaryReader reader = BinaryReader(bytes);
        expect(() => parseGlyph(reader), throwsA(isA<FontParseException>()));
      },
    );

    test(
      'does not throw when flags.length == numPoints (valid SimpleGlyph)',
      () {
        // 5 flags with both "same" bits set (0x30) → no coordinate bytes needed.
        final Uint8List bytes = Uint8List.fromList(<int>[
          ..._simpleHeader,
          0x30, 0x30, 0x30, 0x30, 0x30, // 5 flags, delta_x=0 delta_y=0
        ]);
        final BinaryReader reader = BinaryReader(bytes);
        expect(() => parseGlyph(reader), returnsNormally);
      },
    );
  });

  group('composite glyph point-index argument mode', () {
    test(
      'throws FontParseException for 16-bit point-index mode (ARG_1_AND_2_ARE_WORDS set, ARGS_ARE_XY_VALUES not set)',
      () {
        // flags = 0x0001: ARG_1_AND_2_ARE_WORDS=1, ARGS_ARE_XY_VALUES=0 → point-index mode
        const int flags = 0x0001;
        // Two Uint16 point indices as extra bytes
        final Uint8List bytes = _compositeBytes(
          flags,
          extraBytes: <int>[0, 1, 0, 2],
        );
        final BinaryReader reader = BinaryReader(bytes);
        expect(() => parseGlyph(reader), throwsA(isA<FontParseException>()));
      },
    );

    test(
      'throws FontParseException for 8-bit point-index mode (neither ARG_1_AND_2_ARE_WORDS nor ARGS_ARE_XY_VALUES set)',
      () {
        // flags = 0x0000: ARG_1_AND_2_ARE_WORDS=0, ARGS_ARE_XY_VALUES=0 → 8-bit point-index mode
        const int flags = 0x0000;
        // Two Uint8 point indices as extra bytes
        final Uint8List bytes = _compositeBytes(flags, extraBytes: <int>[1, 2]);
        final BinaryReader reader = BinaryReader(bytes);
        expect(() => parseGlyph(reader), throwsA(isA<FontParseException>()));
      },
    );
  });
}
