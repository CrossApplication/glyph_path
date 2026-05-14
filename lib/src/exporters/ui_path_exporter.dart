/// Extension that converts a [TextPathResult] to a Flutter `dart:ui` [ui.Path].
// ignore_for_file: avoid_dynamic_calls
// ignore: uri_does_not_exist
import 'dart:ui' as ui;

import '../path_commands.dart';

/// Exports a [TextPathResult] as a Flutter [ui.Path] for direct rendering.
extension UiPathExporter on TextPathResult {
  /// Converts all path commands into a [ui.Path] suitable for use with [Canvas].
  ui.Path toUiPath() {
    final ui.Path path = ui.Path();
    for (final PathCommand cmd in commands) {
      switch (cmd) {
        case MoveTo(:final double x, :final double y):
          path.moveTo(x, y);
        case LineTo(:final double x, :final double y):
          path.lineTo(x, y);
        case QuadTo(
            :final double controlX,
            :final double controlY,
            :final double x,
            :final double y
          ):
          path.quadraticBezierTo(controlX, controlY, x, y);
        case CubicTo(
            :final double control1X,
            :final double control1Y,
            :final double control2X,
            :final double control2Y,
            :final double x,
            :final double y
          ):
          path.cubicTo(control1X, control1Y, control2X, control2Y, x, y);
        case ClosePath():
          path.close();
      }
    }
    return path;
  }
}
