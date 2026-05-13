import 'package:test/test.dart';
import 'package:glyph_path/src/path_commands.dart';
import 'package:glyph_path/src/exporters/svg_exporter.dart';

void main() {
  TextPathResult result0(List<PathCommand> commands) => TextPathResult(
    commands: commands,
    unitsPerEm: 1000,
    ascender: 800,
    descender: -200,
  );

  group('toSvgPathData', () {
    test('MoveTo generates M command', () {
      final TextPathResult result = result0(<PathCommand>[MoveTo(10.0, 20.0)]);
      expect(result.toSvgPathData(), contains('M 10 20'));
    });

    test('LineTo generates L command', () {
      final TextPathResult result = result0(<PathCommand>[LineTo(30.0, 40.0)]);
      expect(result.toSvgPathData(), contains('L 30 40'));
    });

    test('QuadTo generates Q command', () {
      final TextPathResult result = result0(<PathCommand>[
        QuadTo(5.0, 10.0, 20.0, 30.0),
      ]);
      expect(result.toSvgPathData(), contains('Q 5 10 20 30'));
    });

    test('CubicTo generates C command', () {
      final TextPathResult result = result0(<PathCommand>[
        CubicTo(1.0, 2.0, 3.0, 4.0, 5.0, 6.0),
      ]);
      expect(result.toSvgPathData(), contains('C 1 2 3 4 5 6'));
    });

    test('ClosePath generates Z command', () {
      final TextPathResult result = result0(<PathCommand>[ClosePath()]);
      expect(result.toSvgPathData(), contains('Z'));
    });

    test('empty commands returns empty string', () {
      final TextPathResult result = result0(<PathCommand>[]);
      expect(result.toSvgPathData(), equals(''));
    });

    test('multiple commands are space-separated', () {
      final TextPathResult result = result0(<PathCommand>[
        MoveTo(0.0, 0.0),
        LineTo(10.0, 0.0),
        ClosePath(),
      ]);
      final String svg = result.toSvgPathData();
      expect(svg, contains('M 0 0'));
      expect(svg, contains('L 10 0'));
      expect(svg, contains('Z'));
    });

    test('floating-point noise is rounded to 4 decimal places', () {
      final TextPathResult result = result0(<PathCommand>[
        MoveTo(49.583999999999996, 0.0),
      ]);
      expect(result.toSvgPathData(), contains('49.584'));
    });

    test('integer coordinates are emitted without decimal point', () {
      final TextPathResult result = result0(<PathCommand>[
        LineTo(100.0, 200.0),
      ]);
      expect(result.toSvgPathData(), equals('L 100 200'));
    });
  });
}
