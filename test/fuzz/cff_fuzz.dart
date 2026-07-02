import 'dart:typed_data';

import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/tables/cff.dart';

import 'helpers.dart';

void main() {
  final Uint8List seed = loadCorpusSeed('cff');
  runFuzzTarget(seed, (Uint8List b) => parseCff(BinaryReader(b)), 'cff');
}
