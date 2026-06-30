/// Parser for the OpenType `GSUB` (Glyph Substitution) table.
///
/// Only Lookup Type 4 (Ligature Substitution) is supported.
/// Lookups are filtered to those referenced by the `liga` (Standard Ligatures) feature.
import '../binary_reader.dart';
import '../font_header.dart';
import '../resource_limits.dart';

/// A single ligature substitution rule.
///
/// Matches [components] (the 2nd and later glyphs) following a first-glyph key,
/// and replaces the full sequence with [ligGlyph].
class LigatureRule {
  /// Creates a [LigatureRule] with the given component sequence and output glyph.
  const LigatureRule({required this.components, required this.ligGlyph});

  /// Glyph IDs for the 2nd and subsequent glyphs in the ligature sequence.
  final List<int> components;

  /// Glyph ID that replaces the matched sequence.
  final int ligGlyph;
}

/// A single GSUB Lookup Type 4 table.
///
/// [ligatureSets] maps a first-glyph ID to the list of [LigatureRule]s that
/// begin with that glyph.
class GsubLookup {
  /// Creates a [GsubLookup] with the given ligature sets.
  const GsubLookup({required this.ligatureSets});

  /// Maps a first-glyph ID to the ligature rules that start with that glyph.
  final Map<int, List<LigatureRule>> ligatureSets;
}

/// Parsed representation of the GSUB table, containing only `liga` lookups.
class GsubTable {
  /// Creates a [GsubTable] with the given lookup indices and lookup data.
  const GsubTable({required this.ligaLookupIndices, required this.lookups});

  /// Raw LookupList indices referenced by the GSUB `liga` feature.
  ///
  /// These are zero-based indices into the GSUB LookupList, not indices into
  /// [lookups]. Because [lookups] contains only Type 4 entries, a value here
  /// may have no corresponding entry in [lookups] (e.g. when the lookup at
  /// that index is not Type 4 and was therefore skipped).
  final List<int> ligaLookupIndices;

  /// All parsed ligature lookups.
  final List<GsubLookup> lookups;
}

// ---------------------------------------------------------------------------
// Coverage table helpers
// ---------------------------------------------------------------------------

/// Returns the coverage index of [glyphId] in the coverage subtable at
/// [coverageOffset] within [reader]'s buffer, or -1 if not covered.
int lookupCoverage(BinaryReader reader, int coverageOffset, int glyphId) {
  final int format = reader.readUint16At(coverageOffset);
  if (format == 1) {
    return _lookupCoverageFormat1(reader, coverageOffset, glyphId);
  } else if (format == 2) {
    return _lookupCoverageFormat2(reader, coverageOffset, glyphId);
  }
  return -1;
}

int _lookupCoverageFormat1(BinaryReader reader, int baseOffset, int glyphId) {
  final int count = reader.readUint16At(baseOffset + 2);
  for (int i = 0; i < count; i++) {
    final int id = reader.readUint16At(baseOffset + 4 + i * 2);
    if (id == glyphId) return i;
  }
  return -1;
}

int _lookupCoverageFormat2(BinaryReader reader, int baseOffset, int glyphId) {
  final int rangeCount = reader.readUint16At(baseOffset + 2);
  if (rangeCount > ResourceLimits.maxCoverageRangeRecords) {
    throw FontParseException(
      'GSUB Coverage Format 2 range count ($rangeCount) exceeds limit '
      '(${ResourceLimits.maxCoverageRangeRecords})',
    );
  }
  for (int i = 0; i < rangeCount; i++) {
    final int entryOffset = baseOffset + 4 + i * 6;
    final int startGlyph = reader.readUint16At(entryOffset);
    final int endGlyph = reader.readUint16At(entryOffset + 2);
    final int startCoverageIndex = reader.readUint16At(entryOffset + 4);
    if (glyphId >= startGlyph && glyphId <= endGlyph) {
      return startCoverageIndex + (glyphId - startGlyph);
    }
  }
  return -1;
}

// ---------------------------------------------------------------------------
// GSUB table parser
// ---------------------------------------------------------------------------

