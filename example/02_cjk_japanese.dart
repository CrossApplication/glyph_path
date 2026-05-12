import 'dart:io';
import 'package:glyph_path/glyph_path.dart';
import 'utils.dart';

const String _fontPath = 'example/fonts/NotoSansJP-Regular.ttf';
const String _outputPath = 'example/02_cjk_japanese.svg';

void main() {
  final File fontFile = File(_fontPath);
  if (!fontFile.existsSync()) {
    stderr.writeln('Error: font not found at $_fontPath');
    exit(1);
  }
  final FontParser font = FontParser.parse(fontFile.readAsBytesSync());
  final TextPathResult result =
      font.generatePath('日本語のレンダリング ひらがな カタカナ 漢字', fontSize: 48.0);
  writeSvg(_outputPath, result);
  stdout.writeln('Written: $_outputPath');
}
