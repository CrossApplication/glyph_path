/// Extension that converts a [TextPathResult] to an SVG path data string.
import '../path_commands.dart';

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

String _fmt(double v) {
  if (v == v.truncateToDouble()) return v.toInt().toString();
  return v.toString();
}

String _commandToSvg(PathCommand cmd) => switch (cmd) {
      MoveTo(:final double x, :final double y) => 'M ${_fmt(x)} ${_fmt(y)}',
      LineTo(:final double x, :final double y) => 'L ${_fmt(x)} ${_fmt(y)}',
      QuadTo(:final double controlX, :final double controlY, :final double x, :final double y) =>
        'Q ${_fmt(controlX)} ${_fmt(controlY)} ${_fmt(x)} ${_fmt(y)}',
      CubicTo(
        :final double control1X,
        :final double control1Y,
        :final double control2X,
        :final double control2Y,
        :final double x,
        :final double y
      ) =>
        'C ${_fmt(control1X)} ${_fmt(control1Y)} ${_fmt(control2X)} ${_fmt(control2Y)} ${_fmt(x)} ${_fmt(y)}',
      ClosePath() => 'Z',
    };
