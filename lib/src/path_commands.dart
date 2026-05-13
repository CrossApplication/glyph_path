/// Core path command types and result structure for text-to-path conversion.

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
