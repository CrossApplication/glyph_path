import 'dart:convert';
import 'dart:io';
import 'package:glyph_path/glyph_path.dart';

const String _fontPath = 'example/fonts/NotoSans-Regular.ttf';
const String _outputPath = 'example/05_json_export.json';

void main() {
  final File fontFile = File(_fontPath);
  if (!fontFile.existsSync()) {
    stderr.writeln('Error: font not found at $_fontPath');
    exit(1);
  }

  final FontParser font = FontParser.parse(fontFile.readAsBytesSync());
  final TextPathResult result = font.generateGlyphPaths(
    'Path Data',
    fontSize: 48.0,
  );

  final List<Map<String, dynamic>> commands = result.toJson();
  _printStats(commands);

  final String encoded = const JsonEncoder.withIndent('  ').convert(commands);
  File(_outputPath).writeAsStringSync(encoded);
  stdout.writeln('Written: $_outputPath');
}

void _printStats(List<Map<String, dynamic>> commands) {
  final Map<String, int> counts = <String, int>{};
  for (final Map<String, dynamic> cmd in commands) {
    final String type = cmd['type'] as String;
    counts[type] = (counts[type] ?? 0) + 1;
  }

  stdout.writeln('Commands: ${commands.length} total');
  for (final MapEntry<String, int> entry in counts.entries) {
    stdout.writeln('  ${entry.key}: ${entry.value}');
  }
}
