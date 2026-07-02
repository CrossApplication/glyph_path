import 'package:test/test.dart';
import 'package:glyph_path/glyph_path.dart';

void main() {
  group('FontParseException', () {
    test('can be created with message only', () {
      final FontParseException ex = FontParseException('invalid magic number');
      expect(ex.message, equals('invalid magic number'));
      expect(ex.offset, isNull);
    });

    test('can be created with message and offset', () {
      final FontParseException ex = FontParseException(
        'table out of bounds',
        offset: 12,
      );
      expect(ex.message, equals('table out of bounds'));
      expect(ex.offset, equals(12));
    });

    test('toString includes message and offset when both present', () {
      final FontParseException ex = FontParseException('bad data', offset: 42);
      expect(ex.toString(), contains('bad data'));
      expect(ex.toString(), contains('42'));
    });

    test('toString contains message when offset is null', () {
      final FontParseException ex = FontParseException('bad data');
      expect(ex.toString(), contains('bad data'));
    });

    test('is catchable as Exception', () {
      Exception? caught;
      try {
        throw FontParseException('test');
      } on Exception catch (e) {
        caught = e;
      }
      expect(caught, isA<Exception>());
    });
  });
}
