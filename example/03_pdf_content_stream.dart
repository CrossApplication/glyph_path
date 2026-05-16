import 'dart:io';
import 'package:glyph_path/glyph_path.dart';

const String _fontPath = 'example/fonts/NotoSans-Regular.ttf';

void main() {
  final File fontFile = File(_fontPath);
  if (!fontFile.existsSync()) {
    stderr.writeln('Error: font not found at $_fontPath');
    exit(1);
  }

  final FontParser font = FontParser.parse(fontFile.readAsBytesSync());
  final TextPathResult result = font.generateGlyphPaths(
    'Hello PDF',
    fontSize: 48.0,
  );

  // toPdfContentStream() emits PDF path construction operators (PDF 1.7 §8.5.2).
  // Quadratic Bézier curves are automatically elevated to cubic.
  final String ops = result.toPdfContentStream();

  stdout.writeln('toPdfContentStream() — ${ops.length} characters');
  stdout.writeln('--- first 500 chars ---');
  stdout.writeln(ops.length > 500 ? '${ops.substring(0, 500)}…' : ops);
}
