/// Core path command types and result structure for text-to-path conversion.
library;

/// Orientation of a closed contour outline, computed in font coordinate space (Y-axis up).
///
/// Font coordinates use Y-up, so a contour that appears clockwise in a screen
/// rendering (Y-axis down) has a **negative** shoelace sum in font space and is
/// therefore classified as [counterClockwise] here.
///
/// If you flip coordinates for screen rendering (e.g. via
/// [PathCommandListTransform.flipY]), use [Contour.flipY] instead of applying
/// flipY to the raw command list so that [Contour.winding] is updated to
/// reflect the new orientation.
enum WindingDirection {
  /// Clockwise orientation in font coordinate space (positive shoelace sum, Y-axis up).
  ///
  /// In a typical Y-down screen rendering these contours appear counter-clockwise.
  /// Use [Contour.flipY] to obtain a contour with correctly updated [Contour.winding].
  clockwise,

  /// Counter-clockwise orientation in font coordinate space (negative shoelace sum, Y-axis up).
  ///
  /// In a typical Y-down screen rendering these contours appear clockwise.
  /// Use [Contour.flipY] to obtain a contour with correctly updated [Contour.winding].
  counterClockwise,
}

/// A closed sub-path of a glyph outline with its computed winding direction and area.
///
/// [commands] begins with exactly one [MoveTo] and ends with exactly one [ClosePath].
/// [winding] and [signedArea] are pre-computed at construction time using the shoelace formula.
class Contour {
  /// Creates a [Contour] with the given drawing commands, winding direction, and signed area.
  const Contour({
    required this.commands,
    required this.winding,
    required this.signedArea,
  });

  /// Ordered drawing commands for this sub-path in glyph-local coordinates.
  final List<PathCommand> commands;

  /// Orientation of the closed outline, computed from on-curve endpoints.
  final WindingDirection winding;

  /// Signed area of the contour computed via the shoelace formula, divided by 2.0.
  ///
  /// A positive value indicates clockwise orientation; a negative value indicates
  /// counter-clockwise orientation. The absolute value represents the geometric area
  /// of the contour in the coordinate units of [commands].
  ///
  /// Use `signedArea.abs()` to compare contour sizes: outer outlines have a larger
  /// absolute area than inner counters (holes). This is useful for morphing workflows
  /// that need to match corresponding contours across glyphs.
  final double signedArea;

  /// Returns a new [Contour] with all Y coordinates negated and [winding] flipped.
  ///
  /// Use this instead of [PathCommandListTransform.flipY] when working with
  /// [Contour] objects so that [winding] and [signedArea] remain consistent
  /// with the transformed coordinates. [signedArea] is negated because Y-flip
  /// reverses orientation.
  Contour flipY() {
    return Contour(
      commands: List<PathCommand>.unmodifiable(commands.flipY()),
      winding: winding == WindingDirection.clockwise
          ? WindingDirection.counterClockwise
          : WindingDirection.clockwise,
      signedArea: -signedArea,
    );
  }