/// Parses the `GSUB` table and returns a [GsubTable] containing only Lookup
/// Type 4 entries referenced by the `liga` feature.
///
/// [reader] must be a slice scoped to the GSUB table's declared byte range
/// (`BinaryReader.slice(gsubEntry.offset, gsubEntry.length)`).
///
/// Returns `null` only when `majorVersion != 1`.
/// Returns a non-null empty [GsubTable] when the `liga` feature is absent.
/// Throws [FontParseException] if the buffer is too short to contain the header.
GsubTable? parseGsub(BinaryReader reader) {
  if (reader.length < 10) {
    throw FontParseException('GSUB table too short');
  }

  final int majorVersion = reader.readUint16At(0);
  if (majorVersion != 1) return null;

  final int featureListOffset = reader.readUint16At(6);
  final int lookupListOffset = reader.readUint16At(8);

  final List<int> ligaIndices = _collectLigaLookupIndices(
    reader,
    featureListOffset,
  );
  if (ligaIndices.isEmpty)
    return const GsubTable(ligaLookupIndices: <int>[], lookups: <GsubLookup>[]);

  final List<GsubLookup> lookups = _parseLookupList(
    reader,
    lookupListOffset,
    ligaIndices,
  );
  return GsubTable(ligaLookupIndices: ligaIndices, lookups: lookups);
}

/// Collects LookupList indices for all `liga` features in the FeatureList.
List<int> _collectLigaLookupIndices(
  BinaryReader reader,
  int featureListOffset,
) {
  final int featureCount = reader.readUint16At(featureListOffset);
  final Set<int> indices = <int>{};
  // Cumulative lookup-index references read across all `liga` features.
  // featureCount and each feature's lookupIndexCount are independent uint16
  // fields, so their product (not either factor alone) is the real DoS risk.
  int totalRefs = 0;

  for (int i = 0; i < featureCount; i++) {
    final int recordOffset = featureListOffset + 2 + i * 6;
    // Feature tag is 4 bytes: 'l','i','g','a'
    final int b0 = reader.readUint8At(recordOffset);
    final int b1 = reader.readUint8At(recordOffset + 1);
    final int b2 = reader.readUint8At(recordOffset + 2);
    final int b3 = reader.readUint8At(recordOffset + 3);
    if (b0 == 0x6c && b1 == 0x69 && b2 == 0x67 && b3 == 0x61) {
      // 'liga'
      final int featureOffset =
          featureListOffset + reader.readUint16At(recordOffset + 4);
      // FeatureTable: 2-byte featureParamsOffset, 2-byte lookupIndexCount,
      // then lookupIndexCount * 2-byte indices
      final int lookupCount = reader.readUint16At(featureOffset + 2);
      for (int j = 0; j < lookupCount; j++) {
        totalRefs++;
        if (totalRefs > ResourceLimits.maxGsubFeatureLookupRefs) {
          throw FontParseException(
            'GSUB FeatureList liga lookup-index reference count exceeds '
            'maxGsubFeatureLookupRefs limit '
            '(${ResourceLimits.maxGsubFeatureLookupRefs})',
          );
        }
        indices.add(reader.readUint16At(featureOffset + 4 + j * 2));
      }
    }
  }

  return indices.toList()..sort();
}

