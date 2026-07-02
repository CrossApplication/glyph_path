import 'dart:typed_data';

import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/tables/os2.dart';

import 'helpers.dart';

void main() {
  final Uint8List seed = loadCorpusSeed('os2');
  runFuzzTarget(seed, (Uint8List b) => parseOs2(BinaryReader(b)), 'os2');
}
