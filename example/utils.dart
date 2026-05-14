import 'dart:io';
import 'package:glyph_path/glyph_path.dart';

const double _margin = 16.0;

/// Writes [result] as an SVG file to [outputPath].
///
/// Dimensions are derived from the path bounding box.
/// Applies `translate(margin, baseline) scale(1, -1)` to map TrueType
/// coordinates (y=0 at baseline, y increases upward) to SVG space.
void writeSvg(String outputPath, TextPathResult result) {
  File(outputPath).writeAsStringSync(_buildSvg(result));
}

String _buildSvg(TextPathResult result) {
  if (result.commands.isEmpty) {
    return '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100"/>';
  }

  double minX = double.infinity;
  double maxX = double.negativeInfinity;
  double minY = double.infinity;
  double maxY = double.negativeInfinity;

  void track(double x, double y) {
    if (x < minX) minX = x;
    if (x > maxX) maxX = x;
    if (y < minY) minY = y;
    if (y > maxY) maxY = y;
  }

  for (final PathCommand cmd in result.commands) {
    switch (cmd) {
      case MoveTo(:final double x, :final double y):
        track(x, y);
      case LineTo(:final double x, :final double y):
        track(x, y);
      case QuadTo(
          :final double controlX,
          :final double controlY,
          :final double x,
          :final double y
        ):
        track(controlX, controlY);
        track(x, y);
      case CubicTo(
          :final double control1X,
          :final double control1Y,
          :final double control2X,
          :final double control2Y,
          :final double x,
          :final double y
        ):
        track(control1X, control1Y);
        track(control2X, control2Y);
        track(x, y);
      case ClosePath():
        break;
    }
  }

  final String w = _fmtNum(maxX - minX + _margin * 2);
  final String h = _fmtNum(maxY - minY + _margin * 2);
  final String tx = _fmtNum(_margin - minX);
  final String ty = _fmtNum(maxY + _margin);
  final String pathData = result.toSvgPathData();

  return '<?xml version="1.0" encoding="UTF-8"?>\n'
      '<svg xmlns="http://www.w3.org/2000/svg"'
      ' width="$w" height="$h" viewBox="0 0 $w $h"'
      ' fill="none" stroke="black" stroke-width="1">\n'
      '  <g transform="translate($tx, $ty) scale(1, -1)">\n'
      '    <path d="$pathData"/>\n'
      '  </g>\n'
      '</svg>';
}

String _fmtNum(double v) =>
    v == v.truncateToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

String _fmtCoord(double v) {
  String s = v.toStringAsFixed(4);
  if (s.contains('.')) {
    s = s.replaceAll(RegExp(r'0+$'), '');
    s = s.replaceAll(RegExp(r'\.$'), '');
  }
  return s;
}

String _commandsToSvgPathData(List<PathCommand> commands) {
  if (commands.isEmpty) return '';
  return commands
      .map(
        (PathCommand cmd) => switch (cmd) {
          MoveTo(:final double x, :final double y) =>
            'M ${_fmtCoord(x)} ${_fmtCoord(y)}',
          LineTo(:final double x, :final double y) =>
            'L ${_fmtCoord(x)} ${_fmtCoord(y)}',
          QuadTo(
            :final double controlX,
            :final double controlY,
            :final double x,
            :final double y
          ) =>
            'Q ${_fmtCoord(controlX)} ${_fmtCoord(controlY)} ${_fmtCoord(x)} ${_fmtCoord(y)}',
          CubicTo(
            :final double control1X,
            :final double control1Y,
            :final double control2X,
            :final double control2Y,
            :final double x,
            :final double y
          ) =>
            'C ${_fmtCoord(control1X)} ${_fmtCoord(control1Y)} ${_fmtCoord(control2X)} ${_fmtCoord(control2Y)} ${_fmtCoord(x)} ${_fmtCoord(y)}',
          ClosePath() => 'Z',
        },
      )
      .join(' ');
}

/// Writes [result] as an SVG file to [outputPath].
///
/// Each non-empty line produces a `<path>` element. A light gray guide line
/// is drawn at every line baseline. Applies
/// `translate(tx, baselineY) scale(1, -1)` per line to map TrueType
/// coordinates (y=0 at baseline, y increases upward) to SVG space.
void writeSvgFromLayout(String outputPath, TextLayoutResult result) {
  File(outputPath).writeAsStringSync(_buildSvgFromLayout(result));
}

String _buildSvgFromLayout(TextLayoutResult result) {
  if (!result.lines.any((TextLineResult l) => l.commands.isNotEmpty)) {
    return '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100"/>';
  }

  double minX = double.infinity;
  double maxX = double.negativeInfinity;
  double minSvgY = double.infinity;
  double maxSvgY = double.negativeInfinity;

  void track(double x, double svgY) {
    if (x < minX) minX = x;
    if (x > maxX) maxX = x;
    if (svgY < minSvgY) minSvgY = svgY;
    if (svgY > maxSvgY) maxSvgY = svgY;
  }

  for (final TextLineResult line in result.lines) {
    if (line.commands.isEmpty) continue;
    final double b = line.baselineY;
    for (final PathCommand cmd in line.commands) {
      switch (cmd) {
        case MoveTo(:final double x, :final double y):
          track(x, b - y);
        case LineTo(:final double x, :final double y):
          track(x, b - y);
        case QuadTo(
            :final double controlX,
            :final double controlY,
            :final double x,
            :final double y
          ):
          track(controlX, b - controlY);
          track(x, b - y);
        case CubicTo(
            :final double control1X,
            :final double control1Y,
            :final double control2X,
            :final double control2Y,
            :final double x,
            :final double y,
          ):
          track(control1X, b - control1Y);
          track(control2X, b - control2Y);
          track(x, b - y);
        case ClosePath():
          break;
      }
    }
  }

  final String w = _fmtNum(maxX - minX + _margin * 2);
  final String h = _fmtNum(maxSvgY - minSvgY + _margin * 2);
  final String tx = _fmtNum(_margin - minX);

  final StringBuffer buf = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..write('<svg xmlns="http://www.w3.org/2000/svg"'
        ' width="$w" height="$h" viewBox="0 0 $w $h"'
        ' fill="none" stroke="black" stroke-width="1">\n');

  for (final TextLineResult line in result.lines) {
    if (line.commands.isEmpty) continue;
    final String baselineSvgY = _fmtNum(line.baselineY - minSvgY + _margin);
    final String pathData = _commandsToSvgPathData(line.commands);
    buf.writeln('  <g transform="translate($tx, $baselineSvgY) scale(1, -1)">');
    buf.writeln('    <path d="$pathData"/>');
    buf.writeln('  </g>');
  }

  buf.write('</svg>');
  return buf.toString();
}
