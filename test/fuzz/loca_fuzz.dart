import 'dart:typed_data';

import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/tables/loca.dart';

import 'helpers.dart';

void main() {
  final Uint8List seed = loadCorpusSeed('loca');
  runFuzzTarget(
    seed,
    (Uint8List b) =>
        parseLoca(BinaryReader(b), numGlyphs: 4, indexToLocFormat: 0),
    'loca',
  );
}
