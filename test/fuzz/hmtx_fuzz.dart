import 'dart:typed_data';

import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/tables/hmtx.dart';

import 'helpers.dart';

void main() {
  final Uint8List seed = loadCorpusSeed('hmtx');
  runFuzzTarget(
    seed,
    (Uint8List b) =>
        parseHmtx(BinaryReader(b), numberOfHMetrics: 1, numGlyphs: 1),
    'hmtx',
  );
}
