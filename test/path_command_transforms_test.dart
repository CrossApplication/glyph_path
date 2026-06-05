import 'package:test/test.dart';
import 'package:glyph_path/src/path_commands.dart';

void main() {
  // -------------------------------------------------------------------------
  // translate
  // -------------------------------------------------------------------------
  group('PathCommandListTransform.translate', () {
    test('shifts MoveTo coordinates', () {
      final List<PathCommand> result = <MoveTo>[
        MoveTo(1.0, 2.0),
      ].translate(10.0, 5.0);
      expect(result, hasLength(1));
      final MoveTo m = result.first as MoveTo;
      expect(m.x, closeTo(11.0, 1e-9));
      expect(m.y, closeTo(7.0, 1e-9));
    });

    test('shifts LineTo coordinates', () {
      final List<PathCommand> result = <PathCommand>[
        MoveTo(0.0, 0.0),
        LineTo(3.0, 4.0),
      ].translate(1.0, 2.0);
      final MoveTo m = result[0] as MoveTo;
      final LineTo l = result[1] as LineTo;
      expect(m.x, closeTo(1.0, 1e-9));
      expect(m.y, closeTo(2.0, 1e-9));
      expect(l.x, closeTo(4.0, 1e-9));
      expect(l.y, closeTo(6.0, 1e-9));
    });

    test('shifts QuadTo endpoint and control point', () {
      final List<PathCommand> result = <QuadTo>[
        QuadTo(1.0, 2.0, 3.0, 4.0),
      ].translate(10.0, 5.0);
      final QuadTo q = result.first as QuadTo;
      expect(q.controlX, closeTo(11.0, 1e-9));
      expect(q.controlY, closeTo(7.0, 1e-9));
      expect(q.x, closeTo(13.0, 1e-9));
      expect(q.y, closeTo(9.0, 1e-9));
    });

    test('shifts all CubicTo coordinates including control points', () {
      final List<PathCommand> result = <CubicTo>[
        CubicTo(1.0, 2.0, 3.0, 4.0, 5.0, 6.0),
      ].translate(10.0, 0.0);
      final CubicTo c = result.first as CubicTo;
      expect(c.control1X, closeTo(11.0, 1e-9));
      expect(c.control1Y, closeTo(2.0, 1e-9));
      expect(c.control2X, closeTo(13.0, 1e-9));
      expect(c.control2Y, closeTo(4.0, 1e-9));
      expect(c.x, closeTo(15.0, 1e-9));
      expect(c.y, closeTo(6.0, 1e-9));
    });

    test('translate with single argument shifts X only', () {
      final List<PathCommand> result = <MoveTo>[
        MoveTo(1.0, 2.0),
      ].translate(5.0);
      final MoveTo m = result.first as MoveTo;
      expect(m.x, closeTo(6.0, 1e-9));
      expect(m.y, closeTo(2.0, 1e-9));
    });

    test('ClosePath is passed through unchanged', () {
      final List<PathCommand> result = <ClosePath>[
        ClosePath(),
      ].translate(10.0, 5.0);
      expect(result.first, isA<ClosePath>());
    });

    test('original list is not mutated', () {
      final List<PathCommand> original = <PathCommand>[
        MoveTo(1.0, 2.0),
        LineTo(3.0, 4.0),
      ];
      original.translate(10.0, 5.0);
      expect((original[0] as MoveTo).x, closeTo(1.0, 1e-9));
      expect((original[1] as LineTo).x, closeTo(3.0, 1e-9));
    });
  });

  // -------------------------------------------------------------------------
  // flipY
  // -------------------------------------------------------------------------
  group('PathCommandListTransform.flipY', () {
    test('negates MoveTo Y coordinate', () {
      final List<PathCommand> result = <MoveTo>[MoveTo(3.0, 4.0)].flipY();
      final MoveTo m = result.first as MoveTo;
      expect(m.x, closeTo(3.0, 1e-9));
      expect(m.y, closeTo(-4.0, 1e-9));
    });

    test('negates LineTo Y coordinate', () {
      final List<PathCommand> result = <LineTo>[LineTo(1.0, 5.0)].flipY();
      final LineTo l = result.first as LineTo;
      expect(l.x, closeTo(1.0, 1e-9));
      expect(l.y, closeTo(-5.0, 1e-9));
    });

    test('negates QuadTo control and endpoint Y', () {
      final List<PathCommand> result = <QuadTo>[
        QuadTo(1.0, 2.0, 3.0, 4.0),
      ].flipY();
      final QuadTo q = result.first as QuadTo;
      expect(q.controlX, closeTo(1.0, 1e-9));
      expect(q.controlY, closeTo(-2.0, 1e-9));
      expect(q.x, closeTo(3.0, 1e-9));
      expect(q.y, closeTo(-4.0, 1e-9));
    });

    test('negates all Y values in CubicTo', () {
      final List<PathCommand> result = <CubicTo>[
        CubicTo(1.0, 2.0, 3.0, 4.0, 5.0, 6.0),
      ].flipY();
      final CubicTo c = result.first as CubicTo;
      expect(c.control1X, closeTo(1.0, 1e-9));
      expect(c.control1Y, closeTo(-2.0, 1e-9));
      expect(c.control2X, closeTo(3.0, 1e-9));
      expect(c.control2Y, closeTo(-4.0, 1e-9));
      expect(c.x, closeTo(5.0, 1e-9));
      expect(c.y, closeTo(-6.0, 1e-9));
    });

    test('ClosePath is passed through unchanged', () {
      final List<PathCommand> result = <ClosePath>[ClosePath()].flipY();
      expect(result.first, isA<ClosePath>());
    });

    test('flipY applied twice returns coordinates equal to the original', () {
      final List<PathCommand> original = <PathCommand>[
        MoveTo(1.0, 2.0),
        LineTo(3.0, -4.0),
        QuadTo(5.0, 6.0, 7.0, 8.0),
        CubicTo(1.0, 2.0, 3.0, 4.0, 5.0, 6.0),
        ClosePath(),
      ];
      final List<PathCommand> roundTripped = original.flipY().flipY();
      expect(roundTripped, hasLength(original.length));
      final MoveTo m0 = roundTripped[0] as MoveTo;
      expect(m0.x, closeTo(1.0, 1e-9));
      expect(m0.y, closeTo(2.0, 1e-9));
      final LineTo l1 = roundTripped[1] as LineTo;
      expect(l1.y, closeTo(-4.0, 1e-9));
    });

    test('original list is not mutated', () {
      final List<PathCommand> original = <PathCommand>[MoveTo(1.0, 2.0)];
      original.flipY();
      expect((original[0] as MoveTo).y, closeTo(2.0, 1e-9));
    });
  });

  // -------------------------------------------------------------------------
  // scale
  // -------------------------------------------------------------------------
  group('PathCommandListTransform.scale', () {
    test('scale multiplies MoveTo coordinates', () {
      final List<PathCommand> result = <MoveTo>[MoveTo(2.0, 3.0)].scale(4.0);
      final MoveTo m = result.first as MoveTo;
      expect(m.x, closeTo(8.0, 1e-9));
      expect(m.y, closeTo(12.0, 1e-9));
    });

    test('scale multiplies LineTo coordinates', () {
      final List<PathCommand> result = <LineTo>[LineTo(5.0, 6.0)].scale(3.0);
      final LineTo l = result.first as LineTo;
      expect(l.x, closeTo(15.0, 1e-9));
      expect(l.y, closeTo(18.0, 1e-9));
    });

    test('scale multiplies CubicTo coordinates and control points', () {
      final List<PathCommand> result = <CubicTo>[
        CubicTo(1.0, 2.0, 3.0, 4.0, 5.0, 6.0),
      ].scale(2.0);
      final CubicTo c = result.first as CubicTo;
      expect(c.control1X, closeTo(2.0, 1e-9));
      expect(c.control1Y, closeTo(4.0, 1e-9));
      expect(c.control2X, closeTo(6.0, 1e-9));
      expect(c.control2Y, closeTo(8.0, 1e-9));
      expect(c.x, closeTo(10.0, 1e-9));
      expect(c.y, closeTo(12.0, 1e-9));
    });

    test('scale multiplies QuadTo coordinates and control point', () {
      final List<PathCommand> result = <QuadTo>[
        QuadTo(1.0, 2.0, 3.0, 4.0),
      ].scale(3.0);
      final QuadTo q = result.first as QuadTo;
      expect(q.controlX, closeTo(3.0, 1e-9));
      expect(q.controlY, closeTo(6.0, 1e-9));
      expect(q.x, closeTo(9.0, 1e-9));
      expect(q.y, closeTo(12.0, 1e-9));
    });

    test('ClosePath is passed through unchanged by scale', () {
      final List<PathCommand> result = <ClosePath>[ClosePath()].scale(5.0);
      expect(result.first, isA<ClosePath>());
    });

    test('original list is not mutated by scale', () {
      final List<PathCommand> original = <PathCommand>[MoveTo(1.0, 2.0)];
      original.scale(10.0);
      expect((original[0] as MoveTo).x, closeTo(1.0, 1e-9));
    });

    test(
      'scale applied to contour commands has signedArea equal to original × factor²',
      () {
        final List<PathCommand> cmds = <PathCommand>[
          MoveTo(0.0, 0.0),
          LineTo(10.0, 0.0),
          LineTo(10.0, 10.0),
          LineTo(0.0, 10.0),
          ClosePath(),
        ];
        final ({double signedArea, WindingDirection winding}) res =
            computeWindingResult(cmds);
        final Contour contour = Contour(
          commands: List<PathCommand>.unmodifiable(cmds),
          winding: res.winding,
          signedArea: res.signedArea,
        );
        const double factor = 3.0;
        final List<PathCommand> scaledCmds = contour.commands.scale(factor);
        final double declaredScaledArea = contour.signedArea * factor * factor;
        final ({double signedArea, WindingDirection winding}) scaledRes =
            computeWindingResult(scaledCmds);
        expect(
          declaredScaledArea.abs(),
          closeTo(scaledRes.signedArea.abs(), 1e-9),
          reason:
              'signedArea × factor² must match the shoelace result on scaled commands',
        );
      },
    );
  });
}
