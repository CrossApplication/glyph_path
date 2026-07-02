import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/font_header.dart';

void main() {
  group('parseOffsetTable', () {
    test('parses sfVersion 0x00010000 and numTables', () {
      final Uint8List bytes = Uint8List.fromList(<int>[
        0x00, 0x01, 0x00, 0x00, // sfVersion = 0x00010000
        0x00, 0x0A, // numTables = 10
        0x00, 0x80, // searchRange
        0x00, 0x03, // entrySelector
        0x00, 0x30, // rangeShift
      ]);
      final BinaryReader reader = BinaryReader(bytes);
      final OffsetTable table = parseOffsetTable(reader);
      expect(table.sfVersion, equals(0x00010000));
      expect(table.numTables, equals(10));
    });

    test('parses "true" sfVersion (0x74727565)', () {
      final Uint8List bytes = Uint8List.fromList(<int>[
        0x74, 0x72, 0x75, 0x65, // 'true'
        0x00, 0x03, // numTables = 3
        0x00, 0x20,
        0x00, 0x01,
        0x00, 0x10,
      ]);
      final BinaryReader reader = BinaryReader(bytes);
      final OffsetTable table = parseOffsetTable(reader);
      expect(table.sfVersion, equals(0x74727565));
      expect(table.numTables, equals(3));
    });

    test('throws FontParseException for unsupported sfVersion', () {
      final Uint8List bytes = Uint8List.fromList(<int>[
        0xDE, 0xAD, 0xBE, 0xEF, // invalid
        0x00, 0x01,
        0x00, 0x10,
        0x00, 0x00,
        0x00, 0x10,
      ]);
      final BinaryReader reader = BinaryReader(bytes);
      expect(
        () => parseOffsetTable(reader),
        throwsA(isA<FontParseException>()),
      );
    });

    test(
      'error message lists all four valid sfVersion values including typ1',
      () {
        final Uint8List bytes = Uint8List.fromList(<int>[
          0xDE, 0xAD, 0xBE, 0xEF, // invalid
          0x00, 0x01,
          0x00, 0x10,
          0x00, 0x00,
          0x00, 0x10,
        ]);
        final BinaryReader reader = BinaryReader(bytes);
        expect(
          () => parseOffsetTable(reader),
          throwsA(
            isA<FontParseException>().having(
              (FontParseException e) => e.message,
              'message',
              allOf(
                contains('0x00010000'),
                contains('0x74727565'),
                contains('0x4F54544F'),
                contains('0x74797031'),
                contains('"typ1"'),
              ),
            ),
          ),
        );
      },
    );
  });

  group('parseTableDirectory', () {
    Uint8List buildTableEntry(
      String tag,
      int checksum,
      int offset,
      int length,
    ) {
      final List<int> bytes = List<int>.filled(16, 0);
      for (int i = 0; i < 4; i++) {
        bytes[i] = tag.codeUnitAt(i);
      }
      bytes[4] = (checksum >> 24) & 0xFF;
      bytes[5] = (checksum >> 16) & 0xFF;
      bytes[6] = (checksum >> 8) & 0xFF;
      bytes[7] = checksum & 0xFF;
      bytes[8] = (offset >> 24) & 0xFF;
      bytes[9] = (offset >> 16) & 0xFF;
      bytes[10] = (offset >> 8) & 0xFF;
      bytes[11] = offset & 0xFF;
      bytes[12] = (length >> 24) & 0xFF;
      bytes[13] = (length >> 16) & 0xFF;
      bytes[14] = (length >> 8) & 0xFF;
      bytes[15] = length & 0xFF;
      return Uint8List.fromList(bytes);
    }

    test('returns map with correct offset and length for cmap', () {
      final Uint8List entry = buildTableEntry('cmap', 0, 256, 512);
      final BinaryReader reader = BinaryReader(entry);
      final Map<String, TableEntry> dir = parseTableDirectory(reader, 1);
      expect(dir['cmap'], isNotNull);
      expect(dir['cmap']!.offset, equals(256));
      expect(dir['cmap']!.length, equals(512));
    });

    test('returns null for tags not in directory', () {
      final Uint8List entry = buildTableEntry('head', 0, 128, 64);
      final BinaryReader reader = BinaryReader(entry);
      final Map<String, TableEntry> dir = parseTableDirectory(reader, 1);
      expect(dir['glyf'], isNull);
    });

    test('reads exactly numTables entries', () {
      final Uint8List entry1 = buildTableEntry('head', 0, 100, 54);
      final Uint8List entry2 = buildTableEntry('cmap', 0, 200, 100);
      final Uint8List entry3 = buildTableEntry('glyf', 0, 300, 2000);
      final Uint8List all = Uint8List.fromList(<int>[
        ...entry1,
        ...entry2,
        ...entry3,
      ]);
      final BinaryReader reader = BinaryReader(all);
      final Map<String, TableEntry> dir = parseTableDirectory(reader, 3);
      expect(dir.length, equals(3));
      expect(dir.containsKey('head'), isTrue);
      expect(dir.containsKey('cmap'), isTrue);
      expect(dir.containsKey('glyf'), isTrue);
    });
  });
}
