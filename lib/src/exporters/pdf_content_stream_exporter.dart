/// Extension that converts a [TextPathResult] to a PDF content stream path string.
import '../path_commands.dart';
import 'fmt_coord.dart';

/// Exports a [TextPathResult] as a PDF content stream path operator string.
extension PdfContentStreamExporter on TextPathResult {
  /// Returns PDF path construction operators (PDF 1.7 §8.5.2) for all commands.
  ///
  /// [QuadTo] commands are elevated to cubic Bézier (`c` operator) because
  /// PDF does not support quadratic Bézier curves natively.
  ///
  /// Returns an empty string if [commands] is empty.
  String toPdfContentStream() {
    if (commands.isEmpty) return '';

    final StringBuffer buffer = StringBuffer();
    double currentX = 0.0;
    double currentY = 0.0;
    double subpathStartX = 0.0;
    double subpathStartY = 0.0;
    bool first = true;

    for (final PathCommand cmd in commands) {
      if (!first) buffer.write(' ');
      first = false;

      switch (cmd) {
        case MoveTo(:final double x, :final double y):
          buffer.write('${fmtCoord(x)} ${fmtCoord(y)} m');
          currentX = x;
          currentY = y;
          subpathStartX = x;
          subpathStartY = y;
        case LineTo(:final double x, :final double y):
          buffer.write('${fmtCoord(x)} ${fmtCoord(y)} l');
          currentX = x;
          currentY = y;
        case QuadTo(
            :final double controlX,
            :final double controlY,
            :final double x,
            :final double y
          ):
          // Degree elevation: P0=current, P1=control, P2=end
          final double cp1x = currentX + 2 / 3 * (controlX - currentX);
          final double cp1y = currentY + 2 / 3 * (controlY - currentY);
          final double cp2x = x + 2 / 3 * (controlX - x);
          final double cp2y = y + 2 / 3 * (controlY - y);
          buffer.write(
            '${fmtCoord(cp1x)} ${fmtCoord(cp1y)} ${fmtCoord(cp2x)} ${fmtCoord(cp2y)} ${fmtCoord(x)} ${fmtCoord(y)} c',
          );
          currentX = x;
          currentY = y;
        case CubicTo(
            :final double control1X,
            :final double control1Y,
            :final double control2X,
            :final double control2Y,
            :final double x,
            :final double y
          ):
          buffer.write(
            '${fmtCoord(control1X)} ${fmtCoord(control1Y)} ${fmtCoord(control2X)} ${fmtCoord(control2Y)} ${fmtCoord(x)} ${fmtCoord(y)} c',
          );
          currentX = x;
          currentY = y;
        case ClosePath():
          buffer.write('h');
          currentX = subpathStartX;
          currentY = subpathStartY;
      }
    }

    return buffer.toString();
  }
}