  /// Returns a new [Contour] that traces the same closed outline in the opposite
  /// direction.
  ///
  /// The algorithm:
  /// 1. Strip the leading [MoveTo] and trailing [ClosePath].
  /// 2. Reverse the remaining segment list.
  /// 3. For each [CubicTo], swap control points (c1↔c2).
  /// 4. Prepend a [MoveTo] at the former last on-curve endpoint.
  /// 5. Append a [ClosePath].
  ///
  /// [winding] is flipped and [signedArea] is negated.
  Contour reversed() {
    // Collect interior segments (strip MoveTo at front and ClosePath at back).
    final List<PathCommand> interior = commands
        .skip(1)
        .where((PathCommand cmd) => cmd is! ClosePath)
        .toList();

    // The new starting point is the endpoint of the last interior segment
    // (or the original MoveTo point if there are no interior segments).
    final MoveTo originalMoveTo = commands.first as MoveTo;
    final double newStartX;
    final double newStartY;
    if (interior.isEmpty) {
      newStartX = originalMoveTo.x;
      newStartY = originalMoveTo.y;
    } else {
      final PathCommand last = interior.last;
      if (last is LineTo) {
        newStartX = last.x;
        newStartY = last.y;
      } else if (last is QuadTo) {
        newStartX = last.x;
        newStartY = last.y;
      } else if (last is CubicTo) {
        newStartX = last.x;
        newStartY = last.y;
      } else {
        newStartX = originalMoveTo.x;
        newStartY = originalMoveTo.y;
      }
    }

    // Build reversed segment list.
    // Each segment travels from the endpoint of the previous segment (or the new
    // MoveTo) back to the start of the original segment.
    // Endpoints in order (original): p0=MoveTo, p1, p2, ... pN (last interior end)
    // Reversed order: pN→p(N-1)→...→p0
    final List<PathCommand> reversed = <PathCommand>[];
    // Walk interior backwards; the "previous endpoint" in reversed order is the
    // endpoint of the command that precedes the current command in the original list.
    final List<({double x, double y})> endpoints = <({double x, double y})>[
      (x: originalMoveTo.x, y: originalMoveTo.y),
    ];
    for (final PathCommand cmd in interior) {
      if (cmd is LineTo) {
        endpoints.add((x: cmd.x, y: cmd.y));
      } else if (cmd is QuadTo) {
        endpoints.add((x: cmd.x, y: cmd.y));
      } else if (cmd is CubicTo) {
        endpoints.add((x: cmd.x, y: cmd.y));
      }
    }
    // endpoints[0] = p0 (original MoveTo), endpoints[i] = endpoint of interior[i-1]
    // Reversed: for i from interior.length-1 down to 0:
    //   new segment endpoint = endpoints[i]   (original start of this segment)
    for (int i = interior.length - 1; i >= 0; i--) {
      final PathCommand cmd = interior[i];
      final double toX = endpoints[i].x;
      final double toY = endpoints[i].y;
      if (cmd is LineTo) {
        reversed.add(LineTo(toX, toY));
      } else if (cmd is QuadTo) {
        reversed.add(QuadTo(cmd.controlX, cmd.controlY, toX, toY));
      } else if (cmd is CubicTo) {
        // Swap c1 and c2 to preserve tangent directions.
        reversed.add(
          CubicTo(
            cmd.control2X,
            cmd.control2Y,
            cmd.control1X,
            cmd.control1Y,
            toX,
            toY,
          ),
        );
      }
    }

    final List<PathCommand> newCommands = <PathCommand>[
      MoveTo(newStartX, newStartY),
      ...reversed,
      ClosePath(),
    ];

    final WindingDirection newWinding = winding == WindingDirection.clockwise
        ? WindingDirection.counterClockwise
        : WindingDirection.clockwise;

    return Contour(
      commands: List<PathCommand>.unmodifiable(newCommands),
      winding: newWinding,
      signedArea: -signedArea,
    );
  }

