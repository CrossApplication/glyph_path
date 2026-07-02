import 'dart:typed_data';

import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/tables/maxp.dart';

import 'helpers.dart';

void main() {
  final Uint8List seed = loadCorpusSeed('maxp');
  runFuzzTarget(seed, (Uint8List b) => parseMaxp(BinaryReader(b)), 'maxp');
}
