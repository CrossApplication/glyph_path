/// Parser for the OpenType `GPOS` table, extracting PairPos (LookupType 2) kerning.
library;

import '../binary_reader.dart';
import '../font_header.dart';
import '../resource_limits.dart';

/// Parses the `GPOS` table and returns a kerning pair map.
///
/// [reader] must be a slice scoped to the GPOS table's declared byte range
/// (`BinaryReader.slice(gposEntry.offset, gposEntry.length)`).
///
/// Walks the `kern` feature in the FeatureList, then processes all LookupType 2
/// (PairPos) subtables in PairPosFormat 1 (specific pairs) and Format 2 (class pairs).
///
/// Keys are packed as `(leftGlyphId << 16) | rightGlyphId`.
/// Values are signed XAdvance amounts in font design units.
///
/// Returns an empty map if the table has no kern feature, no PairPos lookups, or
/// if the table data is truncated or structurally corrupt.
Map<int, int> parseGpos(BinaryReader reader, {int numGlyphs = 0}) {
  try {
    return _parseGposInternal(reader, numGlyphs: numGlyphs);
  } on RangeError {
    return <int, int>{};
  } on ArgumentError {
    return <int, int>{};
  } on FormatException {
    return <int, int>{};
  }
}

Map<int, int> _parseGposInternal(BinaryReader reader, {int numGlyphs = 0}) {
  final Map<int, int> result = <int, int>{};
  final List<int> pairCounter = <int>[0];

  reader.seek(0);
  reader.readUint16(); // majorVersion
  reader.readUint16(); // minorVersion
  reader.readUint16(); // scriptListOffset (unused)
  final int featureListOffset = reader.readUint16();
  final int lookupListOffset = reader.readUint16();

  if (featureListOffset == 0 ||
      lookupListOffset == 0 ||
      featureListOffset > reader.length ||
      lookupListOffset > reader.length) {
    return result;
  }

  final int featureListBase = featureListOffset;
  final int lookupListBase = lookupListOffset;

  // Collect lookup indices from all kern features.
  reader.seek(featureListBase);
  final int featureCount = reader.readUint16();
  if (featureCount > ResourceLimits.maxGposPairs) return result;

  final List<String> featureTags = <String>[];
  final List<int> featureRelOffsets = <int>[];
  for (int i = 0; i < featureCount; i++) {
    final int b0 = reader.readUint8();
    final int b1 = reader.readUint8();
    final int b2 = reader.readUint8();
    final int b3 = reader.readUint8();
    featureTags.add(String.fromCharCodes(<int>[b0, b1, b2, b3]));
    featureRelOffsets.add(reader.readUint16());
  }

  final Set<int> kernLookupIndices = <int>{};
  // Cumulative lookup-index references read across all `kern` features.
  // featureCount and each feature's lookupIndexCount are independent uint16
  // fields, so their product (not either factor alone) is the real DoS risk:
  // sharing one FeatureTable offset across thousands of `kern` features lets
  // a small buffer be re-read hundreds of millions of times.
  int totalKernLookupRefs = 0;
  for (int i = 0; i < featureCount; i++) {
    if (featureTags[i] == 'kern') {
      final int featureOffset = featureListBase + featureRelOffsets[i];
      if (featureOffset + 4 > reader.length) continue;
      reader.seek(featureOffset);
      reader.readUint16(); // featureParamsOffset
      final int lookupIndexCount = reader.readUint16();
      for (int j = 0; j < lookupIndexCount; j++) {
        totalKernLookupRefs++;
        if (totalKernLookupRefs > ResourceLimits.maxGposFeatureLookupRefs) {
          throw FontParseException(
            'GPOS FeatureList kern lookup-index reference count exceeds '
            'maxGposFeatureLookupRefs limit '
            '(${ResourceLimits.maxGposFeatureLookupRefs})',
          );
        }
        kernLookupIndices.add(reader.readUint16());
      }
    }
  }

  if (kernLookupIndices.isEmpty) return result;

  // Read LookupList offsets (relative to lookupListBase).
  reader.seek(lookupListBase);
  final int lookupCount = reader.readUint16();
  if (lookupCount > ResourceLimits.maxGposPairs) return result;
  final List<int> lookupRelOffsets = List<int>.generate(
    lookupCount,
    (_) => reader.readUint16(),
  );

  for (final int lookupIndex in kernLookupIndices) {
    if (lookupIndex >= lookupCount) continue;

    final int lookupBase = lookupListBase + lookupRelOffsets[lookupIndex];
    if (lookupBase >= reader.length) continue;
    reader.seek(lookupBase);
    final int lookupType = reader.readUint16();
    reader.readUint16(); // lookupFlag
    final int subTableCount = reader.readUint16();

    if (lookupType != 2) continue; // Only PairPos lookups.

    final List<int> subtableRelOffsets = List<int>.generate(
      subTableCount,
      (_) => reader.readUint16(),
    );

    for (final int subtableRelOff in subtableRelOffsets) {
      final int subtableBase = lookupBase + subtableRelOff;
      if (subtableBase >= reader.length) continue;
      reader.seek(subtableBase);
      final int posFormat = reader.readUint16();
      if (posFormat == 1) {
        _parsePairPosFormat1(reader, subtableBase, result, pairCounter);
      } else if (posFormat == 2) {
        _parsePairPosFormat2(
          reader,
          subtableBase,
          result,
          numGlyphs,
          pairCounter,
        );
      }
    }
  }

  return result;
}

