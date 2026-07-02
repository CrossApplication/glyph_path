import 'dart:typed_data';

import 'package:glyph_path/src/font_parser.dart';

import 'helpers.dart';

void main() {
  final Uint8List seed = loadCorpusSeed('font_parser');
  runFuzzTarget(seed, (Uint8List b) => Font.parse(b), 'font_parser');
}
