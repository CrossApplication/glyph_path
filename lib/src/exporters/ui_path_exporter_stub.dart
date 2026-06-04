// Stub for non-Flutter (Pure Dart) environments.
// In Flutter environments, the conditional export in glyph_path.dart
// replaces this file with ui_path_exporter.dart.
import '../path_commands.dart';

/// Stub exporter that satisfies the [toUiPath] call site in non-Flutter builds.
///
/// **IDE dead-code warning note:**
/// Dart Analysis Server resolves conditional exports using the standalone Dart
/// SDK (without `dart:ui`), so it always sees this stub instead of the real
/// Flutter implementation. When the return type was `Never`, the IDE flagged
/// any code after a `toUiPath()` call as dead code.
///
/// Returning `dynamic` prevents the Dart flow-analysis engine from treating
/// the call site as unreachable. The return type is intentionally `dynamic`
/// rather than a more specific type because this stub is never executed in a
/// Flutter project — the conditional export replaces it entirely.
extension UiPathExporter on TextPathResult {
  /// Returns `dynamic` to suppress IDE dead-code warnings caused by Dart's
  /// conditional export resolution. Always throws [UnsupportedError] at
  /// runtime — [toUiPath] requires `dart:ui` and is only available in Flutter.
  // ignore: return_of_invalid_type
  dynamic toUiPath() => throw UnsupportedError(
    'toUiPath() requires dart:ui and is only supported in Flutter environments.',
  );
}
