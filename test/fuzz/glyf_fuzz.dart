import 'dart:io';
import 'dart:typed_data';

import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/tables/glyf.dart';
import 'package:glyph_path/src/tables/loca.dart';

import 'helpers.dart';

void main() {
  final File seedFile = Directory(
    'test/fuzz/corpus/glyf',
  ).listSync().whereType<File>().first;
  final Uint8List seed = seedFile.readAsBytesSync();

  runFuzzTarget(seed, (Uint8List b) {
    // Parse loca with a minimal numGlyphs=1 and long format to exercise the
    // loca parser, then attempt to parse the first glyph from the same bytes.
    final BinaryReader r = BinaryReader(b);
    final List<int> offsets = parseLoca(r, numGlyphs: 1, indexToLocFormat: 1);
    if (offsets.isNotEmpty && offsets[0] < b.length) {
      final BinaryReader glyph = BinaryReader(b);
      parseGlyph(glyph);
    }
  }, 'glyf');
}
