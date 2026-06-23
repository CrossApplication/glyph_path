import 'dart:io';
import 'dart:typed_data';

import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/tables/cmap.dart';

import 'helpers.dart';

void main() {
  final File seedFile = Directory(
    'test/fuzz/corpus/cmap',
  ).listSync().whereType<File>().first;
  final Uint8List seed = seedFile.readAsBytesSync();

  runFuzzTarget(seed, (Uint8List b) => parseCmapTable(BinaryReader(b)), 'cmap');
}
