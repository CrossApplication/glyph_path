import 'dart:typed_data';

import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/tables/head.dart';

import 'helpers.dart';

void main() {
  final Uint8List seed = loadCorpusSeed('head');
  runFuzzTarget(seed, (Uint8List b) => parseHead(BinaryReader(b)), 'head');
}
