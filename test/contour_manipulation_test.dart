import 'package:test/test.dart';
import 'package:glyph_path/src/path_commands.dart';

// Triangle helper: CW = (0,0)→(10,0)→(0,10)→close
Contour _cwTriangle() {
  final List<PathCommand> cmds = <PathCommand>[
    MoveTo(0.0, 0.0),
    LineTo(10.0, 0.0),
    LineTo(0.0, 10.0),
    ClosePath(),
  ];
  final ({double signedArea, WindingDirection winding}) result =
      computeWindingResult(cmds);
  return Contour(
    commands: List<PathCommand>.unmodifiable(cmds),
    winding: result.winding,
    signedArea: result.signedArea,
  );
}

// CCW triangle: (0,0)→(0,10)→(10,0)→close
Contour _ccwTriangle() {
  final List<PathCommand> cmds = <PathCommand>[
    MoveTo(0.0, 0.0),
    LineTo(0.0, 10.0),
    LineTo(10.0, 0.0),
    ClosePath(),
  ];
  final ({double signedArea, WindingDirection winding}) result =
      computeWindingResult(cmds);
  return Contour(
    commands: List<PathCommand>.unmodifiable(cmds),
    winding: result.winding,
    signedArea: result.signedArea,
  );
}

// Square: (0,0)→(10,0)→(10,10)→(0,10)→close (CW in screen coords)
Contour _cwSquare() {
  final List<PathCommand> cmds = <PathCommand>[
    MoveTo(0.0, 0.0),
    LineTo(10.0, 0.0),
    LineTo(10.0, 10.0),
    LineTo(0.0, 10.0),
    ClosePath(),
  ];
  final ({double signedArea, WindingDirection winding}) result =
      computeWindingResult(cmds);
  return Contour(
    commands: List<PathCommand>.unmodifiable(cmds),
    winding: result.winding,
    signedArea: result.signedArea,
  );
}

