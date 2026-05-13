import 'package:test/test.dart';
import 'package:glyph_path/src/exporters/fmt_coord.dart';

void main() {
  group('fmtCoord', () {
    test('integer value emits no decimal point', () {
      expect(fmtCoord(12.0), equals('12'));
    });

    test('short fractional value is preserved as-is', () {
      expect(fmtCoord(1.5), equals('1.5'));
    });

    test('long floating-point noise is rounded and stripped', () {
      expect(fmtCoord(49.583999999999996), equals('49.584'));
    });

    test('value with exactly 4 significant decimal places is preserved', () {
      expect(fmtCoord(3.1416), equals('3.1416'));
    });

    test('negative value is formatted correctly', () {
      expect(fmtCoord(-7.25), equals('-7.25'));
    });

    test('zero is emitted as integer', () {
      expect(fmtCoord(0.0), equals('0'));
    });
  });
}