  /// Returns a new [Contour] whose starting on-curve vertex is shifted by
  /// [shift] positions (cyclic, modulo the number of on-curve vertices).
  ///
  /// On-curve vertices are the [MoveTo] origin (index 0) plus the endpoint of
  /// each [LineTo], [QuadTo], and [CubicTo] in order. Control points are not
  /// counted. [shift] is taken modulo the vertex count.
  ///
  /// [winding] and [signedArea] are preserved unchanged.
  Contour rotated(int shift) {
    // Collect interior segments (strip MoveTo and ClosePath).
    final List<PathCommand> interior = commands
        .skip(1)
        .where((PathCommand cmd) => cmd is! ClosePath)
        .toList();

    if (interior.isEmpty) return this;

    // Collect on-curve vertex indices within the interior list, plus the
    // implicit index -1 for the MoveTo itself.
    final List<int> vertexIndices = <int>[];
    for (int i = 0; i < interior.length; i++) {
      final PathCommand cmd = interior[i];
      if (cmd is LineTo || cmd is QuadTo || cmd is CubicTo) {
        vertexIndices.add(i);
      }
    }

    final int vertexCount = 1 + vertexIndices.length; // +1 for MoveTo vertex
    final int effectiveShift = shift % vertexCount;

    if (effectiveShift == 0) return this;

    // The new MoveTo is the on-curve endpoint of:
    //   - effectiveShift == 0: MoveTo (handled above)
    //   - effectiveShift >= 1: interior[vertexIndices[effectiveShift - 1]]
    final int pivotInteriorIndex = vertexIndices[effectiveShift - 1];
    final PathCommand pivotCmd = interior[pivotInteriorIndex];
    final double newStartX;
    final double newStartY;
    if (pivotCmd is LineTo) {
      newStartX = pivotCmd.x;
      newStartY = pivotCmd.y;
    } else if (pivotCmd is QuadTo) {
      newStartX = pivotCmd.x;
      newStartY = pivotCmd.y;
    } else if (pivotCmd is CubicTo) {
      newStartX = pivotCmd.x;
      newStartY = pivotCmd.y;
    } else {
      return this;
    }

    // Rotate the segment list: segments after the pivot come first (wrapped),
    // then the segments up to and including the pivot.
    // The original MoveTo vertex also becomes the endpoint of a new segment
    // that leads back to it.
    //
    // Original: [MoveTo(p0), s0, s1, ..., s(pivot), s(pivot+1), ..., sN, Close]
    // Rotated:  [MoveTo(p_pivot),
    //            s(pivot+1), ..., sN,
    //            <new segment to p0 from sN>,   ← actually sN endpoint == last orig
    //            s0, ..., s(pivot),
    //            ClosePath]
    //
    // The wrap segment connects the end of `sN` to `p0` (original MoveTo).
    // Since `sN` is the last interior segment, the wrap segment type mirrors
    // the original closing: we simply insert the MoveTo as a LineTo and attach
    // any remaining segments.
    //
    // Simpler: expand ClosePath to explicit LineTo(p0), then rotate the
    // expanded interior ring, then re-wrap.

    final MoveTo originalMoveTo = commands.first as MoveTo;

    // Expanded interior: interior segments + explicit LineTo back to p0.
    final List<PathCommand> expanded = <PathCommand>[
      ...interior,
      LineTo(originalMoveTo.x, originalMoveTo.y),
    ];

    // effectiveShift segments come from the start of the expanded list to the
    // new starting point. The pivot is at vertexIndices[effectiveShift - 1],
    // which is index pivotInteriorIndex in `interior`.
    // In `expanded`, that same index applies.
    final int splitAt = pivotInteriorIndex + 1; // rotate after this index
    final List<PathCommand> rotatedInterior = <PathCommand>[
      ...expanded.sublist(splitAt),
      ...expanded.sublist(0, splitAt),
    ];

    // The pivot segment is the last element of rotatedInterior and must be
    // retained so that curve topology (QuadTo, CubicTo) is preserved.
    // ClosePath then closes from the new start back to itself — a degenerate
    // no-op that is safe for SVG, Flutter Canvas, and Skia.
    final List<PathCommand> newInterior = rotatedInterior;

    final List<PathCommand> newCommands = <PathCommand>[
      MoveTo(newStartX, newStartY),
      ...newInterior,
      ClosePath(),
    ];

    return Contour(
      commands: List<PathCommand>.unmodifiable(newCommands),
      winding: winding,
      signedArea: signedArea,
    );
  }
}

