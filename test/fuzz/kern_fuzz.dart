import 'dart:typed_data';

import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/tables/kern.dart';

import 'helpers.dart';

void main() {
  final Uint8List seed = loadCorpusSeed('kern');
  runFuzzTarget(seed, (Uint8List b) => parseKern(BinaryReader(b)), 'kern');
}