void _parsePairPosFormat1(
  BinaryReader reader,
  int subtableBase,
  Map<int, int> result,
  List<int> pairCounter,
) {
  // reader is positioned at subtableBase + 2 (PosFormat already consumed).
  final int coverageOffset = reader.readUint16();
  final int valueFormat1 = reader.readUint16();
  final int valueFormat2 = reader.readUint16();
  final int pairSetCount = reader.readUint16();
  final List<int> pairSetRelOffsets = List<int>.generate(
    pairSetCount,
    (_) => reader.readUint16(),
  );

  final List<int> leftGlyphs = _parseCoverageOrdered(
    reader,
    subtableBase + coverageOffset,
  );

  for (int i = 0; i < pairSetCount && i < leftGlyphs.length; i++) {
    reader.seek(subtableBase + pairSetRelOffsets[i]);
    final int pairValueCount = reader.readUint16();
    for (int j = 0; j < pairValueCount; j++) {
      // Count every visited pair record, not just non-zero ones — a crafted
      // font with xAdvance=0 throughout would otherwise never trip this
      // guard while still driving up to pairSetCount × pairValueCount reads.
      pairCounter[0]++;
      if (pairCounter[0] > ResourceLimits.maxGposPairs) {
        throw FontParseException(
          'GPOS PairPos Format 1 exceeds maxGposPairs limit '
          '(${ResourceLimits.maxGposPairs})',
        );
      }
      final int rightGlyphId = reader.readUint16();
      final int xAdvance = _readXAdvance(reader, valueFormat1);
      _skipValueRecord(reader, valueFormat2);
      if (xAdvance != 0) {
        result[(leftGlyphs[i] << 16) | rightGlyphId] = xAdvance;
      }
    }
  }
}