/// Parses Lookup Type 4 subtables for the given [ligaIndices].
List<GsubLookup> _parseLookupList(
  BinaryReader reader,
  int lookupListOffset,
  List<int> ligaIndices,
) {
  final int lookupCount = reader.readUint16At(lookupListOffset);
  final List<GsubLookup> result = <GsubLookup>[];
  int totalRules = 0;
  // Cumulative Coverage Format 2 range-record comparisons across every
  // _glyphAtCoverageIndex call in this parse. Bounds the combined cost of
  // ligSetCount × rangeCount, since neither factor alone is bounded tightly
  // enough to prevent a multi-billion-comparison crafted font.
  final List<int> coverageScanSteps = <int>[0];

  for (final int idx in ligaIndices) {
    if (idx >= lookupCount) continue;
    final int lookupOffset =
        lookupListOffset + reader.readUint16At(lookupListOffset + 2 + idx * 2);
    final int lookupType = reader.readUint16At(lookupOffset);
    if (lookupType != 4) continue; // Only Type 4 (Ligature Substitution)

    final int subtableCount = reader.readUint16At(lookupOffset + 4);
    if (subtableCount > ResourceLimits.maxGsubSubtablesPerLookup) {
      throw FontParseException(
        'GSUB Lookup subtable count ($subtableCount) exceeds limit '
        '(${ResourceLimits.maxGsubSubtablesPerLookup})',
      );
    }
    final Map<int, List<LigatureRule>> ligatureSets =
        <int, List<LigatureRule>>{};

    for (int s = 0; s < subtableCount; s++) {
      final int subtableRelOffset = reader.readUint16At(
        lookupOffset + 6 + s * 2,
      );
      final int subtableOffset = lookupOffset + subtableRelOffset;
      // Ligature Substitution Format 1
      final int coverageRelOffset = reader.readUint16At(subtableOffset + 2);
      final int coverageOffset = subtableOffset + coverageRelOffset;
      final int ligSetCount = reader.readUint16At(subtableOffset + 4);

      for (int ls = 0; ls < ligSetCount; ls++) {
        final int ligSetRelOffset = reader.readUint16At(
          subtableOffset + 6 + ls * 2,
        );
        final int ligSetOffset = subtableOffset + ligSetRelOffset;
        final int ligCount = reader.readUint16At(ligSetOffset);

        // Find the first glyph via coverage table (coverage index == ls)
        // We need to reverse-lookup: find glyph with coverageIndex == ls.
        // Instead, we iterate the coverage table directly.
        final int firstGlyph = _glyphAtCoverageIndex(
          reader,
          coverageOffset,
          ls,
          coverageScanSteps,
        );
        if (firstGlyph == -1) continue;

        final List<LigatureRule> rules = <LigatureRule>[];
        for (int li = 0; li < ligCount; li++) {
          totalRules++;
          if (totalRules > ResourceLimits.maxLigaRules) {
            throw FontParseException(
              'GSUB ligature rule count limit '
              '(${ResourceLimits.maxLigaRules}) exceeded',
            );
          }
          final int ligRelOffset = reader.readUint16At(
            ligSetOffset + 2 + li * 2,
          );
          final int ligOffset = ligSetOffset + ligRelOffset;
          final int ligGlyph = reader.readUint16At(ligOffset);
          final int compCount = reader.readUint16At(ligOffset + 2);
          if (compCount < 1 ||
              compCount > ResourceLimits.maxLigatureComponentCount) {
            throw FontParseException(
              'GSUB ligature compCount $compCount is outside the valid range '
              '1..${ResourceLimits.maxLigatureComponentCount}',
            );
          }
          // compCount includes the first glyph (from coverage), so components
          // are the remaining compCount-1 glyphs.
          final List<int> components = <int>[];
          for (int c = 0; c < compCount - 1; c++) {
            components.add(reader.readUint16At(ligOffset + 4 + c * 2));
          }
          rules.add(LigatureRule(components: components, ligGlyph: ligGlyph));
        }

        ligatureSets.update(
          firstGlyph,
          (List<LigatureRule> existing) => existing..addAll(rules),
          ifAbsent: () => rules.toList(),
        );
      }
    }

    result.add(GsubLookup(ligatureSets: ligatureSets));
  }

  return result;
}

/// Returns the glyph ID at [targetIndex] in the coverage table at [coverageOffset],
/// or -1 if out of range.
///
/// [scanSteps] accumulates Format 2 range-record comparisons across all calls
/// within a single GSUB parse; exceeding [ResourceLimits.maxGsubCoverageScanSteps]
/// throws [FontParseException] (see [_parseLookupList]).
int _glyphAtCoverageIndex(
  BinaryReader reader,
  int coverageOffset,
  int targetIndex,
  List<int> scanSteps,
) {
  final int format = reader.readUint16At(coverageOffset);
  if (format == 1) {
    final int count = reader.readUint16At(coverageOffset + 2);
    if (targetIndex < count) {
      return reader.readUint16At(coverageOffset + 4 + targetIndex * 2);
    }
    return -1;
  } else if (format == 2) {
    final int rangeCount = reader.readUint16At(coverageOffset + 2);
    if (rangeCount > ResourceLimits.maxCoverageRangeRecords) {
      throw FontParseException(
        'GSUB Coverage Format 2 range count ($rangeCount) exceeds limit '
        '(${ResourceLimits.maxCoverageRangeRecords})',
      );
    }
    for (int i = 0; i < rangeCount; i++) {
      scanSteps[0]++;
      if (scanSteps[0] > ResourceLimits.maxGsubCoverageScanSteps) {
        throw FontParseException(
          'GSUB ligature coverage scan exceeds maxGsubCoverageScanSteps '
          'limit (${ResourceLimits.maxGsubCoverageScanSteps})',
        );
      }
      final int entryOffset = coverageOffset + 4 + i * 6;
      final int startGlyph = reader.readUint16At(entryOffset);
      final int endGlyph = reader.readUint16At(entryOffset + 2);
      final int startCoverageIndex = reader.readUint16At(entryOffset + 4);
      final int rangeSize = endGlyph - startGlyph + 1;
      if (targetIndex >= startCoverageIndex &&
          targetIndex < startCoverageIndex + rangeSize) {
        return startGlyph + (targetIndex - startCoverageIndex);
      }
    }
    return -1;
  }
  return -1;
}
