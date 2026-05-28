import 'dart:io';
import 'package:glyph_path/glyph_path.dart';
import 'utils.dart';

void main(List<String> args) {
  if (args.length < 2) {
    stderr.writeln(
      'Usage: dart run example/02_svg_export.dart <latin_font.ttf> <cjk_font.ttf>\n'
      '  <latin_font.ttf>  Path to a Latin TrueType/OpenType font file.\n'
      '  <cjk_font.ttf>   Path to a CJK TrueType/OpenType font file.\n'
      '                    Free fonts: https://fonts.google.com  (download *.ttf)\n'
      '                                https://notofonts.github.io',
    );
    exit(1);
  }

  // --- Latin SVG ---
  final File latinFont = File(args[0]);
  if (!latinFont.existsSync()) {
    stderr.writeln('Error: font not found at ${args[0]}');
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
  final File cjkFont = File(args[1]);
  if (!cjkFont.existsSync()) {
    stderr.writeln('Error: CJK font not found at ${args[1]}');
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
