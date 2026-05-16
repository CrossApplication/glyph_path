import 'dart:io';
import 'package:glyph_path/glyph_path.dart';
import 'utils.dart';

const String _fontPath = 'example/fonts/NotoSans-Regular.ttf';
const String _cjkFontPath = 'example/fonts/NotoSansJP-Regular.ttf';

void main() {
  final File fontFile = File(_fontPath);
  if (!fontFile.existsSync()) {
    stderr.writeln('Error: font not found at $_fontPath');
    exit(1);
  }
  final File cjkFontFile = File(_cjkFontPath);
  if (!cjkFontFile.existsSync()) {
    stderr.writeln('Error: CJK font not found at $_cjkFontPath');
    exit(1);
  }

  Directory('doc').createSync(recursive: true);

  final FontParser font = FontParser.parse(fontFile.readAsBytesSync());
  final FontParser cjkFont = FontParser.parse(cjkFontFile.readAsBytesSync());
  final TextLayout engine = TextLayout(font);

  // preview_latin.svg — basic Latin text path
  final TextPathResult latin = font.generateGlyphPaths(
    'Hello, World!',
    fontSize: 48.0,
  );
  writeSvg('doc/preview_latin.svg', latin);
  stdout.writeln('Written: doc/preview_latin.svg');

  // preview_cjk.svg — CJK / Japanese text (requires NotoSansJP-Regular.ttf for CJK glyphs)
  final TextPathResult cjk = cjkFont.generateGlyphPaths(
    '日本語テキスト',
    fontSize: 48.0,
  );
  writeSvg('doc/preview_cjk.svg', cjk);
  stdout.writeln('Written: doc/preview_cjk.svg');

  // preview_kerning.svg — kerning & ligature substitution
  final TextPathResult kerning = font.generateGlyphPaths(
    'Kerning & fi fl',
    fontSize: 48.0,
  );
  writeSvg('doc/preview_kerning.svg', kerning);
  stdout.writeln('Written: doc/preview_kerning.svg');

  // preview_multiline.svg — 3-line word-wrapped layout
  final TextLayoutResult multiline = engine.layout(
    'Pure Dart font parsing and text path generation.',
    fontSize: 32.0,
    maxWidth: 280.0,
    alignment: TextAlign.left,
  );
  writeSvgFromLayout('doc/preview_multiline.svg', multiline);
  stdout.writeln('Written: doc/preview_multiline.svg');
}
