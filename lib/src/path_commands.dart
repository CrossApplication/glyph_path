/// Core path command types and result structure for text-to-path conversion.

/// Orientation of a closed contour outline.
enum WindingDirection {
  /// Clockwise orientation (positive signed area in screen coordinates, Y-axis down).
  clockwise,

  /// Counter-clockwise orientation (negative signed area in screen coordinates).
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

  final WindingDirection winding =
      sum >= 0 ? WindingDirection.clockwise : WindingDirection.counterClockwise;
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

/// Axis-aligned bounding box of a single glyph in scaled font units.
///
/// All coordinate values are in the same units as [PathCommand] coordinates
/// (i.e., scaled by the `fontSize / unitsPerEm` ratio).
/// Use [GlyphBounds.zero] for glyphs with no outline (e.g., the space character).
class GlyphBounds {
  /// Creates a [GlyphBounds] with explicit extents.
  const GlyphBounds(this.minX, this.minY, this.maxX, this.maxY);

  /// Creates a zero [GlyphBounds] with all fields set to `0.0`.
  const GlyphBounds.zero()
      : minX = 0.0,
        minY = 0.0,
        maxX = 0.0,
        maxY = 0.0;

  /// Minimum x-coordinate across all command points (including control points).
  final double minX;

  /// Minimum y-coordinate across all command points (including control points).
  final double minY;

  /// Maximum x-coordinate across all command points (including control points).
  final double maxX;

  /// Maximum y-coordinate across all command points (including control points).
  final double maxY;
}

/// Path data and metrics for a single rendered glyph.
///
/// Returned as part of a [List] by [FontParser.generateGlyphPaths]. Each entry
/// corresponds to one rendered glyph in visual left-to-right order.
/// For ligature glyphs, [sourceText] contains all source characters (e.g. `"fi"`).
///
/// Coordinates are glyph-local (origin at 0, 0). Use [positionX] to obtain the
/// glyph's absolute offset in the text line.
class GlyphPathResult {
  /// Creates a [GlyphPathResult] from a list of [Contour]s and metrics.
  ///
  /// [commands] is derived from [contours] at construction time.
  GlyphPathResult({
    required this.contours,
    required this.positionX,
    required this.advanceWidth,
    required this.bounds,
    required this.sourceText,
  }) : commands = <PathCommand>[
          for (final Contour c in contours) ...c.commands,
        ];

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
  final List<PathCommand> commands;

  /// Horizontal advance in scaled units, including any kerning applied before this glyph.
  final double advanceWidth;

  /// Tight axis-aligned bounding box of all coordinate and control points in [commands].
  ///
  /// Equals [GlyphBounds.zero] when [commands] is empty (e.g., the space character).
  final GlyphBounds bounds;

  /// Substring of the original input text that maps to this glyph.
  ///
  /// Contains a single character for most glyphs, or multiple characters for ligatures.
  final String sourceText;
}

/// Holds the complete set of path commands for a rendered text string.
class TextPathResult {
  /// Creates a [TextPathResult] with the given path data and font metrics.
  TextPathResult({
    required this.commands,
    required this.unitsPerEm,
    required this.ascender,
    required this.descender,
  });

  /// Ordered list of drawing commands that reproduce the text outline.
  final List<PathCommand> commands;

  /// Design units per em square, used to scale coordinates to pixel sizes.
  final double unitsPerEm;

  /// Typographic ascender height in design units.
  final double ascender;

  /// Typographic descender depth in design units (typically negative).
  final double descender;
}
