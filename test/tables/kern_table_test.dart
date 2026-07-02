import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/font_header.dart';
import 'package:glyph_path/src/resource_limits.dart';
import 'package:glyph_path/src/tables/kern.dart';

/// Builds a kern table binary with a single format 0 subtable containing [pairs].
Uint8List _buildKernTable(List<(int left, int right, int value)> pairs) {
  // subtable: 6-byte header + 8-byte format-0 header + 6 bytes per pair
  final int subtableLength = 6 + 8 + pairs.length * 6;
  final Uint8List bytes = Uint8List(4 + subtableLength);
  final ByteData v = ByteData.sublistView(bytes);
  int pos = 0;

  // Table header
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // version = 0
  v.setUint16(pos, 1, Endian.big);
  pos += 2; // nTables = 1

  // Subtable header
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // subtable version
  v.setUint16(pos, subtableLength, Endian.big);
  pos += 2; // length
  v.setUint16(pos, 0x0001, Endian.big);
  pos += 2; // coverage: format=0, horizontal

  // Format 0 body
  v.setUint16(pos, pairs.length, Endian.big);
  pos += 2; // nPairs
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // searchRange
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // entrySelector
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // rangeShift

  for (final (int, int, int) p in pairs) {
    v.setUint16(pos, p.$1, Endian.big);
    pos += 2;
    v.setUint16(pos, p.$2, Endian.big);
    pos += 2;
    v.setInt16(pos, p.$3, Endian.big);
    pos += 2;
  }

  return bytes;
}

// Max pairs that fit within one format-0 subtable: floor((65535 - 14) / 6).
const int _maxPairsPerSubtable = 10920;

/// Builds a kern table binary with multiple format 0 subtables.
Uint8List _buildMultiSubtableKernTable(
  List<List<(int left, int right, int value)>> subtables,
) {
  int totalSize = 4;
  for (final List<(int, int, int)> pairs in subtables) {
    totalSize += 14 + pairs.length * 6;
  }
  final Uint8List bytes = Uint8List(totalSize);
  final ByteData v = ByteData.sublistView(bytes);
  int pos = 0;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, subtables.length, Endian.big);
  pos += 2;
  for (final List<(int, int, int)> pairs in subtables) {
    final int subtableLength = 14 + pairs.length * 6;
    assert(subtableLength <= 65535);
    v.setUint16(pos, 0, Endian.big);
    pos += 2;
    v.setUint16(pos, subtableLength, Endian.big);
    pos += 2;
    v.setUint16(pos, 0x0001, Endian.big);
    pos += 2;
    v.setUint16(pos, pairs.length, Endian.big);
    pos += 2;
    v.setUint16(pos, 0, Endian.big);
    pos += 2;
    v.setUint16(pos, 0, Endian.big);
    pos += 2;
    v.setUint16(pos, 0, Endian.big);
    pos += 2;
    for (final (int, int, int) p in pairs) {
      v.setUint16(pos, p.$1, Endian.big);
      pos += 2;
      v.setUint16(pos, p.$2, Endian.big);
      pos += 2;
      v.setInt16(pos, p.$3, Endian.big);
      pos += 2;
    }
  }
  return bytes;
}

/// Builds a kern table with one subtable per entry in [subtables].
/// Each entry is (coverage, pairs) where coverage is the full 16-bit field
/// (high byte = format, low byte = flags).
Uint8List _buildKernTableWithCoverages(
  List<(int coverage, List<(int, int, int)> pairs)> subtables,
) {
  int totalSize = 4;
  for (final (_, List<(int, int, int)> pairs) in subtables) {
    totalSize += 14 + pairs.length * 6;
  }
  final Uint8List bytes = Uint8List(totalSize);
  final ByteData v = ByteData.sublistView(bytes);
  int pos = 0;
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // table version
  v.setUint16(pos, subtables.length, Endian.big);
  pos += 2; // nTables
  for (final (int coverage, List<(int, int, int)> pairs) in subtables) {
    final int subtableLength = 14 + pairs.length * 6;
    v.setUint16(pos, 0, Endian.big);
    pos += 2; // subtable version
    v.setUint16(pos, subtableLength, Endian.big);
    pos += 2; // length
    v.setUint16(pos, coverage, Endian.big);
    pos += 2; // coverage
    v.setUint16(pos, pairs.length, Endian.big);
    pos += 2; // nPairs
    v.setUint16(pos, 0, Endian.big);
    pos += 2; // searchRange
    v.setUint16(pos, 0, Endian.big);
    pos += 2; // entrySelector
    v.setUint16(pos, 0, Endian.big);
    pos += 2; // rangeShift
    for (final (int, int, int) p in pairs) {
      v.setUint16(pos, p.$1, Endian.big);
      pos += 2;
      v.setUint16(pos, p.$2, Endian.big);
      pos += 2;
      v.setInt16(pos, p.$3, Endian.big);
      pos += 2;
    }
  }
  return bytes;
}

