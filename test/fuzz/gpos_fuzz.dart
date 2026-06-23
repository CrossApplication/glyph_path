import 'dart:io';
import 'dart:typed_data';

import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/tables/gpos.dart';

import 'helpers.dart';

void main() {
  final File seedFile = Directory(
    'test/fuzz/corpus/gpos',
  ).listSync().whereType<File>().first;
  final Uint8List seed = seedFile.readAsBytesSync();

  runFuzzTarget(seed, (Uint8List b) => parseGpos(BinaryReader(b)), 'gpos');
}
