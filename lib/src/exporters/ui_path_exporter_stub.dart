// Stub for non-Flutter (Pure Dart) environments.
// In Flutter environments, the conditional export in glyph_path.dart
// replaces this file with ui_path_exporter.dart.
import '../path_commands.dart';

/// Stub exporter that satisfies the [toUiPath] call site in non-Flutter builds.
extension UiPathExporter on TextPathResult {
  /// Throws [UnsupportedError] — requires dart:ui, available in Flutter only.
  Never toUiPath() => throw UnsupportedError(
    'toUiPath() requires dart:ui and is only supported in Flutter environments.',
  );
}
