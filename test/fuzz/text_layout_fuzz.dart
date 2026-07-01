import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:glyph_path/src/font_parser.dart';
import 'package:glyph_path/src/text_layout.dart';

import 'helpers.dart';

/// Unlike the other fuzz targets, this mutates UTF-8 text bytes (decoded with
/// `allowMalformed: true`) rather than font binary bytes — [TextLayout.layout]
/// takes a [String], not raw font data. The [Font] itself is parsed once from
/// a real fixture and held fixed; only the input text is fuzzed.
void main() {
  final Uint8List fontBytes = File(
    'test/fixtures/NotoSans-Regular.ttf',
  ).readAsBytesSync();
  final Font font = Font.parse(fontBytes);
  final TextLayout textLayout = TextLayout(font);

  final Uint8List seed = loadCorpusSeed('text_layout');
  runFuzzTarget(seed, (Uint8List b) {
    final String text = utf8.decode(b, allowMalformed: true);
    textLayout.layout(text, fontSize: 16.0, maxWidth: 200.0);
  }, 'text_layout');
}
