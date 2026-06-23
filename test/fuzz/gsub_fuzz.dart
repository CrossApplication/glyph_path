import 'dart:typed_data';

import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/tables/gsub_table.dart';

import 'helpers.dart';

void main() {
  final Uint8List seed = loadCorpusSeed('gsub');
  runFuzzTarget(seed, (Uint8List b) => parseGsub(BinaryReader(b)), 'gsub');
}
