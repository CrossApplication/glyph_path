import 'dart:io';
import 'package:glyph_path/glyph_path.dart';

const String _fontPath = 'example/fonts/NotoSans-Regular.ttf';
const String _text = 'Hello Dart';
const double _fontSize = 48.0;

void main() {
  final File fontFile = File(_fontPath);
  if (!fontFile.existsSync()) {
    stderr.writeln('Error: font not found at $_fontPath');
    exit(1);
  }

  final FontParser font = FontParser.parse(fontFile.readAsBytesSync());

  // --- generateGlyphPaths: iterate PathCommand subtypes ---
  final TextPathResult result = font.generateGlyphPaths(
    _text,
    fontSize: _fontSize,
  );

  final Map<String, int> counts = <String, int>{};
  for (final PathCommand cmd in result.commands) {
    final String type = switch (cmd) {
      MoveTo() => 'MoveTo',
      LineTo() => 'LineTo',
      QuadTo() => 'QuadTo',
      CubicTo() => 'CubicTo',
      ClosePath() => 'ClosePath',
    };
    counts[type] = (counts[type] ?? 0) + 1;
  }

  stdout.writeln('generateGlyphPaths("$_text", fontSize: $_fontSize)');
  stdout.writeln('  total commands : ${result.commands.length}');
  for (final MapEntry<String, int> e in counts.entries) {
    stdout.writeln('  ${e.key.padRight(10)}: ${e.value}');
  }
  stdout.writeln('  unitsPerEm     : ${result.unitsPerEm}');
  stdout.writeln('  ascender       : ${result.ascender}');
  stdout.writeln('  descender      : ${result.descender}');

  // --- measureText: advance width without generating paths ---
  final double advance = font.measureText(_text, fontSize: _fontSize);
  stdout.writeln('\nmeasureText("$_text", fontSize: $_fontSize) → $advance');
}
