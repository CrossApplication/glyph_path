// Tests run via `dart test` (no Flutter), which verifies Pure Dart compliance.
import 'package:test/test.dart';
import 'package:glyph_path/src/path_commands.dart';
import 'package:glyph_path/src/exporters/json_exporter.dart';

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
  group('toJson', () {
    test('MoveTo is converted to correct map', () {
      final TextPathResult result = _makeResult(<PathCommand>[
        MoveTo(10.0, 20.0),
      ]);
      expect(
        result.toJson(),
        equals(<Map<String, Object>>[
          <String, Object>{'type': 'MoveTo', 'x': 10.0, 'y': 20.0},
        ]),
      );
    });

    test('LineTo is converted to correct map', () {
      final TextPathResult result = _makeResult(<PathCommand>[
        LineTo(30.0, 40.0),
      ]);
      expect(
        result.toJson(),
        equals(<Map<String, Object>>[
          <String, Object>{'type': 'LineTo', 'x': 30.0, 'y': 40.0},
        ]),
      );
    });

    test('QuadTo is converted to correct map', () {
      final TextPathResult result = _makeResult(<PathCommand>[
        QuadTo(5.0, 10.0, 20.0, 30.0),
      ]);
      expect(
        result.toJson(),
        equals(<Map<String, Object>>[
          <String, Object>{
            'type': 'QuadTo',
            'controlX': 5.0,
            'controlY': 10.0,
            'x': 20.0,
            'y': 30.0,
          },
        ]),
      );
    });

    test('CubicTo is converted to correct map', () {
      final TextPathResult result = _makeResult(<PathCommand>[
        CubicTo(1.0, 2.0, 3.0, 4.0, 5.0, 6.0),
      ]);
      expect(
        result.toJson(),
        equals(<Map<String, Object>>[
          <String, Object>{
            'type': 'CubicTo',
            'control1X': 1.0,
            'control1Y': 2.0,
            'control2X': 3.0,
            'control2Y': 4.0,
            'x': 5.0,
            'y': 6.0,
          },
        ]),
      );
    });

    test('ClosePath is converted to correct map', () {
      final TextPathResult result = _makeResult(<PathCommand>[ClosePath()]);
      expect(
        result.toJson(),
        equals(<Map<String, String>>[
          <String, String>{'type': 'ClosePath'},
        ]),
      );
    });

    test('empty commands returns empty list', () {
      final TextPathResult result = _makeResult(<PathCommand>[]);
      expect(result.toJson(), isEmpty);
    });

    test('order is preserved', () {
      final TextPathResult result = _makeResult(<PathCommand>[
        MoveTo(0.0, 0.0),
        LineTo(10.0, 0.0),
        ClosePath(),
      ]);
      final List<Map<String, dynamic>> json = result.toJson();
      expect(json[0]['type'], equals('MoveTo'));
      expect(json[1]['type'], equals('LineTo'));
      expect(json[2]['type'], equals('ClosePath'));
    });
  });
}
