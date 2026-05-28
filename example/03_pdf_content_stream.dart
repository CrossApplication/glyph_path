import 'dart:io';
import 'package:glyph_path/glyph_path.dart';

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln(
      'Usage: dart run example/03_pdf_content_stream.dart <font.ttf>\n'
      '  <font.ttf>  Path to a TrueType/OpenType font file.\n'
      '              Free fonts: https://fonts.google.com  (download *.ttf)\n'
      '                          https://notofonts.github.io',
    );
    exit(1);
  }

  final File fontFile = File(args[0]);
  if (!fontFile.existsSync()) {
    stderr.writeln('Error: font not found at ${args[0]}');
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
