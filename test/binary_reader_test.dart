import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/binary_reader.dart';

void main() {
  group('BinaryReader.readUint8', () {
    test('reads correct value and advances cursor', () {
      final BinaryReader reader = BinaryReader(Uint8List.fromList(<int>[0x42]));
      expect(reader.readUint8(), equals(66));
      expect(reader.position, equals(1));
    });

    test('throws RangeError when reading past end', () {
      final BinaryReader reader = BinaryReader(Uint8List.fromList(<int>[0x01]));
      reader.readUint8();
      expect(() => reader.readUint8(), throwsA(isA<RangeError>()));
    });
  });

  group('BinaryReader.readUint16', () {
    test('reads [0x00, 0xFF] as 255 in BigEndian', () {
      final BinaryReader reader = BinaryReader(
        Uint8List.fromList(<int>[0x00, 0xFF]),
      );
      expect(reader.readUint16(), equals(255));
      expect(reader.position, equals(2));
    });

    test('reads [0x01, 0x00] as 256 in BigEndian', () {
      final BinaryReader reader = BinaryReader(
        Uint8List.fromList(<int>[0x01, 0x00]),
      );
      expect(reader.readUint16(), equals(256));
    });

    test('throws RangeError when fewer than 2 bytes remain', () {
      final BinaryReader reader = BinaryReader(Uint8List.fromList(<int>[0x01]));
      expect(() => reader.readUint16(), throwsA(isA<RangeError>()));
    });
  });

  group('BinaryReader.readInt16', () {
    test('reads positive int16', () {
      final BinaryReader reader = BinaryReader(
        Uint8List.fromList(<int>[0x00, 0x64]),
      );
      expect(reader.readInt16(), equals(100));
    });

    test('reads negative int16', () {
      final BinaryReader reader = BinaryReader(
        Uint8List.fromList(<int>[0xFF, 0x9C]),
      );
      expect(reader.readInt16(), equals(-100));
    });
  });

  group('BinaryReader.readUint32', () {
    test('reads [0x00, 0x01, 0x86, 0xA0] as 100000', () {
      final BinaryReader reader = BinaryReader(
        Uint8List.fromList(<int>[0x00, 0x01, 0x86, 0xA0]),
      );
      expect(reader.readUint32(), equals(100000));
      expect(reader.position, equals(4));
    });

    test('throws RangeError when fewer than 4 bytes remain', () {
      final BinaryReader reader = BinaryReader(
        Uint8List.fromList(<int>[0x00, 0x01, 0x02]),
      );
      expect(() => reader.readUint32(), throwsA(isA<RangeError>()));
    });
  });

  group('BinaryReader.readInt32', () {
    test('reads negative int32', () {
      final BinaryReader reader = BinaryReader(
        Uint8List.fromList(<int>[0xFF, 0xFF, 0xFF, 0x9C]),
      );
      expect(reader.readInt32(), equals(-100));
    });
  });

  group('BinaryReader.seek', () {
    test('seeks to offset and reads correct byte', () {
      final BinaryReader reader = BinaryReader(
        Uint8List.fromList(<int>[0x00, 0x11, 0x22, 0x33]),
      );
      reader.seek(2);
      expect(reader.readUint8(), equals(0x22));
    });

    test('throws RangeError on out-of-bounds seek', () {
      final BinaryReader reader = BinaryReader(
        Uint8List.fromList(<int>[0x00, 0x01]),
      );
      expect(() => reader.seek(5), throwsA(isA<RangeError>()));
    });
  });

  group('BinaryReader.readF2Dot14', () {
    test('decodes 0x4000 to 1.0', () {
      final BinaryReader reader = BinaryReader(
        Uint8List.fromList(<int>[0x40, 0x00]),
      );
      expect(reader.readF2Dot14(), equals(1.0));
    });

    test('decodes 0x0000 to 0.0', () {
      final BinaryReader reader = BinaryReader(
        Uint8List.fromList(<int>[0x00, 0x00]),
      );
      expect(reader.readF2Dot14(), equals(0.0));
    });

    test('decodes 0xC000 to -1.0', () {
      final BinaryReader reader = BinaryReader(
        Uint8List.fromList(<int>[0xC0, 0x00]),
      );
      expect(reader.readF2Dot14(), equals(-1.0));
    });
  });

  group('BinaryReader.length', () {
    test('returns total buffer byte count', () {
      final BinaryReader reader = BinaryReader(
        Uint8List.fromList(<int>[0x01, 0x02, 0x03, 0x04, 0x05, 0x06]),
      );
      expect(reader.length, equals(6));
    });

    test('is independent of cursor position', () {
      final BinaryReader reader = BinaryReader(
        Uint8List.fromList(<int>[0x01, 0x02, 0x03, 0x04, 0x05, 0x06]),
      );
      reader.seek(4);
      expect(reader.length, equals(6));
    });
  });

  group('BinaryReader.debugAllocationCount', () {
    setUp(BinaryReader.resetDebugAllocationCount);

    test('increments count on each instantiation in debug build', () {
      BinaryReader(Uint8List.fromList(<int>[0x00]));
      BinaryReader(Uint8List.fromList(<int>[0x01]));
      expect(BinaryReader.debugAllocationCount, equals(2));
    });
  });

  group('BinaryReader.slice', () {
    test('returns reader whose length equals the requested length', () {
      final BinaryReader reader = BinaryReader(
        Uint8List.fromList(<int>[0, 1, 2, 3, 4, 5, 6, 7, 8, 9]),
      );
      final BinaryReader sliced = reader.slice(2, 5);
      expect(sliced.length, equals(5));
      expect(sliced.position, equals(0));
    });

    test('reads bytes from the correct offset in the original buffer', () {
      final BinaryReader reader = BinaryReader(
        Uint8List.fromList(<int>[0x00, 0x01, 0x02, 0x03, 0x04]),
      );
      final BinaryReader sliced = reader.slice(1, 3);
      expect(sliced.readUint8(), equals(0x01));
    });

    test('throws RangeError when reading past the slice end', () {
      final BinaryReader reader = BinaryReader(
        Uint8List.fromList(<int>[0x00, 0x01, 0x02, 0x03]),
      );
      final BinaryReader sliced = reader.slice(0, 2);
      sliced.readUint8();
      sliced.readUint8();
      expect(() => sliced.readUint8(), throwsA(isA<RangeError>()));
    });

    test('throws RangeError when offset + length exceeds original buffer', () {
      final BinaryReader reader = BinaryReader(
        Uint8List.fromList(<int>[0, 1, 2, 3, 4, 5, 6, 7, 8, 9]),
      );
      expect(() => reader.slice(8, 5), throwsA(isA<RangeError>()));
    });
  });

  group('BinaryReader random access', () {
    test('readUint16At does not move cursor', () {
      final Uint8List data = Uint8List.fromList(<int>[
        0x00,
        0x00,
        0x00,
        0x00,
        0x01,
        0xFF,
      ]);
      final BinaryReader reader = BinaryReader(data);
      expect(reader.readUint16At(4), equals(0x01FF));
      expect(reader.position, equals(0));
    });

    test('readUint32At does not move cursor', () {
      final Uint8List data = Uint8List.fromList(<int>[
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
        0x01,
        0x86,
        0xA0,
      ]);
      final BinaryReader reader = BinaryReader(data);
      expect(reader.readUint32At(4), equals(100000));
      expect(reader.position, equals(0));
    });

    test('readInt16At does not move cursor', () {
      final Uint8List data = Uint8List.fromList(<int>[
        0x00,
        0x00,
        0x00,
        0x00,
        0xFF,
        0x9C,
      ]);
      final BinaryReader reader = BinaryReader(data);
      expect(reader.readInt16At(4), equals(-100));
      expect(reader.position, equals(0));
    });
  });

  group('empty and undersized buffer reads throw RangeError', () {
    test('readUint8() on empty buffer throws RangeError', () {
      final BinaryReader reader = BinaryReader(Uint8List(0));
      expect(() => reader.readUint8(), throwsA(isA<RangeError>()));
    });

    test('readUint16() on empty buffer throws RangeError', () {
      final BinaryReader reader = BinaryReader(Uint8List(0));
      expect(() => reader.readUint16(), throwsA(isA<RangeError>()));
    });

    test('readUint32() on empty buffer throws RangeError', () {
      final BinaryReader reader = BinaryReader(Uint8List(0));
      expect(() => reader.readUint32(), throwsA(isA<RangeError>()));
    });

    test('readUint32() on 1-byte buffer throws RangeError', () {
      final BinaryReader reader = BinaryReader(Uint8List.fromList(<int>[0x01]));
      expect(() => reader.readUint32(), throwsA(isA<RangeError>()));
    });

    test('readUint16At(0) on empty buffer throws RangeError', () {
      final BinaryReader reader = BinaryReader(Uint8List(0));
      expect(() => reader.readUint16At(0), throwsA(isA<RangeError>()));
    });
  });

  group('BinaryReader.bytes', () {
    test('length matches input buffer size', () {
      final Uint8List input = Uint8List.fromList(<int>[0x11, 0x22, 0x33, 0x44]);
      final BinaryReader reader = BinaryReader(input);
      expect(reader.bytes.length, equals(4));
    });

    test('content matches readUint8At for every index', () {
      final Uint8List input = Uint8List.fromList(<int>[0x0A, 0x1B, 0x2C, 0x3D]);
      final BinaryReader reader = BinaryReader(input);
      for (int i = 0; i < input.length; i++) {
        expect(reader.bytes[i], equals(reader.readUint8At(i)));
      }
    });

    test('does not advance the cursor position', () {
      final BinaryReader reader = BinaryReader(
        Uint8List.fromList(<int>[0x01, 0x02, 0x03]),
      );
      reader.seek(1);
      // Access bytes without using the result — we only care about cursor.
      reader.bytes;
      expect(reader.position, equals(1));
    });

    test('sublist returns the correct byte range', () {
      final Uint8List input = Uint8List.fromList(<int>[
        0x10,
        0x20,
        0x30,
        0x40,
        0x50,
      ]);
      final BinaryReader reader = BinaryReader(input);
      expect(reader.bytes.sublist(1, 4), equals(<int>[0x20, 0x30, 0x40]));
    });
  });
}
