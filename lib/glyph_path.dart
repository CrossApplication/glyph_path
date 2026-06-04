/// Pure Dart package for parsing TrueType/OpenType fonts and generating text path commands.
///
/// The main entry point is [Font.parse], which accepts raw font bytes and returns
/// a [Font] that can generate [TextPathResult] values via [Font.generateGlyphPaths].
library glyph_path;

export 'src/path_commands.dart';
export 'src/font_parser.dart';
export 'src/resource_limits.dart';
export 'src/text_layout.dart';
export 'src/exporters/pdf_content_stream_exporter.dart';
export 'src/exporters/json_exporter.dart';
export 'src/exporters/svg_exporter.dart';
export 'src/exporters/ui_path_exporter_stub.dart'
    if (dart.library.ui) 'src/exporters/ui_path_exporter.dart';
