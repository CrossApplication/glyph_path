/// Parser for the OpenType `loca` (Index to Location) table.
import '../binary_reader.dart';
import '../font_header.dart';

/// Reads the `loca` table and returns a list of `numGlyphs + 1` byte offsets
/// into the `glyf` table (relative to the start of `glyf`).
///
/// [indexToLocFormat] must be 0 (short, 2-byte entries scaled by 2) or
/// 1 (long, 4-byte entries). The value comes from the `head` table.
/// Throws [FontParseException] for any other value.
List<int> parseLoca(
  BinaryReader reader, {
  required int numGlyphs,
  required int indexToLocFormat,
}) {
  final int count = numGlyphs + 1;
  if (indexToLocFormat == 0) {
    final int requiredBytes = count * 2;
    if (reader.length < requiredBytes) {
      throw FontParseException(
        'loca table too short for short format: need $requiredBytes bytes, '
        'got ${reader.length}.',
      );
    }
    return List<int>.generate(count, (_) => reader.readUint16() * 2);
  } else if (indexToLocFormat == 1) {
    final int requiredBytes = count * 4;
    if (reader.length < requiredBytes) {
      throw FontParseException(
        'loca table too short for long format: need $requiredBytes bytes, '
        'got ${reader.length}.',
      );
    }
    return List<int>.generate(count, (_) => reader.readUint32());
  } else {
    throw FontParseException(
      'Invalid indexToLocFormat: $indexToLocFormat (must be 0 or 1)',
    );
  }
}