/// Computes winding direction and signed area in a single shoelace pass.
///
/// Only on-curve endpoints are used (MoveTo, and the endpoint of LineTo /
/// QuadTo / CubicTo); Bézier control points are excluded. The implicit closing
/// segment (last point → MoveTo point) is included.
({WindingDirection winding, double signedArea}) _computeWindingResult(
  List<PathCommand> commands,
) {
  double sum = 0.0;
  double? firstX, firstY;
  double? prevX, prevY;

  for (final PathCommand cmd in commands) {
    double? x, y;
    if (cmd is MoveTo) {
      firstX = cmd.x;
      firstY = cmd.y;
      prevX = cmd.x;
      prevY = cmd.y;
      continue;
    } else if (cmd is LineTo) {
      x = cmd.x;
      y = cmd.y;
    } else if (cmd is QuadTo) {
      x = cmd.x;
      y = cmd.y;
    } else if (cmd is CubicTo) {
      x = cmd.x;
      y = cmd.y;
    } else if (cmd is ClosePath) {
      if (prevX != null && firstX != null && prevY != null && firstY != null) {
        sum += prevX * firstY - firstX * prevY;
      }
      firstX = null;
      firstY = null;
      prevX = null;
      prevY = null;
      continue;
    }

    if (x != null && prevX != null && y != null && prevY != null) {
      sum += prevX * y - x * prevY;
    }
    prevX = x;
    prevY = y;
  }

  // Include implicit close if the list ends without a ClosePath.
  if (prevX != null && firstX != null && prevY != null && firstY != null) {
    sum += prevX * firstY - firstX * prevY;
  }

  final WindingDirection winding = sum >= 0
      ? WindingDirection.clockwise
      : WindingDirection.counterClockwise;
  return (winding: winding, signedArea: sum / 2.0);
}

/// Splits a flat [List<PathCommand>] into sub-paths ([Contour] instances).
///
/// A sub-path ending with [ClosePath] is extracted as a closed [Contour].
/// A sub-path terminated by the next [MoveTo] or by the end of the list is
/// extracted as an open [Contour]. For open contours, [Contour.winding] and
/// [Contour.signedArea] are computed via the shoelace formula with an implicit
/// closing segment assumed (last point → [MoveTo] point); morphing consumers
/// are responsible for interpreting these values correctly since no actual
/// closing segment exists in the path data.
///
/// A [ClosePath] with no preceding [MoveTo] is ignored. An empty list returns
/// an empty result.
List<Contour> splitIntoContours(List<PathCommand> commands) {
  final List<Contour> contours = <Contour>[];
  final List<PathCommand> current = <PathCommand>[];

  void flush() {
    if (current.isEmpty || current.first is! MoveTo) {
      current.clear();
      return;
    }
    final ({WindingDirection winding, double signedArea}) result =
        computeWindingResult(current);
    contours.add(
      Contour(
        commands: List<PathCommand>.unmodifiable(current),
        winding: result.winding,
        signedArea: result.signedArea,
      ),
    );
    current.clear();
  }

  for (final PathCommand cmd in commands) {
    if (cmd is MoveTo && current.isNotEmpty) {
      flush();
    }
    current.add(cmd);
    if (cmd is ClosePath) {
      flush();
    }
  }

  flush();

  return contours;
}

/// Computes the winding direction of a closed contour using the signed-area
/// (shoelace) formula.
///
/// Only on-curve endpoints are used (MoveTo, and the endpoint of LineTo /
/// QuadTo / CubicTo); Bézier control points are excluded. The implicit closing
/// segment (last point → MoveTo point) is included. A positive signed area
/// yields [WindingDirection.clockwise]; zero area is treated as clockwise.
WindingDirection computeWindingDirection(List<PathCommand> commands) {
  return _computeWindingResult(commands).winding;
}

/// Computes both the winding direction and signed area of a closed contour.
///
/// Uses the same single-pass shoelace traversal as [computeWindingDirection].
/// The [signedArea] field equals the shoelace sum divided by 2.0: positive for
/// clockwise contours, negative for counter-clockwise contours.
({WindingDirection winding, double signedArea}) computeWindingResult(
  List<PathCommand> commands,
) {
  return _computeWindingResult(commands);
}

/// Base class for all vector path drawing commands.
sealed class PathCommand {}

