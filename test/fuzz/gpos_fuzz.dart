import 'dart:typed_data';

import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/tables/gpos.dart';

import 'helpers.dart';

void main() {
  final Uint8List seed = loadCorpusSeed('gpos');
  runFuzzTarget(seed, (Uint8List b) => parseGpos(BinaryReader(b)), 'gpos');
}
