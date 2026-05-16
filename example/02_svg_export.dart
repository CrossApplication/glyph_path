import 'dart:io';
import 'package:glyph_path/glyph_path.dart';
import 'utils.dart';

const String _latinFontPath = 'example/fonts/NotoSans-Regular.ttf';
const String _cjkFontPath = 'example/fonts/NotoSansJP-Regular.ttf';

void main() {
  // --- Latin SVG ---
  final File latinFont = File(_latinFontPath);
  if (!latinFont.existsSync()) {
    stderr.writeln('Error: font not found at $_latinFontPath');
    exit(1);
  }
  final FontParser font = FontParser.parse(latinFont.readAsBytesSync());
  final TextPathResult latinResult = font.generateGlyphPaths(
    'Hello, World!',
    fontSize: 48.0,
  );
  writeSvg('example/02_svg_latin.svg', latinResult);
  stdout.writeln('Written: example/02_svg_latin.svg');

  // --- CJK / Japanese SVG ---
  final File cjkFont = File(_cjkFontPath);
  if (!cjkFont.existsSync()) {
    stderr.writeln('Error: CJK font not found at $_cjkFontPath');
    exit(1);
  }
  final FontParser cjkParser = FontParser.parse(cjkFont.readAsBytesSync());
  final TextPathResult cjkResult = cjkParser.generateGlyphPaths(
    '日本語テキスト',
    fontSize: 48.0,
  );
  writeSvg('example/02_svg_cjk.svg', cjkResult);
  stdout.writeln('Written: example/02_svg_cjk.svg');
}
