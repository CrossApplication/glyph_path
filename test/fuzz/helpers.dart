import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:glyph_path/src/font_parser.dart';

/// Returns the first file found in `test/fuzz/corpus/<targetName>/` as seed
/// bytes, creating the directory if it does not exist.  Falls back to a
/// four-byte zeroed buffer so the fuzz loop still runs in a clean CI checkout
/// where the corpus has not been populated yet.
Uint8List loadCorpusSeed(String targetName) {
  final Directory dir = Directory('test/fuzz/corpus/$targetName');
  if (!dir.existsSync()) dir.createSync(recursive: true);
  final File? first = dir.listSync().whereType<File>().firstOrNull;
  return first?.readAsBytesSync() ?? Uint8List(4);
}

/// Runs a time-bounded random-mutation fuzz loop against [fn].
///
/// Always mutates from the original [seed] (not the previous mutated value) to
/// preserve binary structure (magic numbers, table offsets) across iterations.
/// [FontParseException] is silently discarded — it is the parser's expected
/// response to malformed input.  Any other exception is treated as a true bug:
/// the failing bytes are written to `test/fuzz/corpus/<target>/` before
/// rethrowing.
///
/// The fuzz duration defaults to 60 seconds but can be overridden via the
/// `FUZZ_DURATION_SECONDS` environment variable.
void runFuzzTarget(
  Uint8List seed,
  void Function(Uint8List) fn,
  String targetName, {
  Duration? duration,
}) {
  final int seconds =
      int.tryParse(Platform.environment['FUZZ_DURATION_SECONDS'] ?? '') ?? 60;
  final Duration effectiveDuration = duration ?? Duration(seconds: seconds);

  final Random rng = Random();
  final Stopwatch sw = Stopwatch()..start();

  while (sw.elapsed < effectiveDuration) {
    final Uint8List mutated = _mutate(seed, rng);
    try {
      fn(mutated);
    } on FontParseException {
      // Expected defensive behavior — not a bug.
    } catch (_) {
      _saveReproducer(mutated, targetName);
      rethrow;
    }
  }
}

Uint8List _mutate(Uint8List src, Random rng) {
  final Uint8List copy = Uint8List.fromList(src);
  if (copy.isEmpty) return copy;

  // Flip between 1 and ~1% of bytes (at least 1, at most 16).
  final int mutations =
      1 + rng.nextInt(max(1, min(16, copy.length ~/ 100 + 1)));
  for (int i = 0; i < mutations; i++) {
    final int pos = rng.nextInt(copy.length);
    copy[pos] = rng.nextInt(256);
  }
  return copy;
}

void _saveReproducer(Uint8List data, String targetName) {
  final Directory dir = Directory('test/fuzz/corpus/$targetName');
  if (!dir.existsSync()) dir.createSync(recursive: true);

  // Use a timestamp-like counter based on the file count to avoid collisions.
  final int idx = dir.listSync().length;
  final File file = File('${dir.path}/reproducer_$idx.bin');
  file.writeAsBytesSync(data);
  // ignore: avoid_print
  print('Reproducer saved: ${file.path}');
}
