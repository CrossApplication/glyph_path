import 'dart:typed_data';

import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/tables/hhea.dart';

import 'helpers.dart';

void main() {
  final Uint8List seed = loadCorpusSeed('hhea');
  runFuzzTarget(seed, (Uint8List b) => parseHhea(BinaryReader(b)), 'hhea');
}
