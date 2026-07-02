import 'package:test/test.dart';
import 'package:glyph_path/src/path_commands.dart';
import 'package:glyph_path/src/exporters/svg_exporter.dart';

void main() {
  TextPathResult _makeResult(List<PathCommand> commands) {
    final Contour c = Contour(
      commands: List<PathCommand>.unmodifiable(commands),
      winding: WindingDirection.clockwise,
      signedArea: 0.0,
    );
    final GlyphPathResult g = GlyphPathResult(
      contours: <Contour>[c],
      positionX: 0.0,
      advanceWidth: 0.0,
      bounds: const GlyphBounds.zero(),
      sourceText: '',
    );
    return TextPathResult(
      glyphs: <GlyphPathResult>[g],
      unitsPerEm: 1000,
      ascender: 800,
      descender: -200,
      scale: 1.0,
    );
  }

  group('toSvgPathData', () {
    test('MoveTo generates M command', () {
      final TextPathResult result = _makeResult(<PathCommand>[
        MoveTo(10.0, 20.0),
      ]);
      expect(result.toSvgPathData(), contains('M 10 20'));
    });

    test('LineTo generates L command', () {
      final TextPathResult result = _makeResult(<PathCommand>[
        LineTo(30.0, 40.0),
      ]);
      expect(result.toSvgPathData(), contains('L 30 40'));
    });

    test('QuadTo generates Q command', () {
      final TextPathResult result = _makeResult(<PathCommand>[
        QuadTo(5.0, 10.0, 20.0, 30.0),
      ]);
      expect(result.toSvgPathData(), contains('Q 5 10 20 30'));
    });

    test('CubicTo generates C command', () {
      final TextPathResult result = _makeResult(<PathCommand>[
        CubicTo(1.0, 2.0, 3.0, 4.0, 5.0, 6.0),
      ]);
      expect(result.toSvgPathData(), contains('C 1 2 3 4 5 6'));
    });

    test('ClosePath generates Z command', () {
      final TextPathResult result = _makeResult(<PathCommand>[ClosePath()]);
      expect(result.toSvgPathData(), contains('Z'));
    });

    test('empty commands returns empty string', () {
      final TextPathResult result = _makeResult(<PathCommand>[]);
      expect(result.toSvgPathData(), equals(''));
    });

    test('multiple commands are space-separated', () {
      final TextPathResult result = _makeResult(<PathCommand>[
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
      final TextPathResult result = _makeResult(<PathCommand>[
        MoveTo(49.583999999999996, 0.0),
      ]);
      expect(result.toSvgPathData(), contains('49.584'));
    });

    test('integer coordinates are emitted without decimal point', () {
      final TextPathResult result = _makeResult(<PathCommand>[
        LineTo(100.0, 200.0),
      ]);
      expect(result.toSvgPathData(), equals('L 100 200'));
    });

    test(
      'produces complete output for all commands (commands evaluated once)',
      () {
        // Verifies that toSvgPathData() evaluates commands exactly once:
        // the local variable `cmds = commands` is used for both the empty-check
        // and the map(), so all commands appear in the output.
        final TextPathResult result = _makeResult(<PathCommand>[
          MoveTo(0.0, 0.0),
          LineTo(100.0, 0.0),
          LineTo(100.0, 100.0),
          ClosePath(),
        ]);
        expect(result.toSvgPathData(), equals('M 0 0 L 100 0 L 100 100 Z'));
      },
    );
  });
}