/// Moves the drawing cursor to ([x], [y]) without drawing.
class MoveTo extends PathCommand {
  /// Creates a move-to command for the given [x] and [y] position.
  MoveTo(this.x, this.y);

  /// Horizontal target coordinate in scaled font units.
  final double x;

  /// Vertical target coordinate in scaled font units.
  final double y;
}

/// Draws a straight line from the current cursor position to ([x], [y]).
class LineTo extends PathCommand {
  /// Creates a line-to command targeting ([x], [y]).
  LineTo(this.x, this.y);

  /// Horizontal endpoint coordinate in scaled font units.
  final double x;

  /// Vertical endpoint coordinate in scaled font units.
  final double y;
}

/// Draws a quadratic Bézier curve to ([x], [y]) using one control point.
class QuadTo extends PathCommand {
  /// Creates a quadratic curve command with the given control point and endpoint.
  QuadTo(this.controlX, this.controlY, this.x, this.y);

  /// Horizontal coordinate of the Bézier control point.
  final double controlX;

  /// Vertical coordinate of the Bézier control point.
  final double controlY;

  /// Horizontal endpoint coordinate.
  final double x;

  /// Vertical endpoint coordinate.
  final double y;
}

/// Draws a cubic Bézier curve to ([x], [y]) using two control points.
class CubicTo extends PathCommand {
  /// Creates a cubic curve command with two control points and an endpoint.
  CubicTo(
    this.control1X,
    this.control1Y,
    this.control2X,
    this.control2Y,
    this.x,
    this.y,
  );

  /// Horizontal coordinate of the first control point.
  final double control1X;

  /// Vertical coordinate of the first control point.
  final double control1Y;

  /// Horizontal coordinate of the second control point.
  final double control2X;

  /// Vertical coordinate of the second control point.
  final double control2Y;

  /// Horizontal endpoint coordinate.
  final double x;

  /// Vertical endpoint coordinate.
  final double y;
}

/// Closes the current sub-path by drawing a line back to the most recent [MoveTo].
class ClosePath extends PathCommand {}

/// Geometric transform operations on a list of path commands.
///
/// Implemented via exhaustive `switch` on the sealed [PathCommand] hierarchy so
/// the compiler enforces coverage when new subtypes are added. The original list
/// is never mutated; each method returns a new list.
extension PathCommandListTransform on List<PathCommand> {
  /// Returns a new list with every coordinate shifted by ([dx], [dy]).
  ///
  /// [ClosePath] commands are returned unchanged. When [dy] is omitted it
  /// defaults to `0.0`, so only the X axis is shifted.
  List<PathCommand> translate(double dx, [double dy = 0.0]) {
    return map(
      (PathCommand cmd) => switch (cmd) {
        MoveTo(:final double x, :final double y) => MoveTo(x + dx, y + dy),
        LineTo(:final double x, :final double y) => LineTo(x + dx, y + dy),
        QuadTo(
          :final double controlX,
          :final double controlY,
          :final double x,
          :final double y,
        ) =>
          QuadTo(controlX + dx, controlY + dy, x + dx, y + dy),
        CubicTo(
          :final double control1X,
          :final double control1Y,
          :final double control2X,
          :final double control2Y,
          :final double x,
          :final double y,
        ) =>
          CubicTo(
            control1X + dx,
            control1Y + dy,
            control2X + dx,
            control2Y + dy,
            x + dx,
            y + dy,
          ),
        ClosePath() => ClosePath(),
      },
    ).toList();
  }