void _parsePairPosFormat2(
  BinaryReader reader,
  int subtableBase,
  Map<int, int> result,
  int numGlyphs,
  List<int> pairCounter,
) {
  // reader is positioned at subtableBase + 2 (PosFormat already consumed).
  final int coverageOffset = reader.readUint16();
  final int valueFormat1 = reader.readUint16();
  final int valueFormat2 = reader.readUint16();
  final int classDef1Offset = reader.readUint16();
  final int classDef2Offset = reader.readUint16();
  final int class1Count = reader.readUint16();
  final int class2Count = reader.readUint16();
  // reader is now at subtableBase + 16: the start of the Class1 × Class2 matrix.
  final int matrixBase = subtableBase + 16;

  final int cellSize =
      _valueRecordSize(valueFormat1) + _valueRecordSize(valueFormat2);
  if (cellSize == 0) {
    // Both value formats are zero: no XAdvance fields exist in the matrix.
    // Skip immediately — the subtable carries no kerning information.
    return;
  }

  if (class1Count * class2Count > ResourceLimits.maxGposMatrixCells) {
    throw FontParseException(
      'GPOS PairPos Format 2 matrix size ($class1Count × $class2Count) '
      'exceeds limit (${ResourceLimits.maxGposMatrixCells})',
    );
  }

  final Map<int, int> classDef1 = _parseClassDef(
    reader,
    subtableBase + classDef1Offset,
    maxEntries: ResourceLimits.maxClassDefEntries,
  );
  final Map<int, int> classDef2 = _parseClassDef(
    reader,
    subtableBase + classDef2Offset,
    maxEntries: ResourceLimits.maxClassDefEntries,
  );
  final Set<int> coveredGlyphs = _parseCoverageOrdered(
    reader,
    subtableBase + coverageOffset,
  ).toSet();

  // Build reverse maps: class → list of glyph IDs.
  final Map<int, List<int>> class1ToGlyphs = <int, List<int>>{};
  for (final MapEntry<int, int> entry in classDef1.entries) {
    if (coveredGlyphs.contains(entry.key)) {
      class1ToGlyphs.putIfAbsent(entry.value, () => <int>[]).add(entry.key);
    }
  }
  // class1=0: covered glyphs not explicitly assigned in classDef1 (OpenType §7.3.4).
  final Set<int> explicitClass1Glyphs = classDef1.keys.toSet();
  for (final int g in coveredGlyphs) {
    if (!explicitClass1Glyphs.contains(g)) {
      class1ToGlyphs.putIfAbsent(0, () => <int>[]).add(g);
    }
  }

  final Map<int, List<int>> class2ToGlyphs = <int, List<int>>{};
  for (final MapEntry<int, int> entry in classDef2.entries) {
    class2ToGlyphs.putIfAbsent(entry.value, () => <int>[]).add(entry.key);
  }
  // class2=0: glyphs 0..numGlyphs-1 not explicitly in classDef2.
  // Pre-scan column 0 of the matrix to skip this when all class2=0 XAdvances are zero.
  if (numGlyphs > 0) {
    bool hasNonZeroClass2Zero = false;
    for (int c1 = 0; c1 < class1Count && !hasNonZeroClass2Zero; c1++) {
      reader.seek(matrixBase + c1 * class2Count * cellSize);
      if (_readXAdvance(reader, valueFormat1) != 0) hasNonZeroClass2Zero = true;
    }
    if (hasNonZeroClass2Zero) {
      final Set<int> explicitClass2Glyphs = classDef2.keys.toSet();
      for (int g = 0; g < numGlyphs; g++) {
        if (!explicitClass2Glyphs.contains(g)) {
          class2ToGlyphs.putIfAbsent(0, () => <int>[]).add(g);
        }
      }
    }
  }

  // Scan the matrix and emit non-zero pairs.
  reader.seek(matrixBase);
  for (int c1 = 0; c1 < class1Count; c1++) {
    for (int c2 = 0; c2 < class2Count; c2++) {
      final int xAdvance = _readXAdvance(reader, valueFormat1);
      _skipValueRecord(reader, valueFormat2);
      if (xAdvance != 0) {
        final List<int> leftGlyphs = class1ToGlyphs[c1] ?? <int>[];
        final List<int> rightGlyphs = class2ToGlyphs[c2] ?? <int>[];
        for (final int lg in leftGlyphs) {
          for (final int rg in rightGlyphs) {
            pairCounter[0]++;
            if (pairCounter[0] > ResourceLimits.maxGposPairs) {
              throw FontParseException(
                'GPOS PairPos Format 2 exceeds maxGposPairs limit '
                '(${ResourceLimits.maxGposPairs})',
              );
            }
            result[(lg << 16) | rg] = xAdvance;
          }
        }
      }
    }
  }
}