void main() {
  // -------------------------------------------------------------------------
  // reversed()
  // -------------------------------------------------------------------------
  group('Contour.reversed()', () {
    test('produces opposite winding for CW contour', () {
      final Contour c = _cwTriangle();
      expect(c.winding, WindingDirection.clockwise);
      expect(c.reversed().winding, WindingDirection.counterClockwise);
    });

    test('produces opposite winding for CCW contour', () {
      final Contour c = _ccwTriangle();
      expect(c.winding, WindingDirection.counterClockwise);
      expect(c.reversed().winding, WindingDirection.clockwise);
    });

    test('signedArea is the negation of the original', () {
      final Contour c = _cwTriangle();
      expect(c.reversed().signedArea, closeTo(-c.signedArea, 1e-9));
    });

    test('command count is preserved', () {
      final Contour c = _cwSquare();
      expect(c.reversed().commands.length, equals(c.commands.length));
    });

    test('starts with MoveTo and ends with ClosePath', () {
      final Contour r = _cwTriangle().reversed();
      expect(r.commands.first, isA<MoveTo>());
      expect(r.commands.last, isA<ClosePath>());
    });

    test('involution: reversed().reversed() reproduces original path', () {
      final Contour c = _cwSquare();
      final Contour rr = c.reversed().reversed();
      // Same number of commands
      expect(rr.commands.length, equals(c.commands.length));
      // Same on-curve endpoints in same order
      for (int i = 0; i < c.commands.length; i++) {
        final PathCommand orig = c.commands[i];
        final PathCommand inv = rr.commands[i];
        if (orig is MoveTo) {
          expect((inv as MoveTo).x, closeTo(orig.x, 1e-9));
          expect(inv.y, closeTo(orig.y, 1e-9));
        } else if (orig is LineTo) {
          expect((inv as LineTo).x, closeTo(orig.x, 1e-9));
          expect(inv.y, closeTo(orig.y, 1e-9));
        } else if (orig is CubicTo) {
          expect((inv as CubicTo).x, closeTo(orig.x, 1e-9));
          expect(inv.y, closeTo(orig.y, 1e-9));
          expect(inv.control1X, closeTo(orig.control1X, 1e-9));
          expect(inv.control2X, closeTo(orig.control2X, 1e-9));
        }
      }
    });

    test('reversed() does not mutate original', () {
      final Contour c = _cwTriangle();
      final WindingDirection origWinding = c.winding;
      c.reversed();
      expect(c.winding, equals(origWinding));
    });

    test('reverses QuadTo-ending contour: new MoveTo at QuadTo endpoint', () {
      final List<PathCommand> cmds = <PathCommand>[
        MoveTo(0.0, 0.0),
        QuadTo(25.0, 50.0, 50.0, 0.0),
        ClosePath(),
      ];
      final ({double signedArea, WindingDirection winding}) result =
          computeWindingResult(cmds);
      final Contour c = Contour(
        commands: List<PathCommand>.unmodifiable(cmds),
        winding: result.winding,
        signedArea: result.signedArea,
      );
      final Contour r = c.reversed();
      final MoveTo rMoveTo = r.commands.first as MoveTo;
      expect(rMoveTo.x, closeTo(50.0, 1e-9));
      expect(rMoveTo.y, closeTo(0.0, 1e-9));
      final QuadTo rQuad = r.commands[1] as QuadTo;
      expect(rQuad.controlX, closeTo(25.0, 1e-9));
      expect(rQuad.controlY, closeTo(50.0, 1e-9));
      expect(rQuad.x, closeTo(0.0, 1e-9));
      expect(rQuad.y, closeTo(0.0, 1e-9));
    });

    test('reverses CubicTo-ending contour with swapped control points', () {
      final List<PathCommand> cmds = <PathCommand>[
        MoveTo(0.0, 0.0),
        CubicTo(10.0, 30.0, 40.0, 30.0, 50.0, 0.0),
        ClosePath(),
      ];
      final ({double signedArea, WindingDirection winding}) result =
          computeWindingResult(cmds);
      final Contour c = Contour(
        commands: List<PathCommand>.unmodifiable(cmds),
        winding: result.winding,
        signedArea: result.signedArea,
      );
      final Contour r = c.reversed();
      final MoveTo rMoveTo = r.commands.first as MoveTo;
      expect(rMoveTo.x, closeTo(50.0, 1e-9));
      expect(rMoveTo.y, closeTo(0.0, 1e-9));
      final CubicTo rCubic = r.commands[1] as CubicTo;
      // c1 and c2 are swapped: original c2 (40,30) → new c1
      expect(rCubic.control1X, closeTo(40.0, 1e-9));
      expect(rCubic.control1Y, closeTo(30.0, 1e-9));
      // original c1 (10,30) → new c2
      expect(rCubic.control2X, closeTo(10.0, 1e-9));
      expect(rCubic.control2Y, closeTo(30.0, 1e-9));
      expect(rCubic.x, closeTo(0.0, 1e-9));
      expect(rCubic.y, closeTo(0.0, 1e-9));
    });

    test(
      'reversed() falls back to original MoveTo when last interior segment is not a curve',
      () {
        // A contour with a MoveTo in the interior triggers the else branch.
        // interior.last is MoveTo (not LineTo/QuadTo/CubicTo) → newStart = originalMoveTo.
        final List<PathCommand> cmds = <PathCommand>[
          MoveTo(0.0, 0.0),
          MoveTo(5.0, 5.0),
          ClosePath(),
        ];
        final ({double signedArea, WindingDirection winding}) result =
            computeWindingResult(cmds);
        final Contour c = Contour(
          commands: List<PathCommand>.unmodifiable(cmds),
          winding: result.winding,
          signedArea: result.signedArea,
        );
        final Contour r = c.reversed();
        final MoveTo rMoveTo = r.commands.first as MoveTo;
        expect(rMoveTo.x, closeTo(0.0, 1e-9));
        expect(rMoveTo.y, closeTo(0.0, 1e-9));
      },
    );

    test('CubicTo control points are swapped on reverse', () {
      // A contour with a CubicTo: MoveTo(0,0) CubicTo(c1x,c1y,c2x,c2y,ex,ey) ClosePath
      const double c1x = 1.0,
          c1y = 2.0,
          c2x = 3.0,
          c2y = 4.0,
          ex = 5.0,
          ey = 6.0;
      final List<PathCommand> cmds = <PathCommand>[
        MoveTo(0.0, 0.0),
        CubicTo(c1x, c1y, c2x, c2y, ex, ey),
        ClosePath(),
      ];
      final ({double signedArea, WindingDirection winding}) result =
          computeWindingResult(cmds);
      final Contour c = Contour(
        commands: List<PathCommand>.unmodifiable(cmds),
        winding: result.winding,
        signedArea: result.signedArea,
      );
      final Contour r = c.reversed();
      // After reversing: MoveTo(ex,ey) CubicTo(c2,c1, 0,0) ClosePath
      // The only non-MoveTo, non-ClosePath command should be a CubicTo with swapped controls
      final List<PathCommand> rCmds = r.commands;
      final MoveTo rMoveTo = rCmds.first as MoveTo;
      expect(rMoveTo.x, closeTo(ex, 1e-9));
      expect(rMoveTo.y, closeTo(ey, 1e-9));

      final CubicTo rCubic = rCmds[1] as CubicTo;
      // In reversed order, old c2 becomes new c1, old c1 becomes new c2
      expect(rCubic.control1X, closeTo(c2x, 1e-9));
      expect(rCubic.control1Y, closeTo(c2y, 1e-9));
      expect(rCubic.control2X, closeTo(c1x, 1e-9));
      expect(rCubic.control2Y, closeTo(c1y, 1e-9));
      // endpoint of reversed CubicTo is the MoveTo of the original
      expect(rCubic.x, closeTo(0.0, 1e-9));
      expect(rCubic.y, closeTo(0.0, 1e-9));
    });
  });

  // -------------------------------------------------------------------------
  // rotated(0)
  // -------------------------------------------------------------------------
  group('Contour.rotated(0)', () {
    test('returns commands equal to original', () {
      final Contour c = _cwSquare();
      final Contour r = c.rotated(0);
      expect(r.commands.length, equals(c.commands.length));
      for (int i = 0; i < c.commands.length; i++) {
        final PathCommand orig = c.commands[i];
        final PathCommand rot = r.commands[i];
        if (orig is MoveTo) {
          expect((rot as MoveTo).x, closeTo(orig.x, 1e-9));
          expect(rot.y, closeTo(orig.y, 1e-9));
        } else if (orig is LineTo) {
          expect((rot as LineTo).x, closeTo(orig.x, 1e-9));
          expect(rot.y, closeTo(orig.y, 1e-9));
        }
      }
    });

    test('rotated(0) starts with MoveTo and ends with ClosePath', () {
      final Contour r = _cwSquare().rotated(0);
      expect(r.commands.first, isA<MoveTo>());
      expect(r.commands.last, isA<ClosePath>());
    });
  });

  // -------------------------------------------------------------------------
  // rotated(n)
  // -------------------------------------------------------------------------
  group('Contour.rotated(n)', () {
    test('rotated(1) places second on-curve vertex at start', () {
      // Square: vertices p0=(0,0), p1=(10,0), p2=(10,10), p3=(0,10)
      final Contour c = _cwSquare();
      final Contour r = c.rotated(1);
      final MoveTo m = r.commands.first as MoveTo;
      expect(m.x, closeTo(10.0, 1e-9));
      expect(m.y, closeTo(0.0, 1e-9));
    });

    test('rotated(2) places third on-curve vertex at start', () {
      final Contour c = _cwSquare();
      final Contour r = c.rotated(2);
      final MoveTo m = r.commands.first as MoveTo;
      expect(m.x, closeTo(10.0, 1e-9));
      expect(m.y, closeTo(10.0, 1e-9));
    });

    test('winding direction is preserved', () {
      final Contour c = _cwSquare();
      expect(c.rotated(1).winding, equals(c.winding));
      expect(c.rotated(2).winding, equals(c.winding));
      expect(c.rotated(3).winding, equals(c.winding));
    });

    test('signedArea is approximately preserved', () {
      final Contour c = _cwSquare();
      for (int i = 1; i <= 3; i++) {
        expect(
          c.rotated(i).signedArea.abs(),
          closeTo(c.signedArea.abs(), 1e-6),
        );
      }
    });

    test(
      'command count increases by 1 for non-zero shift (explicit wrap segment)',
      () {
        // The rotated interior keeps the pivot as its last element, and adds an
        // explicit LineTo(p0) as the wrap segment that was previously implicit
        // in ClosePath. This increases the count by 1 for any non-zero shift.
        final Contour c = _cwSquare();
        expect(c.rotated(1).commands.length, equals(c.commands.length + 1));
      },
    );

    test('starts with MoveTo and ends with ClosePath', () {
      final Contour r = _cwSquare().rotated(2);
      expect(r.commands.first, isA<MoveTo>());
      expect(r.commands.last, isA<ClosePath>());
    });

    test('full cycle (4 rotations on square) returns to original', () {
      final Contour c = _cwSquare();
      // Square has 4 on-curve vertices (p0..p3), so rotating 4 times = identity
      Contour rotated = c;
      for (int i = 0; i < 4; i++) {
        rotated = rotated.rotated(1);
      }
      final MoveTo origMove = c.commands.first as MoveTo;
      final MoveTo rotMove = rotated.commands.first as MoveTo;
      expect(rotMove.x, closeTo(origMove.x, 1e-9));
      expect(rotMove.y, closeTo(origMove.y, 1e-9));
    });

    test(
      'shift modulo vertexCount: rotated(4) equals rotated(0) on square',
      () {
        final Contour c = _cwSquare();
        final Contour r4 = c.rotated(4);
        final Contour r0 = c.rotated(0);
        final MoveTo m4 = r4.commands.first as MoveTo;
        final MoveTo m0 = r0.commands.first as MoveTo;
        expect(m4.x, closeTo(m0.x, 1e-9));
        expect(m4.y, closeTo(m0.y, 1e-9));
      },
    );

    test('rotated() preserves CubicTo when pivot is a CubicTo', () {
      // Contour: MoveTo(0,0) CubicTo(c1,c2,p1) ClosePath
      // vertexCount=2; rotated(1) pivots on the CubicTo endpoint.
      final List<PathCommand> cmds = <PathCommand>[
        MoveTo(0.0, 0.0),
        CubicTo(10.0, 20.0, 30.0, 40.0, 50.0, 0.0),
        ClosePath(),
      ];
      final ({double signedArea, WindingDirection winding}) r =
          computeWindingResult(cmds);
      final Contour c = Contour(
        commands: List<PathCommand>.unmodifiable(cmds),
        winding: r.winding,
        signedArea: r.signedArea,
      );
      final Contour rotated = c.rotated(1);
      expect(
        rotated.commands.whereType<CubicTo>(),
        isNotEmpty,
        reason: 'CubicTo at the pivot must be retained in the rotated contour',
      );
    });

    test('rotated() preserves QuadTo when pivot is a QuadTo', () {
      // Contour: MoveTo(0,0) QuadTo(ctrl,p1) ClosePath
      // vertexCount=2; rotated(1) pivots on the QuadTo endpoint.
      final List<PathCommand> cmds = <PathCommand>[
        MoveTo(0.0, 0.0),
        QuadTo(25.0, 50.0, 50.0, 0.0),
        ClosePath(),
      ];
      final ({double signedArea, WindingDirection winding}) r =
          computeWindingResult(cmds);
      final Contour c = Contour(
        commands: List<PathCommand>.unmodifiable(cmds),
        winding: r.winding,
        signedArea: r.signedArea,
      );
      final Contour rotated = c.rotated(1);
      expect(
        rotated.commands.whereType<QuadTo>(),
        isNotEmpty,
        reason: 'QuadTo at the pivot must be retained in the rotated contour',
      );
    });
  });

  // -------------------------------------------------------------------------
  // flipY()
  // -------------------------------------------------------------------------
  group('Contour.flipY()', () {
    test('CW contour becomes CCW', () {
      final Contour c = _cwTriangle();
      expect(c.winding, WindingDirection.clockwise);
      expect(c.flipY().winding, WindingDirection.counterClockwise);
    });

    test('CCW contour becomes CW', () {
      final Contour c = _ccwTriangle();
      expect(c.winding, WindingDirection.counterClockwise);
      expect(c.flipY().winding, WindingDirection.clockwise);
    });

    test('signedArea is negated', () {
      final Contour c = _cwTriangle();
      expect(c.flipY().signedArea, closeTo(-c.signedArea, 1e-9));
    });

    test('Y coordinates are negated', () {
      final Contour c = _cwTriangle();
      final Contour f = c.flipY();
      // MoveTo(0,0) → (0, 0); LineTo(10,0) → (10, 0); LineTo(0,10) → (0, -10)
      expect((f.commands[0] as MoveTo).y, closeTo(0.0, 1e-9));
      expect((f.commands[1] as LineTo).y, closeTo(0.0, 1e-9));
      expect((f.commands[2] as LineTo).y, closeTo(-10.0, 1e-9));
    });

    test('X coordinates are unchanged', () {
      final Contour c = _cwTriangle();
      final Contour f = c.flipY();
      expect((f.commands[0] as MoveTo).x, closeTo(0.0, 1e-9));
      expect((f.commands[1] as LineTo).x, closeTo(10.0, 1e-9));
      expect((f.commands[2] as LineTo).x, closeTo(0.0, 1e-9));
    });

    test('command count is unchanged', () {
      final Contour c = _cwSquare();
      expect(c.flipY().commands.length, equals(c.commands.length));
    });

    test('commands list is unmodifiable', () {
      final List<PathCommand> cmds = _cwTriangle().flipY().commands;
      expect(() => cmds.add(ClosePath()), throwsUnsupportedError);
    });

    test('double flipY restores original winding', () {
      final Contour c = _cwTriangle();
      expect(c.flipY().flipY().winding, equals(c.winding));
    });

    test('double flipY restores original Y coordinates', () {
      final Contour c = _cwTriangle();
      final Contour restored = c.flipY().flipY();
      expect((restored.commands[2] as LineTo).y, closeTo(10.0, 1e-9));
    });
  });
}