  /// Returns a new list with all coordinates multiplied by [factor].
  ///
  /// [ClosePath] commands are returned unchanged. The original list is not
  /// mutated; each method returns a new list.
  List<PathCommand> scale(double factor) {
    return map(
      (PathCommand cmd) => switch (cmd) {
        MoveTo(:final double x, :final double y) => MoveTo(
          x * factor,
          y * factor,
        ),
        LineTo(:final double x, :final double y) => LineTo(
          x * factor,
          y * factor,
        ),
        QuadTo(
          :final double controlX,
          :final double controlY,
          :final double x,
          :final double y,
        ) =>
          QuadTo(controlX * factor, controlY * factor, x * factor, y * factor),
        CubicTo(
          :final double control1X,
          :final double control1Y,
          :final double control2X,
          :final double control2Y,
          :final double x,
          :final double y,
        ) =>
          CubicTo(
            control1X * factor,
            control1Y * factor,
            control2X * factor,
            control2Y * factor,
            x * factor,
            y * factor,
          ),
        ClosePath() => ClosePath(),
      },
    ).toList();
  }

  /// Returns a new list with all Y coordinates negated (X unchanged).
  ///
  /// Useful for converting from font Y-up coordinates to screen Y-down
  /// coordinates. [ClosePath] commands are returned unchanged.
  List<PathCommand> flipY() {
    return map(
      (PathCommand cmd) => switch (cmd) {
        MoveTo(:final double x, :final double y) => MoveTo(x, -y),
        LineTo(:final double x, :final double y) => LineTo(x, -y),
        QuadTo(
          :final double controlX,
          :final double controlY,
          :final double x,
          :final double y,
        ) =>
          QuadTo(controlX, -controlY, x, -y),
        CubicTo(
          :final double control1X,
          :final double control1Y,
          :final double control2X,
          :final double control2Y,
          :final double x,
          :final double y,
        ) =>
          CubicTo(control1X, -control1Y, control2X, -control2Y, x, -y),
        ClosePath() => ClosePath(),
      },
    ).toList();
  }
}

/// Axis-aligned bounding box of a single glyph in scaled font units.
///
/// All coordinate values are in the same units as [PathCommand] coordinates
/// (i.e., scaled by the `fontSize / unitsPerEm` ratio).
/// Use [GlyphBounds.zero] for glyphs with no outline (e.g., the space character).
class GlyphBounds {
  /// Creates a [GlyphBounds] with explicit extents.
  const GlyphBounds(this.minX, this.minY, this.maxX, this.maxY);

  /// Creates a zero [GlyphBounds] with all fields set to `0.0`.
  const GlyphBounds.zero() : minX = 0.0, minY = 0.0, maxX = 0.0, maxY = 0.0;

  /// Minimum x-coordinate of the geometrically tight Bézier extrema (always
  /// contained within or equal to the control-point envelope).
  final double minX;

  /// Minimum y-coordinate of the geometrically tight Bézier extrema (always
  /// contained within or equal to the control-point envelope).
  final double minY;

  /// Maximum x-coordinate of the geometrically tight Bézier extrema (always
  /// contained within or equal to the control-point envelope).
  final double maxX;

  /// Maximum y-coordinate of the geometrically tight Bézier extrema (always
  /// contained within or equal to the control-point envelope).
  final double maxY;

  /// Returns a new [GlyphBounds] with each field multiplied by [factor].
  GlyphBounds scale(double factor) =>
      GlyphBounds(minX * factor, minY * factor, maxX * factor, maxY * factor);
}

/// Path data and metrics for a single rendered glyph.
///
/// Returned as part of a [List] by [Font.generateGlyphPaths]. Each entry
/// corresponds to one rendered glyph in visual left-to-right order.
/// For ligature glyphs, [sourceText] contains all source characters (e.g. `"fi"`).
///
/// Coordinates are glyph-local (origin at 0, 0). Use [positionX] to obtain the
/// glyph's absolute offset in the text line.
class GlyphPathResult {
  /// Creates a [GlyphPathResult] from a list of [Contour]s and metrics.
  ///
  /// [commands] is computed lazily on first access; construction does not
  /// allocate the flat command list.
  GlyphPathResult({
    required List<Contour> contours,
    required this.positionX,
    required this.advanceWidth,
    required this.bounds,
    required this.sourceText,
  }) : contours = List<Contour>.unmodifiable(contours);