/// Returns covered glyph IDs in coverage-index order (used by Format 1 pair sets).
List<int> _parseCoverageOrdered(BinaryReader reader, int coverageOffset) {
  reader.seek(coverageOffset);
  final int format = reader.readUint16();
  if (format == 1) {
    final int glyphCount = reader.readUint16();
    return List<int>.generate(glyphCount, (_) => reader.readUint16());
  } else if (format == 2) {
    final int rangeCount = reader.readUint16();
    final List<int> result = <int>[];
    int totalCount = 0;
    for (int i = 0; i < rangeCount; i++) {
      final int start = reader.readUint16();
      final int end = reader.readUint16();
      reader.readUint16(); // startCoverageIndex
      for (int g = start; g <= end; g++) {
        totalCount++;
        if (totalCount > ResourceLimits.maxCoverageGlyphs) {
          throw FontParseException(
            'GPOS Coverage Format 2 expansion exceeds maxCoverageGlyphs '
            '(${ResourceLimits.maxCoverageGlyphs})',
          );
        }
        result.add(g);
      }
    }
    return result;
  }
  return <int>[];
}

/// Parses a ClassDef table and returns a glyph-to-class map.
///
/// Only glyph IDs with an explicit class assignment are included;
/// unclassified glyphs (class 0) are not enumerated.
///
/// Throws [FontParseException] if the cumulative entry count from Format 2
/// range expansion exceeds [maxEntries].
Map<int, int> _parseClassDef(
  BinaryReader reader,
  int classDefOffset, {
  int maxEntries = ResourceLimits.maxClassDefEntries,
}) {
  reader.seek(classDefOffset);
  final int format = reader.readUint16();
  final Map<int, int> result = <int, int>{};
  if (format == 1) {
    final int startGlyphId = reader.readUint16();
    final int glyphCount = reader.readUint16();
    if (glyphCount > maxEntries) {
      throw FontParseException(
        'GPOS ClassDef Format 1 glyph count limit ($maxEntries) exceeded',
      );
    }
    for (int i = 0; i < glyphCount; i++) {
      final int cls = reader.readUint16();
      if (cls != 0) result[startGlyphId + i] = cls;
    }
  } else if (format == 2) {
    final int rangeCount = reader.readUint16();
    int entryCount = 0;
    for (int i = 0; i < rangeCount; i++) {
      final int start = reader.readUint16();
      final int end = reader.readUint16();
      final int cls = reader.readUint16();
      if (cls != 0) {
        for (int g = start; g <= end; g++) {
          entryCount++;
          if (entryCount > maxEntries) {
            throw FontParseException(
              'GPOS ClassDef Format 2 entry count limit ($maxEntries) exceeded',
            );
          }
          result[g] = cls;
        }
      }
    }
  }
  return result;
}

/// Returns the byte size of a ValueRecord for the given [valueFormat].
int _valueRecordSize(int valueFormat) {
  int count = 0;
  for (int bit = 0; bit < 8; bit++) {
    if (valueFormat & (1 << bit) != 0) count++;
  }
  return count * 2;
}

/// Reads a ValueRecord per [valueFormat], returning only the XAdvance field.
///
/// Other present fields are read and discarded to keep the reader position correct.
int _readXAdvance(BinaryReader reader, int valueFormat) {
  int xAdv = 0;
  if (valueFormat & 0x0001 != 0) reader.readInt16(); // XPlacement
  if (valueFormat & 0x0002 != 0) reader.readInt16(); // YPlacement
  if (valueFormat & 0x0004 != 0) xAdv = reader.readInt16(); // XAdvance
  if (valueFormat & 0x0008 != 0) reader.readInt16(); // YAdvance
  if (valueFormat & 0x0010 != 0) reader.readUint16(); // XPlaDevice
  if (valueFormat & 0x0020 != 0) reader.readUint16(); // YPlaDevice
  if (valueFormat & 0x0040 != 0) reader.readUint16(); // XAdvDevice
  if (valueFormat & 0x0080 != 0) reader.readUint16(); // YAdvDevice
  return xAdv;
}

/// Reads and discards a ValueRecord according to [valueFormat].
void _skipValueRecord(BinaryReader reader, int valueFormat) {
  _readXAdvance(reader, valueFormat);
}
