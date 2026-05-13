/// Extension that converts a [TextPathResult] to an SVG path data string.
import '../path_commands.dart';
import 'fmt_coord.dart';

/// Exports a [TextPathResult] as an SVG `d` attribute string.
extension SvgExporter on TextPathResult {
  /// Returns the SVG path data string (`d` attribute value) for all commands.
  ///
  /// Returns an empty string if [commands] is empty.
  String toSvgPathData() {
    if (commands.isEmpty) return '';
    return commands.map(_commandToSvg).join(' ');
  }
}

String _commandToSvg(PathCommand cmd) => switch (cmd) {
      MoveTo(:final double x, :final double y) =>
        'M ${fmtCoord(x)} ${fmtCoord(y)}',
      LineTo(:final double x, :final double y) =>
        'L ${fmtCoord(x)} ${fmtCoord(y)}',
      QuadTo(
        :final double controlX,
        :final double controlY,
        :final double x,
        :final double y
      ) =>
        'Q ${fmtCoord(controlX)} ${fmtCoord(controlY)} ${fmtCoord(x)} ${fmtCoord(y)}',
      CubicTo(
        :final double control1X,
        :final double control1Y,
        :final double control2X,
        :final double control2Y,
        :final double x,
        :final double y
      ) =>
        'C ${fmtCoord(control1X)} ${fmtCoord(control1Y)} ${fmtCoord(control2X)} ${fmtCoord(control2Y)} ${fmtCoord(x)} ${fmtCoord(y)}',
      ClosePath() => 'Z',
    };
