// Tests run via `dart test` (no Flutter), which verifies Pure Dart compliance.
import 'package:test/test.dart';
import 'package:glyph_path/src/path_commands.dart';
import 'package:glyph_path/src/exporters/json_exporter.dart';

TextPathResult _result(List<PathCommand> commands) => TextPathResult(
  commands: commands,
  unitsPerEm: 1000,
  ascender: 800,
  descender: -200,
);

void main() {
  group('toJson', () {
    test('MoveTo is converted to correct map', () {
      final TextPathResult result = _result(<PathCommand>[MoveTo(10.0, 20.0)]);
      expect(
        result.toJson(),
        equals(<Map<String, Object>>[
          <String, Object>{'type': 'MoveTo', 'x': 10.0, 'y': 20.0},
        ]),
      );
    });

    test('LineTo is converted to correct map', () {
      final TextPathResult result = _result(<PathCommand>[LineTo(30.0, 40.0)]);
      expect(
        result.toJson(),
        equals(<Map<String, Object>>[
          <String, Object>{'type': 'LineTo', 'x': 30.0, 'y': 40.0},
        ]),
      );
    });

    test('QuadTo is converted to correct map', () {
      final TextPathResult result = _result(<PathCommand>[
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
      final TextPathResult result = _result(<PathCommand>[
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
      final TextPathResult result = _result(<PathCommand>[ClosePath()]);
      expect(
        result.toJson(),
        equals(<Map<String, String>>[
          <String, String>{'type': 'ClosePath'},
        ]),
      );
    });

    test('empty commands returns empty list', () {
      final TextPathResult result = _result(<PathCommand>[]);
      expect(result.toJson(), isEmpty);
    });

    test('order is preserved', () {
      final TextPathResult result = _result(<PathCommand>[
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
