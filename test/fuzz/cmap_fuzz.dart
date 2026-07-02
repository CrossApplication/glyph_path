import 'dart:typed_data';

import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/tables/cmap.dart';

import 'helpers.dart';

void main() {
  final Uint8List seed = loadCorpusSeed('cmap');
  runFuzzTarget(seed, (Uint8List b) => parseCmapTable(BinaryReader(b)), 'cmap');
}
