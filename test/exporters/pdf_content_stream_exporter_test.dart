// Tests run via `dart test` (no Flutter), which verifies Pure Dart compliance.
import 'package:test/test.dart';
import 'package:glyph_path/src/path_commands.dart';
import 'package:glyph_path/src/exporters/pdf_content_stream_exporter.dart';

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

void main() {
  group('toPdfContentStream', () {
    test('MoveTo generates m operator', () {
      final TextPathResult result = _makeResult(<PathCommand>[
        MoveTo(10.0, 20.0),
      ]);
      expect(result.toPdfContentStream(), contains('10 20 m'));
    });

    test('LineTo generates l operator', () {
      final TextPathResult result = _makeResult(<PathCommand>[
        LineTo(30.0, 40.0),
      ]);
      expect(result.toPdfContentStream(), contains('30 40 l'));
    });

    test('CubicTo generates c operator', () {
      final TextPathResult result = _makeResult(<PathCommand>[
        CubicTo(1.0, 2.0, 3.0, 4.0, 5.0, 6.0),
      ]);
      expect(result.toPdfContentStream(), contains('1 2 3 4 5 6 c'));
    });

    test('ClosePath generates h operator', () {
      final TextPathResult result = _makeResult(<PathCommand>[ClosePath()]);
      expect(result.toPdfContentStream(), contains('h'));
    });

    test('empty commands returns empty string', () {
      final TextPathResult result = _makeResult(<PathCommand>[]);
      expect(result.toPdfContentStream(), equals(''));
    });

    group('QuadTo degree elevation', () {
      test('QuadTo at origin (0,0) is elevated to cubic c operator', () {
        // P0=(0,0), P1=(6,0), P2=(6,6)
        // CP1 = (0,0) + 2/3*(6,0) = (4,0)
        // CP2 = (6,6) + 2/3*((6,0)-(6,6)) = (6,2)
        final TextPathResult result = _makeResult(<PathCommand>[
          QuadTo(6.0, 0.0, 6.0, 6.0),
        ]);
        expect(result.toPdfContentStream(), contains('4 0 6 2 6 6 c'));
      });

      test('QuadTo current point is updated by MoveTo', () {
        // P0=(3,3) from MoveTo, P1=(9,3), P2=(9,9)
        // CP1 = (3,3) + 2/3*(6,0) = (7,3)
        // CP2 = (9,9) + 2/3*(0,-6) = (9,5)
        final TextPathResult result = _makeResult(<PathCommand>[
          MoveTo(3.0, 3.0),
          QuadTo(9.0, 3.0, 9.0, 9.0),
        ]);
        expect(result.toPdfContentStream(), contains('7 3 9 5 9 9 c'));
      });

      test('QuadTo current point is updated by LineTo', () {
        // P0=(3,0) from LineTo, P1=(3,3), P2=(0,3)
        // CP1 = (3,0) + 2/3*(0,3) = (3,2)
        // CP2 = (0,3) + 2/3*(3,0) = (2,3)
        final TextPathResult result = _makeResult(<PathCommand>[
          MoveTo(0.0, 0.0),
          LineTo(3.0, 0.0),
          QuadTo(3.0, 3.0, 0.0, 3.0),
        ]);
        expect(result.toPdfContentStream(), contains('3 2 2 3 0 3 c'));
      });
    });
  });
}
