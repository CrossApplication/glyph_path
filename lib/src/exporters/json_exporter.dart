/// Extension that converts a [TextPathResult] to a JSON-encodable list of maps.
import '../path_commands.dart';

/// Exports a [TextPathResult] as a JSON-encodable list of path command maps.
extension JsonExporter on TextPathResult {
  /// Returns a [List<Map<String, dynamic>>] representation of all path commands.
  ///
  /// Each map contains a `"type"` discriminator field (the command class name)
  /// and numeric coordinate fields matching the Dart field names. The result
  /// can be passed directly to `dart:convert`'s `jsonEncode`.
  List<Map<String, dynamic>> toJson() {
    return commands.map((PathCommand command) {
      return switch (command) {
        MoveTo(:final double x, :final double y) => <String, Object>{
            'type': 'MoveTo',
            'x': x,
            'y': y,
          },
        LineTo(:final double x, :final double y) => <String, Object>{
            'type': 'LineTo',
            'x': x,
            'y': y,
          },
        QuadTo(
          :final double controlX,
          :final double controlY,
          :final double x,
          :final double y
        ) =>
          <String, Object>{
            'type': 'QuadTo',
            'controlX': controlX,
            'controlY': controlY,
            'x': x,
            'y': y,
          },
        CubicTo(
          :final double control1X,
          :final double control1Y,
          :final double control2X,
          :final double control2Y,
          :final double x,
          :final double y
        ) =>
          <String, Object>{
            'type': 'CubicTo',
            'control1X': control1X,
            'control1Y': control1Y,
            'control2X': control2X,
            'control2Y': control2Y,
            'x': x,
            'y': y,
          },
        ClosePath() => <String, String>{'type': 'ClosePath'},
      };
    }).toList();
  }
}
