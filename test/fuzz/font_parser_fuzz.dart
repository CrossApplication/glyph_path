import 'dart:io';
import 'dart:typed_data';

import 'package:glyph_path/src/font_parser.dart';

import 'helpers.dart';

void main() {
  final File seedFile = Directory(
    'test/fuzz/corpus/font_parser',
  ).listSync().whereType<File>().first;
  final Uint8List seed = seedFile.readAsBytesSync();

  runFuzzTarget(seed, (Uint8List b) => Font.parse(b), 'font_parser');
}