/// Builds a kern table with a single subtable whose coverage high-byte is [format].
Uint8List _buildKernTableWithFormat(int format) {
  // Just the 6-byte subtable header, no body (length = 6)
  final Uint8List bytes = Uint8List(4 + 6);
  final ByteData v = ByteData.sublistView(bytes);
  v.setUint16(0, 0, Endian.big); // table version
  v.setUint16(2, 1, Endian.big); // nTables = 1
  v.setUint16(4, 0, Endian.big); // subtable version
  v.setUint16(6, 6, Endian.big); // length = 6
  v.setUint16(8, format << 8, Endian.big); // coverage: high byte = format
  return bytes;
}

void main() {
  group('parseKern', () {
    test('parses format 0 pairs correctly', () {
      final Uint8List bytes = _buildKernTable(<(int, int, int)>[
        (1, 2, -80),
        (3, 4, 50),
      ]);
      final Map<int, int> result = parseKern(BinaryReader(bytes));
      expect(result[(1 << 16) | 2], equals(-80));
      expect(result[(3 << 16) | 4], equals(50));
      expect(result.length, equals(2));
    });

    test('empty format 0 subtable returns empty map', () {
      final Uint8List bytes = _buildKernTable(<(int, int, int)>[]);
      final Map<int, int> result = parseKern(BinaryReader(bytes));
      expect(result, isEmpty);
    });

    test('Apple-format header (version 0x00010000) returns empty map instead '
        'of misreading nTables from the wrong bytes', () {
      // Apple's kern table version is a Fixed 0x00010000 (4 bytes), followed
      // by a uint32 nTables — a completely different layout from the
      // Microsoft/OpenType uint16+uint16 header this parser implements.
      // Bytes: 00 01 00 00 (version) | 00 00 00 03 (nTables=3, Apple layout)
      // followed by garbage that looks nothing like a valid Microsoft
      // subtable header, to prove the parser never attempts to read it as
      // one.
      final Uint8List bytes = Uint8List.fromList(<int>[
        0x00, 0x01, 0x00, 0x00, // Apple version = 0x00010000
        0x00, 0x00, 0x00, 0x03, // Apple nTables = 3
        0xFF, 0xFF, 0xFF, 0xFF, // garbage that would corrupt MS-format parsing
      ]);
      final Map<int, int> result = parseKern(BinaryReader(bytes));
      expect(result, isEmpty);
    });

    test(
      'Apple-format header shorter than a full nTables field does not throw',
      () {
        // Only the 4-byte version field is present; detecting the Apple
        // version must short-circuit before any attempt to read past it.
        final Uint8List bytes = Uint8List.fromList(<int>[
          0x00,
          0x01,
          0x00,
          0x00,
        ]);
        expect(() => parseKern(BinaryReader(bytes)), returnsNormally);
        expect(parseKern(BinaryReader(bytes)), isEmpty);
      },
    );

    test('unknown subtable format is skipped without throwing', () {
      final Uint8List bytes = _buildKernTableWithFormat(
        2,
      ); // format 2 is unknown
      expect(() => parseKern(BinaryReader(bytes)), returnsNormally);
      final Map<int, int> result = parseKern(BinaryReader(bytes));
      expect(result, isEmpty);
    });

    test(
      'throws FontParseException when table header is truncated (< 4 bytes)',
      () {
        final Uint8List bytes = Uint8List(3);
        expect(
          () => parseKern(BinaryReader(bytes)),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test(
      'throws FontParseException when < 6 bytes remain for subtable header',
      () {
        // 4-byte table header with nTables=1, then only 5 bytes: not enough for
        // the 6-byte subtable header.
        final Uint8List bytes = Uint8List(9);
        final ByteData v = ByteData.sublistView(bytes);
        v.setUint16(0, 0, Endian.big); // version
        v.setUint16(2, 1, Endian.big); // nTables = 1
        expect(
          () => parseKern(BinaryReader(bytes)),
          throwsA(isA<FontParseException>()),
        );
      },
    );

    test('throws FontParseException when subtable length < 6', () {
      final Uint8List bytes = Uint8List(10); // 4 header + 6 subtable header
      final ByteData v = ByteData.sublistView(bytes);
      v.setUint16(0, 0, Endian.big); // version
      v.setUint16(2, 1, Endian.big); // nTables = 1
      v.setUint16(4, 0, Endian.big); // subtable version
      v.setUint16(6, 5, Endian.big); // length = 5 (too short)
      v.setUint16(8, 0x0200, Endian.big); // coverage: format = 2
      expect(
        () => parseKern(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });

    test('length == 6 unknown format subtable is skipped without throwing', () {
      final Uint8List bytes = _buildKernTableWithFormat(2); // length = 6
      expect(() => parseKern(BinaryReader(bytes)), returnsNormally);
      final Map<int, int> result = parseKern(BinaryReader(bytes));
      expect(result, isEmpty);
    });

    test('throws FontParseException when duplicate pairs across subtables '
        'exhaust the cumulative limit', () {
      // All pairs share key (1,2): result.length stays at 1 but
      // parsedPairCount grows. 7 subtables × 10920 = 76440 > 65535.
      const (int, int, int) pair = (1, 2, -10);
      final List<List<(int, int, int)>> subtables =
          List<List<(int, int, int)>>.generate(
            7,
            (int _) => List<(int, int, int)>.filled(_maxPairsPerSubtable, pair),
          );
      final Uint8List bytes = _buildMultiSubtableKernTable(subtables);
      expect(
        () => parseKern(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });

    test('throws FontParseException when duplicate pairs within one subtable '
        'exhaust the cumulative limit', () {
      // Subtables 1-6: 10920 unique pairs each → parsedPairCount = 65520.
      // Subtable 7: 16 pairs all with key (0xFFFF, 0xFFFF) → guard fires
      // at the 16th pair (parsedPairCount = 65535 ≥ maxKernPairs).
      // With the buggy result.length guard: only 1 new key added in
      // subtable 7, so result.length = 65521 — guard never fires.
      final List<List<(int, int, int)>> subtables = <List<(int, int, int)>>[
        for (int s = 0; s < 6; s++)
          List<(int, int, int)>.generate(
            _maxPairsPerSubtable,
            (int i) => (s * _maxPairsPerSubtable + i, 0, 0),
          ),
        List<(int, int, int)>.filled(16, (0xFFFF, 0xFFFF, -20)),
      ];
      final Uint8List bytes = _buildMultiSubtableKernTable(subtables);
      expect(
        () => parseKern(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });

    test('accepts exactly maxKernPairs unique pairs across subtables without '
        'throwing', () {
      // 6 subtables × 10920 + 1 subtable × 15 = 65535 = maxKernPairs.
      const int tail = ResourceLimits.maxKernPairs - 6 * _maxPairsPerSubtable;
      final List<List<(int, int, int)>> subtables = <List<(int, int, int)>>[
        for (int s = 0; s < 6; s++)
          List<(int, int, int)>.generate(
            _maxPairsPerSubtable,
            (int i) => (s * _maxPairsPerSubtable + i, 0, 0),
          ),
        List<(int, int, int)>.generate(
          tail,
          (int i) => (6 * _maxPairsPerSubtable + i, 0, 0),
        ),
      ];
      final Uint8List bytes = _buildMultiSubtableKernTable(subtables);
      expect(() => parseKern(BinaryReader(bytes)), returnsNormally);
    });

    test('works when called with a pre-sliced reader', () {
      // Prepend 10 garbage bytes before the kern table
      final Uint8List kernBytes = _buildKernTable(<(int, int, int)>[
        (5, 6, -40),
      ]);
      final Uint8List bytes = Uint8List(10 + kernBytes.length);
      bytes.setRange(10, 10 + kernBytes.length, kernBytes);
      final Map<int, int> result = parseKern(
        BinaryReader(bytes).slice(10, kernBytes.length),
      );
      expect(result[(5 << 16) | 6], equals(-40));
    });

    test('vertical subtable (bit 0 = 0) is skipped and returns empty map', () {
      // coverage = 0x0000: format=0, bit 0=0 (vertical)
      final Uint8List bytes = _buildKernTableWithCoverages(
        <(int, List<(int, int, int)>)>[
          (0x0000, <(int, int, int)>[(1, 2, -80)]),
        ],
      );
      final Map<int, int> result = parseKern(BinaryReader(bytes));
      expect(result, isEmpty);
    });

    test(
      'minimum-values subtable (bit 1 = 1) is skipped and returns empty map',
      () {
        // coverage = 0x0003: format=0, bit 0=1 (horizontal), bit 1=1 (minimum values)
        final Uint8List bytes = _buildKernTableWithCoverages(
          <(int, List<(int, int, int)>)>[
            (0x0003, <(int, int, int)>[(1, 2, -80)]),
          ],
        );
        final Map<int, int> result = parseKern(BinaryReader(bytes));
        expect(result, isEmpty);
      },
    );

    test(
      'cross-stream subtable (bit 2 = 1) is skipped and returns empty map',
      () {
        // coverage = 0x0005: format=0, bit 0=1 (horizontal), bit 2=1 (cross-stream)
        final Uint8List bytes = _buildKernTableWithCoverages(
          <(int, List<(int, int, int)>)>[
            (0x0005, <(int, int, int)>[(1, 2, -80)]),
          ],
        );
        final Map<int, int> result = parseKern(BinaryReader(bytes));
        expect(result, isEmpty);
      },
    );

    test(
      'mixed horizontal and vertical subtables: only horizontal pairs returned',
      () {
        // Subtable 1: coverage=0x0001 (horizontal), pair (1,2,-80)
        // Subtable 2: coverage=0x0000 (vertical), pair (3,4,50) — must be skipped
        final Uint8List bytes = _buildKernTableWithCoverages(
          <(int, List<(int, int, int)>)>[
            (0x0001, <(int, int, int)>[(1, 2, -80)]),
            (0x0000, <(int, int, int)>[(3, 4, 50)]),
          ],
        );
        final Map<int, int> result = parseKern(BinaryReader(bytes));
        expect(result[(1 << 16) | 2], equals(-80));
        expect(result.containsKey((3 << 16) | 4), isFalse);
        expect(result.length, equals(1));
      },
    );
  });
}
