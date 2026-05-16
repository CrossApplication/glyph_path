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
    test('stores commands, winding, and signedArea fields', () {
      final List<PathCommand> commands = <PathCommand>[
        MoveTo(0, 0),
        LineTo(10, 0),
        ClosePath(),
      ];
      final Contour contour = Contour(
        commands: commands,
        winding: WindingDirection.clockwise,
        signedArea: 0.0,
      );
      expect(contour.commands, equals(commands));
      expect(contour.winding, equals(WindingDirection.clockwise));
      expect(contour.signedArea, equals(0.0));
    });

    test('commands can start with MoveTo and end with ClosePath', () {
      final List<PathCommand> commands = <PathCommand>[
        MoveTo(0, 0),
        LineTo(10, 0),
        LineTo(10, 10),
        ClosePath(),
      ];
      final Contour contour = Contour(
        commands: commands,
        winding: WindingDirection.clockwise,
        signedArea: 50.0,
      );
      expect(contour.commands.first, isA<MoveTo>());
      expect(contour.commands.last, isA<ClosePath>());
    });
  });

  // -------------------------------------------------------------------------
  // Group 4: signedArea field (Task 1.4)
  // -------------------------------------------------------------------------
  group('signedArea', () {
    test('clockwise triangle has positive signedArea', () {
      // (0,0) → (10,0) → (0,10) → close: CW triangle
      // Shoelace sum = 100, signedArea = 50.0
      final List<PathCommand> commands = <PathCommand>[
        MoveTo(0, 0),
        LineTo(10, 0),
        LineTo(0, 10),
        ClosePath(),
      ];
      final (:WindingDirection winding, :double signedArea) =
          computeWindingResult(commands);
      expect(winding, equals(WindingDirection.clockwise));
      expect(signedArea, greaterThan(0.0));
      expect(signedArea, closeTo(50.0, 0.001));
    });

    test('counter-clockwise triangle has negative signedArea', () {
      // (0,0) → (0,10) → (10,0) → close: CCW triangle
      // Shoelace sum = -100, signedArea = -50.0
      final List<PathCommand> commands = <PathCommand>[
        MoveTo(0, 0),
        LineTo(0, 10),
        LineTo(10, 0),
        ClosePath(),
      ];
      final (:WindingDirection winding, :double signedArea) =
          computeWindingResult(commands);
      expect(winding, equals(WindingDirection.counterClockwise));
      expect(signedArea, lessThan(0.0));
      expect(signedArea, closeTo(-50.0, 0.001));
    });

    test('signedArea sign is consistent with WindingDirection.clockwise', () {
      final List<PathCommand> cwCommands = <PathCommand>[
        MoveTo(0, 0),
        LineTo(10, 0),
        LineTo(0, 10),
        ClosePath(),
      ];
      final (:WindingDirection winding, :double signedArea) =
          computeWindingResult(cwCommands);
      expect(winding, equals(WindingDirection.clockwise));
      expect(signedArea, greaterThanOrEqualTo(0.0));
    });

    test(
      'signedArea sign is consistent with WindingDirection.counterClockwise',
      () {
        final List<PathCommand> ccwCommands = <PathCommand>[
          MoveTo(0, 0),
          LineTo(0, 10),
          LineTo(10, 0),
          ClosePath(),
        ];
        final (:WindingDirection winding, :double signedArea) =
            computeWindingResult(ccwCommands);
        expect(winding, equals(WindingDirection.counterClockwise));
        expect(signedArea, lessThan(0.0));
      },
    );

    test('outer contour has larger absolute signedArea than inner counter', () {
      // Outer: large clockwise square 100×100 → area = 10000.0
      final List<PathCommand> outer = <PathCommand>[
        MoveTo(0, 0),
        LineTo(100, 0),
        LineTo(100, 100),
        LineTo(0, 100),
        ClosePath(),
      ];
      // Inner: small counter-clockwise square 10×10 → area = -50.0
      final List<PathCommand> inner = <PathCommand>[
        MoveTo(10, 10),
        LineTo(10, 20),
        LineTo(20, 20),
        LineTo(20, 10),
        ClosePath(),
      ];
      final double outerArea = computeWindingResult(outer).signedArea;
      final double innerArea = computeWindingResult(inner).signedArea;
      expect(outerArea.abs(), greaterThan(innerArea.abs()));
    });
  });

  // -------------------------------------------------------------------------
  // Group 5: splitIntoContours
  // -------------------------------------------------------------------------
  group('splitIntoContours', () {
    test('empty input returns empty list', () {
      expect(splitIntoContours(<PathCommand>[]), isEmpty);
    });

    test('ClosePath with no preceding MoveTo returns empty list', () {
      expect(splitIntoContours(<PathCommand>[ClosePath()]), isEmpty);
    });

    test('single closed sub-path produces one Contour', () {
      final List<Contour> result = splitIntoContours(<PathCommand>[
        MoveTo(0, 0),
        LineTo(10, 0),
        LineTo(0, 10),
        ClosePath(),
      ]);
      expect(result, hasLength(1));
    });

    test('closed Contour ends with ClosePath', () {
      final List<Contour> result = splitIntoContours(<PathCommand>[
        MoveTo(0, 0),
        LineTo(10, 0),
        ClosePath(),
      ]);
      expect(result.first.commands.last, isA<ClosePath>());
    });

    test('multiple closed sub-paths produce multiple Contours', () {
      final List<Contour> result = splitIntoContours(<PathCommand>[
        MoveTo(0, 0),
        LineTo(5, 0),
        ClosePath(),
        MoveTo(10, 0),
        LineTo(15, 0),
        ClosePath(),
      ]);
      expect(result, hasLength(2));
    });

    test('open sub-path at end of list is extracted', () {
      final List<Contour> result = splitIntoContours(<PathCommand>[
        MoveTo(0, 0),
        LineTo(10, 0),
        LineTo(10, 10),
      ]);
      expect(result, hasLength(1));
      expect(result.first.commands, hasLength(3));
    });

    test('open Contour does not end with ClosePath', () {
      final List<Contour> result = splitIntoContours(<PathCommand>[
        MoveTo(0, 0),
        LineTo(10, 0),
      ]);
      expect(result.first.commands.last, isNot(isA<ClosePath>()));
    });

    test('open sub-path flushed when next MoveTo encountered', () {
      final List<Contour> result = splitIntoContours(<PathCommand>[
        MoveTo(0, 0),
        LineTo(5, 0),
        MoveTo(10, 0),
        LineTo(15, 0),
        ClosePath(),
      ]);
      expect(result, hasLength(2));
      expect(result[0].commands.last, isNot(isA<ClosePath>()));
      expect(result[1].commands.last, isA<ClosePath>());
    });

    test('first contour commands start at the first MoveTo', () {
      final List<Contour> result = splitIntoContours(<PathCommand>[
        MoveTo(1, 2),
        LineTo(5, 0),
        ClosePath(),
      ]);
      expect(result.first.commands.first, isA<MoveTo>());
      expect((result.first.commands.first as MoveTo).x, equals(1.0));
    });

    test('winding and signedArea are computed for open contours', () {
      // Triangle (0,0)→(10,0)→(0,10) without ClosePath
      final List<Contour> result = splitIntoContours(<PathCommand>[
        MoveTo(0, 0),
        LineTo(10, 0),
        LineTo(0, 10),
      ]);
      expect(result.first.winding, equals(WindingDirection.clockwise));
      expect(result.first.signedArea.abs(), greaterThan(0.0));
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
