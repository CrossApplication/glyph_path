import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/font_header.dart';
import 'package:glyph_path/src/tables/cmap.dart';

/// Builds a minimal cmap format 12 subtable byte buffer.
///
/// [groups] is a list of (startCharCode, endCharCode, startGlyphID) tuples.
/// [overrideLength] overrides the length field when provided.
Uint8List _buildFormat12(List<(int, int, int)> groups, {int? overrideLength}) {
  final int numGroups = groups.length;
  final int realLength = 16 + 12 * numGroups;
  final int length = overrideLength ?? realLength;

  final Uint8List bytes = Uint8List(realLength);
  final ByteData v = ByteData.sublistView(bytes);

  v.setUint16(0, 12, Endian.big); // format
  v.setUint16(2, 0, Endian.big); // reserved
  v.setUint32(4, length, Endian.big); // length
  v.setUint32(8, 0, Endian.big); // language
  v.setUint32(12, numGroups, Endian.big); // numGroups

  for (int i = 0; i < numGroups; i++) {
    final int base = 16 + i * 12;
    v.setUint32(base, groups[i].$1, Endian.big); // startCharCode
    v.setUint32(base + 4, groups[i].$2, Endian.big); // endCharCode
    v.setUint32(base + 8, groups[i].$3, Endian.big); // startGlyphID
  }

  return bytes;
}

