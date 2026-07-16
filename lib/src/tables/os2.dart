/// Parser for the OpenType `OS/2` table (vertical metrics subset).
library;

import '../binary_reader.dart';

/// Parsed vertical metric fields from the OpenType `OS/2` table.
class Os2Metrics {
  /// Creates an [Os2Metrics] from the four parsed field values.
  const Os2Metrics({
    required this.fsSelection,
    required this.sTypoAscender,
    required this.sTypoDescender,
    required this.sTypoLineGap,
  });

  /// `fsSelection` bitfield. Bit 7 (`USE_TYPO_METRICS`) controls metric selection.
  final int fsSelection;

  /// Typographic ascender in design units (`sTypoAscender`).
  final int sTypoAscender;

  /// Typographic descender in design units (`sTypoDescender`, typically negative).
  final int sTypoDescender;

  /// Typographic line gap in design units (`sTypoLineGap`).
  final int sTypoLineGap;

  /// Whether bit 7 of [fsSelection] (`USE_TYPO_METRICS`) is set.
  ///
  /// When true, callers SHOULD prefer [sTypoAscender], [sTypoDescender], and
  /// [sTypoLineGap] over the equivalent `hhea` values.
  bool get useTypoMetrics => (fsSelection & 0x80) != 0;
}

// OS/2 table layout (minimum 74 bytes for version ≥ 0):
//   0: version(2), 2: xAvgCharWidth(2), 4: usWeightClass(2),
//   6: usWidthClass(2), 8: fsType(2) [fsSelection is a different field]
//
// Wait — fsSelection is at offset 62 in Windows-platform OS/2 layout:
//   62: fsSelection(2)
//   68: sTypoAscender(2), 70: sTypoDescender(2), 72: sTypoLineGap(2)
//
// Actually per OpenType spec:
//   Offset  Size  Field
//   0       uint16 version
//   2       int16  xAvgCharWidth
//   4       uint16 usWeightClass
//   6       uint16 usWidthClass
//   8       uint16 fsType
//   10      int16  ySubscriptXSize
//   12      int16  ySubscriptYSize
//   14      int16  ySubscriptXOffset
//   16      int16  ySubscriptYOffset
//   18      int16  ySuperscriptXSize
//   20      int16  ySuperscriptYSize
//   22      int16  ySuperscriptXOffset
//   24      int16  ySuperscriptYOffset
//   26      int16  yStrikeoutSize
//   28      int16  yStrikeoutPosition
//   30      int16  sFamilyClass
//   32      uint8[10] panose
//   42      uint32 ulUnicodeRange1
//   46      uint32 ulUnicodeRange2
//   50      uint32 ulUnicodeRange3
//   54      uint32 ulUnicodeRange4
//   58      char[4] achVendID
//   62      uint16 fsSelection     ← offset 62
//   64      uint16 usFirstCharIndex
//   66      uint16 usLastCharIndex
//   68      int16  sTypoAscender   ← offset 68
//   70      int16  sTypoDescender
//   72      int16  sTypoLineGap
//
// Minimum required: offset 72 + 2 = 74 bytes (present in all OS/2 versions ≥ 0).

const int _kMinOs2Bytes = 74;
const int _kFsSelectionOffset = 62;
const int _kTypoAscenderOffset = 68;
const int _kTypoDescenderOffset = 70;
const int _kTypoLineGapOffset = 72;

/// Parses vertical-metric fields from an `OS/2` table [reader].
///
/// Returns `null` if the table is shorter than the 74 bytes needed to read
/// through `sTypoLineGap` (Non-Fatal: caller falls back to `hhea` values).
Os2Metrics? parseOs2(BinaryReader reader) {
  if (reader.length < _kMinOs2Bytes) return null;
  final int base = reader.position;
  final int fsSelection = reader.readUint16At(base + _kFsSelectionOffset);
  final int sTypoAscender = reader.readInt16At(base + _kTypoAscenderOffset);
  final int sTypoDescender = reader.readInt16At(base + _kTypoDescenderOffset);
  final int sTypoLineGap = reader.readInt16At(base + _kTypoLineGapOffset);
  return Os2Metrics(
    fsSelection: fsSelection,
    sTypoAscender: sTypoAscender,
    sTypoDescender: sTypoDescender,
    sTypoLineGap: sTypoLineGap,
  );
}
