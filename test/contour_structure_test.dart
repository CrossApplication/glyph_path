import 'package:test/test.dart';
import 'package:glyph_path/src/path_commands.dart';

void main() {
  // -------------------------------------------------------------------------
  // Group 1: WindingDirection enum (Task 1.1)
  // -------------------------------------------------------------------------
  group('WindingDirection', () {
    test('has clockwise value', () {
      expect(WindingDirection.clockwise, isNotNull);
    });

    test('has counterClockwise value', () {
      expect(WindingDirection.counterClockwise, isNotNull);
    });
  });

  // -------------------------------------------------------------------------
  // Group 2: Contour class (Task 1.1)
  // -------------------------------------------------------------------------
  group('Contour', () {
    test('stores commands and winding fields', () {
      final List<PathCommand> commands = <PathCommand>[
        MoveTo(0, 0),
        LineTo(10, 0),
        ClosePath(),
      ];
      final Contour contour =
          Contour(commands: commands, winding: WindingDirection.clockwise);
      expect(contour.commands, equals(commands));
      expect(contour.winding, equals(WindingDirection.clockwise));
    });

    test('commands can start with MoveTo and end with ClosePath', () {
      final List<PathCommand> commands = <PathCommand>[
        MoveTo(0, 0),
        LineTo(10, 0),
        LineTo(10, 10),
        ClosePath(),
      ];
      final Contour contour =
          Contour(commands: commands, winding: WindingDirection.clockwise);
      expect(contour.commands.first, isA<MoveTo>());
      expect(contour.commands.last, isA<ClosePath>());
    });
  });

  // -------------------------------------------------------------------------
  // Group 3: computeWindingDirection (Tasks 5.1–5.2)
  // -------------------------------------------------------------------------
  group('computeWindingDirection', () {
    test('clockwise triangle detected as clockwise', () {
      // (0,0) → (10,0) → (0,10) → close: CW in screen coords (Y increases down)
      // Shoelace sum = (0*0-10*0) + (10*10-0*0) + (0*0-0*10) = 0+100+0 = 100 > 0
      final List<PathCommand> commands = <PathCommand>[
        MoveTo(0, 0),
        LineTo(10, 0),
        LineTo(0, 10),
        ClosePath(),
      ];
      expect(
        computeWindingDirection(commands),
        equals(WindingDirection.clockwise),
      );
    });

    test('counter-clockwise triangle detected as counterClockwise', () {
      // (0,0) → (0,10) → (10,0) → close: CCW in screen coords
      // Shoelace sum = (0*10-0*0) + (0*0-10*10) + (10*0-0*0) = 0-100+0 = -100 < 0
      final List<PathCommand> commands = <PathCommand>[
        MoveTo(0, 0),
        LineTo(0, 10),
        LineTo(10, 0),
        ClosePath(),
      ];
      expect(
        computeWindingDirection(commands),
        equals(WindingDirection.counterClockwise),
      );
    });

    test('degenerate contour (zero area) defaults to clockwise', () {
      final List<PathCommand> commands = <PathCommand>[
        MoveTo(0, 0),
        LineTo(5, 0),
        LineTo(10, 0),
        ClosePath(),
      ];
      expect(
        computeWindingDirection(commands),
        equals(WindingDirection.clockwise),
      );
    });

    test('control points of QuadTo are excluded from shoelace computation', () {
      // The endpoint is (100,0), control point is (50,1000).
      // Curve endpoint-only sum should not be affected by the large control Y.
      // Points: (0,0), endpoint (100,0) — a flat line, area ~0 → clockwise.
      final List<PathCommand> commands = <PathCommand>[
        MoveTo(0, 0),
        QuadTo(50, 1000, 100, 0),
        ClosePath(),
      ];
      expect(
        computeWindingDirection(commands),
        equals(WindingDirection.clockwise),
      );
    });

    test('clockwise square detected as clockwise', () {
      // (0,0) → (10,0) → (10,10) → (0,10) → close: CW in screen coords
      final List<PathCommand> commands = <PathCommand>[
        MoveTo(0, 0),
        LineTo(10, 0),
        LineTo(10, 10),
        LineTo(0, 10),
        ClosePath(),
      ];
      expect(
        computeWindingDirection(commands),
        equals(WindingDirection.clockwise),
      );
    });
  });
}
