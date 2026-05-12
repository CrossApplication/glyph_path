import 'dart:io';
import 'package:glyph_path/glyph_path.dart';
import 'utils.dart';

const String _fontPath = 'example/fonts/NotoSans-Regular.ttf';
const String _outputPath = 'example/03_font_features.svg';

void main() {
  final File fontFile = File(_fontPath);
  if (!fontFile.existsSync()) {
    stderr.writeln('Error: font not found at $_fontPath');
    exit(1);
  }
  final FontParser font = FontParser.parse(fontFile.readAsBytesSync());
  final TextPathResult result = font.generatePath('Café Über ÑOËL fi fl ffl', fontSize: 48.0);
  writeSvg(_outputPath, result);
  stdout.writeln('Written: $_outputPath');
}