  /// Closed sub-paths of this glyph in glyph-local coordinates.
  ///
  /// Empty for glyphs with no outline (e.g., the space character).
  final List<Contour> contours;

  /// Absolute X offset of this glyph's origin in the text line in scaled units.
  ///
  /// The cursor position (including kerning) at the time this glyph was rendered.
  /// Apply this offset to [commands] coordinates to obtain text-line coordinates.
  final double positionX;

  /// Flattened view of all contour commands in glyph-local coordinates.
  ///
  /// Equivalent to concatenating `contours.map((c) => c.commands)` in order.
  /// Computed once on first access and cached; construction does not allocate
  /// this list.
  late final List<PathCommand> commands = _buildCommands();

  List<PathCommand> _buildCommands() {
    if (contours.isEmpty) return const <PathCommand>[];
    return List<PathCommand>.unmodifiable(<PathCommand>[
      for (final Contour c in contours) ...c.commands,
    ]);
  }

  /// Glyph's own horizontal advance in scaled units, excluding kerning.
  /// To obtain the kerning-adjusted cursor position for line-width calculations,
  /// use [positionX] instead.
  final double advanceWidth;

  /// Geometrically tight axis-aligned bounding box computed via Bézier extrema.
  ///
  /// Equals [GlyphBounds.zero] when [commands] is empty (e.g., the space character).
  final GlyphBounds bounds;

  /// Substring of the original input text that maps to this glyph.
  ///
  /// Contains a single character for most glyphs, or multiple characters for ligatures.
  final String sourceText;
}

/// Holds the complete set of path data for a rendered text string.
///
/// Returned by [Font.generateGlyphPaths]. Contains per-glyph data in
/// [glyphs] and font metrics in [unitsPerEm], [ascender], and [descender].
/// The flat [commands] getter translates each glyph's local commands by its
/// [GlyphPathResult.positionX] into a single text-line coordinate space.
class TextPathResult {
  /// Creates a [TextPathResult] with per-glyph data and font metrics.
  ///
  /// [scale] is the ratio `fontSize / unitsPerEm` used when generating path
  /// commands. Pass `1.0` when [Font.generateGlyphPaths] is called with
  /// `fontSize: null` (design-unit mode).
  TextPathResult({
    required this.glyphs,
    required this.unitsPerEm,
    required double ascender,
    required double descender,
    required this.scale,
  }) : ascender = ascender * scale,
       descender = descender * scale;

  /// Per-glyph path data in visual left-to-right order.
  ///
  /// Each entry is in glyph-local coordinates. Use [GlyphPathResult.positionX]
  /// to obtain the glyph's absolute offset in the text line.
  final List<GlyphPathResult> glyphs;

  /// Design units per em square, used to scale coordinates to pixel sizes.
  final double unitsPerEm;

  /// Typographic ascender height in the same pixel coordinate space as path commands.
  ///
  /// Equals `font.ascender * scale`. Use `ascender / scale` to recover the
  /// design-unit value.
  final double ascender;

  /// Typographic descender depth in the same pixel coordinate space as path commands.
  ///
  /// Equals `font.descender * scale`. Typically negative.
  final double descender;

  /// Scale factor applied to path command coordinates: `fontSize / unitsPerEm`.
  final double scale;

  /// All path commands for the full text string in a single coordinate space.
  ///
  /// Equivalent to concatenating each glyph's [GlyphPathResult.commands]
  /// translated by its [GlyphPathResult.positionX]. Computed once on first
  /// access and cached; subsequent calls return the same list instance.
  late final List<PathCommand> commands = _buildCommands();

  List<PathCommand> _buildCommands() {
    if (glyphs.isEmpty) return const <PathCommand>[];
    final List<PathCommand> result = <PathCommand>[];
    for (final GlyphPathResult g in glyphs) {
      result.addAll(g.commands.translate(g.positionX));
    }
    return List<PathCommand>.unmodifiable(result);
  }
}