void main() {
  group('parseCmapFormat12: normal parse', () {
    test('single group maps 4 emoji code points to sequential glyph IDs', () {
      // startCharCode=0x1F600, endCharCode=0x1F603, startGlyphID=10
      // → {0x1F600: 10, 0x1F601: 11, 0x1F602: 12, 0x1F603: 13}
      final Uint8List bytes = _buildFormat12(<(int, int, int)>[
        (0x1F600, 0x1F603, 10),
      ]);
      final Map<int, int> result = parseCmapFormat12(BinaryReader(bytes));
      expect(result, <int, int>{
        0x1F600: 10,
        0x1F601: 11,
        0x1F602: 12,
        0x1F603: 13,
      });
    });
  });

  group('parseCmapFormat12: length validation', () {
    test('length < 16 + 12 * numGroups throws FontParseException', () {
      // numGroups=2 → required length=40; override to 39 → must throw.
      final Uint8List bytes = _buildFormat12(<(int, int, int)>[
        (0x41, 0x41, 1),
        (0x42, 0x42, 2),
      ], overrideLength: 39);
      expect(
        () => parseCmapFormat12(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });
  });

  group('parseCmapFormat12: empty groups', () {
    test('numGroups=0 returns empty map', () {
      final Uint8List bytes = _buildFormat12(<(int, int, int)>[]);
      final Map<int, int> result = parseCmapFormat12(BinaryReader(bytes));
      expect(result, isEmpty);
    });
  });

  group('parseCmapFormat12: inverted range guard', () {
    test('startCharCode > endCharCode throws FontParseException', () {
      // startCharCode=0x42 > endCharCode=0x41 → invalid per OpenType spec.
      final Uint8List bytes = _buildFormat12(<(int, int, int)>[
        (0x42, 0x41, 1),
      ]);
      expect(
        () => parseCmapFormat12(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });

    test(
      'startCharCode == endCharCode (single code point) parses normally',
      () {
        final Uint8List bytes = _buildFormat12(<(int, int, int)>[
          (0x41, 0x41, 1),
        ]);
        final Map<int, int> result = parseCmapFormat12(BinaryReader(bytes));
        expect(result, <int, int>{0x41: 1});
      },
    );
  });

  group('parseCmapFormat12: Unicode code point clamping', () {
    test(
      'endCharCode > 0x10FFFF clamps: code points above 0x10FFFF not in result',
      () {
        // Group spans 0x10FFFE..0x110001; only 0x10FFFE and 0x10FFFF should appear.
        final Uint8List bytes = _buildFormat12(<(int, int, int)>[
          (0x10FFFE, 0x110001, 1),
        ]);
        final Map<int, int> result = parseCmapFormat12(BinaryReader(bytes));
        expect(result.containsKey(0x10FFFE), isTrue);
        expect(result.containsKey(0x10FFFF), isTrue);
        expect(result.containsKey(0x110000), isFalse);
        expect(result.containsKey(0x110001), isFalse);
      },
    );

    test('endCharCode=0xFFFFFFFF (full uint32) completes without DoS', () {
      // A crafted font declares a single group spanning the entire uint32 range.
      // The loop must be clamped to 0x10FFFF or the test would hang.
      final Uint8List bytes = _buildFormat12(<(int, int, int)>[
        (0x10FF00, 0xFFFFFFFF, 1),
      ]);
      final Map<int, int> result = parseCmapFormat12(BinaryReader(bytes));
      // Only code points up to 0x10FFFF are inserted; above that are silently dropped.
      expect(result.containsKey(0x10FF00), isTrue);
      expect(result.containsKey(0x10FFFF), isTrue);
      expect(result.containsKey(0x110000), isFalse);
    });
  });

  group('parseCmapFormat12: out-of-range startCharCode handling', () {
    test(
      'group with startCharCode > 0x10FFFF is skipped: no mapping produced',
      () {
        // startCharCode=0x110000 is one past the last valid scalar.
        // The inner loop must not execute and the result must be empty.
        final Uint8List bytes = _buildFormat12(<(int, int, int)>[
          (0x110000, 0x110000, 1),
        ]);
        final Map<int, int> result = parseCmapFormat12(BinaryReader(bytes));
        expect(result, isEmpty);
      },
    );

    test('out-of-range startCharCode does not corrupt totalSpan: '
        'span guard still fires when valid groups exceed the limit', () {
      // startCharCode=0x200000 gives effectiveEnd - startCharCode + 1 = -983040.
      // That negative delta offsets 983040 / 16384 ≈ 60 groups worth of span,
      // keeping the apparent total below maxCmapFormat12Span even though
      // 69 × 16384 = 1,130,496 > 1,114,112 real code-point slots are covered.
      //
      // 70 valid groups all map 0x0000..0x3FFF (same range; the map only ever
      // reaches 16384 unique entries, well below maxGlyphs = 65535, so no
      // inner-loop exception fires before the span guard gets a chance).
      //
      // WITHOUT the fix: totalSpan = -983040 + 70*16384 = 163840 → no throw.
      // WITH the fix:    group 0 is skipped, totalSpan = 69*16384 = 1130496 > 1114112 → throws.
      final List<(int, int, int)> groups = <(int, int, int)>[
        (0x200000, 0x200000, 999), // invalid (startCharCode > 0x10FFFF)
        for (int k = 1; k <= 70; k++) (0x0000, 0x3FFF, k),
      ];
      final Uint8List bytes = _buildFormat12(groups);
      expect(
        () => parseCmapFormat12(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });
  });

  group('parseCmapFormat12: cumulative span guard', () {
    test(
      'two full-Unicode groups exceed maxCmapFormat12Span and throw FontParseException',
      () {
        // Group 1: U+0000..U+10FFFF (0x110000 iterations = exactly the limit).
        // Group 2: U+0000..U+0000   (1 more → total exceeds limit).
        // The pre-check must throw before any inner-loop iteration.
        final Uint8List bytes = _buildFormat12(<(int, int, int)>[
          (0x0000, 0x10FFFF, 1),
          (0x0000, 0x0000, 2),
        ]);
        expect(
          () => parseCmapFormat12(BinaryReader(bytes)),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test('group span below maxCmapFormat12Span parses normally', () {
      // Span = 0x5A - 0x41 + 1 = 26 << maxCmapFormat12Span → span guard must not fire.
      final Uint8List bytes = _buildFormat12(<(int, int, int)>[
        (0x41, 0x5A, 1),
      ]);
      expect(() => parseCmapFormat12(BinaryReader(bytes)), returnsNormally);
    });
  });
}
