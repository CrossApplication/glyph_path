/// Parser for the OpenType `loca` (Index to Location) table.
import '../binary_reader.dart';

/// Reads the `loca` table and returns a list of `numGlyphs + 1` byte offsets
/// into the `glyf` table (relative to the start of `glyf`).
///
/// [indexToLocFormat] must be 0 (short, 2-byte entries scaled by 2) or
/// 1 (long, 4-byte entries). The value comes from the `head` table.
List<int> parseLoca(
    BinaryReader reader, {
    required int numGlyphs,
    required int indexToLocFormat,
  }) {
  final int count = numGlyphs + 1;
  if (indexToLocFormat == 0) {
    return List<int>.generate(count, (_) => reader.readUint16() * 2);
  } else {
    return List<int>.generate(count, (_) => reader.readUint32());
  }
}
