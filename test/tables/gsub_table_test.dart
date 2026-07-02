import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/binary_reader.dart';
import 'package:glyph_path/src/font_header.dart';
import 'package:glyph_path/src/resource_limits.dart';
import 'package:glyph_path/src/tables/gsub_table.dart';

// ---------------------------------------------------------------------------
// GSUB binary builders
// ---------------------------------------------------------------------------

/// Builds a minimal GSUB table with one `liga` feature pointing to one
/// Lookup Type 4 subtable that contains [ligatureSets].
///
/// [ligatureSets] maps firstGlyphId to a list of (components, ligGlyph) pairs.
Uint8List _buildGsubTable(
  Map<int, List<(List<int> components, int ligGlyph)>> ligatureSets,
) {
  // We build the table bottom-up to compute offsets.

  // 1. Build each Ligature record: ligGlyph(2) + compCount(2) + components(2*n)
  // 2. Build each LigatureSet: count(2) + offsets to Ligatures
  // 3. Build Lookup Type 4 subtable Format 1:
  //    substFormat(2) + coverageOffset(2) + ligSetCount(2) + offsets + Coverage + LigSets + Ligatures
  // 4. Build LookupTable: type(2) + flag(2) + count(2) + offset(2)
  // 5. Build LookupList: count(2) + offset(2)
  // 6. Build FeatureTable for 'liga': featureParams(2) + lookupCount(2) + lookupIndex(2)
  // 7. Build FeatureList: count(2) + tag(4) + featureOffset(2)
  // 8. Build GSUB header: majorVersion(2) + minorVersion(2) + scriptListOffset(2) +
  //                       featureListOffset(2) + lookupListOffset(2)
  //    We use a dummy ScriptList (just count=0).

  final List<int> firstGlyphs = ligatureSets.keys.toList()..sort();

  // --- Per-LigatureSet data ---
  // Each LigatureSet consists of a count header and ligature record offsets.
  // Each Ligature record: ligGlyph(2) + componentCount(2) + component_glyphs(2*n)
  // componentCount in the binary = components.length + 1 (includes firstGlyph slot)

  // Compute sizes
  final Map<int, List<int>> ligatureRecordSizes =
      <int, List<int>>{}; // firstGlyph -> list of record sizes
  for (final int fg in firstGlyphs) {
    final List<(List<int>, int)> rules = ligatureSets[fg]!;
    ligatureRecordSizes[fg] = rules
        .map(((List<int>, int) r) => 4 + r.$1.length * 2)
        .toList();
  }

  // For each LigatureSet: 2 (count) + 2*ruleCount (offset array) + sum(recordSizes)
  final List<int> ligSetSizes = <int>[];
  for (final int fg in firstGlyphs) {
    final List<(List<int>, int)> rules = ligatureSets[fg]!;
    final List<int> recs = ligatureRecordSizes[fg]!;
    ligSetSizes.add(
      2 + 2 * rules.length + recs.reduce((int a, int b) => a + b),
    );
  }

  // Coverage Format 1: 4 + 2*count
  final int coverageSize = 4 + firstGlyphs.length * 2;

  // Subtable:
  //   substFormat(2) + coverageOffset(2) + ligSetCount(2) = 6
  //   + 2 * ligSetCount (offsets)
  //   + coverageSize
  //   + sum(ligSetSizes)
  final int ligSetCount = firstGlyphs.length;
  final int subtableHeaderSize = 6 + 2 * ligSetCount;
  // offsets within subtable: coverage starts at subtableHeaderSize
  final int coverageOffsetInSubtable = subtableHeaderSize;
  // ligSets start after coverage
  int ligSetBaseInSubtable = coverageOffsetInSubtable + coverageSize;
  final List<int> ligSetOffsetsInSubtable = <int>[];
  for (int i = 0; i < ligSetCount; i++) {
    ligSetOffsetsInSubtable.add(ligSetBaseInSubtable);
    ligSetBaseInSubtable += ligSetSizes[i];
  }
  final int subtableSize = ligSetBaseInSubtable;

  // LookupTable: type(2) + flag(2) + subtableCount(2) + subtableOffset(2) = 8
  const int lookupSize = 8;
  // LookupList: count(2) + offset(2) = 4
  const int lookupListSize = 4;

  // FeatureTable for 'liga': featureParams(2) + lookupIndexCount(2) + index(2) = 6
  const int featureTableSize = 6;
  // FeatureList: count(2) + record(tag=4 + offset=2) = 8
  const int featureListSize = 8;

  // Dummy ScriptList: just count(2) = 2
  const int scriptListSize = 2;

  // GSUB Header: majorVersion(2) + minorVersion(2) + scriptListOffset(2) +
  //              featureListOffset(2) + lookupListOffset(2) = 10
  const int headerSize = 10;

  // Absolute offsets (all relative to start of table)
  const int scriptListAbsOffset = headerSize;
  const int featureListAbsOffset = scriptListAbsOffset + scriptListSize;
  const int featureTableAbsOffset = featureListAbsOffset + featureListSize;
  const int lookupListAbsOffset = featureTableAbsOffset + featureTableSize;
  const int lookupTableAbsOffset = lookupListAbsOffset + lookupListSize;
  const int subtableAbsOffset = lookupTableAbsOffset + lookupSize;
  final int totalSize = subtableAbsOffset + subtableSize;

  final Uint8List bytes = Uint8List(totalSize);
  final ByteData v = ByteData.sublistView(bytes);
  int pos = 0;

  // GSUB Header
  v.setUint16(pos, 1, Endian.big);
  pos += 2; // majorVersion = 1
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // minorVersion = 0
  v.setUint16(pos, scriptListAbsOffset, Endian.big);
  pos += 2; // scriptListOffset
  v.setUint16(pos, featureListAbsOffset, Endian.big);
  pos += 2; // featureListOffset
  v.setUint16(pos, lookupListAbsOffset, Endian.big);
  pos += 2; // lookupListOffset

  // ScriptList (dummy, 0 scripts)
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // count = 0

  // FeatureList: count=1, record: tag='liga' + featureOffset (relative to featureList)
  v.setUint16(pos, 1, Endian.big);
  pos += 2; // featureCount = 1
  // 'liga' = 0x6c 0x69 0x67 0x61
  bytes[pos] = 0x6c;
  bytes[pos + 1] = 0x69;
  bytes[pos + 2] = 0x67;
  bytes[pos + 3] = 0x61;
  pos += 4;
  // featureOffset relative to featureList start
  v.setUint16(pos, featureTableAbsOffset - featureListAbsOffset, Endian.big);
  pos += 2;

  // FeatureTable: featureParams=0, lookupIndexCount=1, lookupIndex=0
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // featureParams
  v.setUint16(pos, 1, Endian.big);
  pos += 2; // lookupIndexCount = 1
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // lookupIndex = 0

  // LookupList: lookupCount=1, offset to LookupTable (relative to LookupList)
  v.setUint16(pos, 1, Endian.big);
  pos += 2; // lookupCount = 1
  v.setUint16(pos, lookupTableAbsOffset - lookupListAbsOffset, Endian.big);
  pos += 2;

  // LookupTable: type=4, flag=0, subtableCount=1, offset to subtable (relative to LookupTable)
  v.setUint16(pos, 4, Endian.big);
  pos += 2; // lookupType = 4
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // lookupFlag = 0
  v.setUint16(pos, 1, Endian.big);
  pos += 2; // subtableCount = 1
  v.setUint16(pos, subtableAbsOffset - lookupTableAbsOffset, Endian.big);
  pos += 2;

  // Subtable header (Ligature Substitution Format 1)
  final int subtableStart = pos;
  v.setUint16(pos, 1, Endian.big);
  pos += 2; // substFormat = 1
  v.setUint16(pos, coverageOffsetInSubtable, Endian.big);
  pos += 2; // coverageOffset (relative to subtable)
  v.setUint16(pos, ligSetCount, Endian.big);
  pos += 2; // ligSetCount

  // LigatureSet offsets (relative to subtable)
  for (final int offset in ligSetOffsetsInSubtable) {
    v.setUint16(pos, offset, Endian.big);
    pos += 2;
  }

  // Coverage (Format 1, at subtableStart + coverageOffsetInSubtable)
  assert(pos == subtableStart + coverageOffsetInSubtable);
  v.setUint16(pos, 1, Endian.big);
  pos += 2; // coverageFormat = 1
  v.setUint16(pos, firstGlyphs.length, Endian.big);
  pos += 2;
  for (final int fg in firstGlyphs) {
    v.setUint16(pos, fg, Endian.big);
    pos += 2;
  }

  // LigatureSets
  for (int i = 0; i < firstGlyphs.length; i++) {
    final int fg = firstGlyphs[i];
    final List<(List<int>, int)> rules = ligatureSets[fg]!;
    assert(pos == subtableStart + ligSetOffsetsInSubtable[i]);

    // LigatureSet header: count + offsets
    v.setUint16(pos, rules.length, Endian.big);
    pos += 2;
    // offsets relative to ligSetStart
    int ligRecOffset = 2 + 2 * rules.length; // starts after header+offsets
    for (final (List<int>, int) rule in rules) {
      v.setUint16(pos, ligRecOffset, Endian.big);
      pos += 2;
      ligRecOffset += 4 + rule.$1.length * 2;
    }

    // Ligature records
    for (final (List<int>, int) rule in rules) {
      v.setUint16(pos, rule.$2, Endian.big);
      pos += 2; // ligGlyph
      v.setUint16(pos, rule.$1.length + 1, Endian.big);
      pos += 2; // componentCount (includes firstGlyph)
      for (final int c in rule.$1) {
        v.setUint16(pos, c, Endian.big);
        pos += 2;
      }
    }
  }

  return bytes;
}

void main() {
  // -------------------------------------------------------------------------
  // GSUB table parser tests
  // -------------------------------------------------------------------------
  group('parseGsub', () {
    test('parses header and returns GsubTable', () {
      final Uint8List bytes = _buildGsubTable(<int, List<(List<int>, int)>>{
        36: <(List<int>, int)>[
          (<int>[74], 500),
        ],
      });
      final BinaryReader reader = BinaryReader(bytes);
      final GsubTable? result = parseGsub(reader);
      expect(result, isNotNull);
    });

    test('collects liga lookup indices', () {
      final Uint8List bytes = _buildGsubTable(<int, List<(List<int>, int)>>{
        36: <(List<int>, int)>[
          (<int>[74], 500),
        ],
      });
      final BinaryReader reader = BinaryReader(bytes);
      final GsubTable result = parseGsub(reader)!;
      expect(result.ligaLookupIndices, equals(<int>[0]));
    });

    test('parses a 2-glyph ligature rule', () {
      final Uint8List bytes = _buildGsubTable(<int, List<(List<int>, int)>>{
        36: <(List<int>, int)>[
          (<int>[74], 500),
        ],
      });
      final BinaryReader reader = BinaryReader(bytes);
      final GsubTable result = parseGsub(reader)!;
      expect(result.lookups, hasLength(1));
      final List<LigatureRule> rules = result.lookups[0].ligatureSets[36]!;
      expect(rules, hasLength(1));
      expect(rules[0].components, equals(<int>[74]));
      expect(rules[0].ligGlyph, equals(500));
    });

    test('parses a 3-glyph ligature rule', () {
      final Uint8List bytes = _buildGsubTable(<int, List<(List<int>, int)>>{
        36: <(List<int>, int)>[
          (<int>[36, 74], 501),
        ], // ff + i
      });
      final BinaryReader reader = BinaryReader(bytes);
      final GsubTable result = parseGsub(reader)!;
      final List<LigatureRule> rules = result.lookups[0].ligatureSets[36]!;
      expect(rules[0].components, equals(<int>[36, 74]));
      expect(rules[0].ligGlyph, equals(501));
    });

    test('parses multiple first-glyph ligature sets', () {
      final Uint8List bytes = _buildGsubTable(<int, List<(List<int>, int)>>{
        36: <(List<int>, int)>[
          (<int>[74], 500),
        ], // f + i
        37: <(List<int>, int)>[
          (<int>[75], 502),
        ], // another pair
      });
      final BinaryReader reader = BinaryReader(bytes);
      final GsubTable result = parseGsub(reader)!;
      expect(result.lookups[0].ligatureSets, contains(36));
      expect(result.lookups[0].ligatureSets, contains(37));
    });

    test('returns both rules when two rules exist in a LigatureSet', () {
      final Uint8List bytes = _buildGsubTable(<int, List<(List<int>, int)>>{
        36: <(List<int>, int)>[
          (<int>[74], 500), // f + i -> fi
          (<int>[36, 74], 501), // f + f + i -> ffi
        ],
      });
      final BinaryReader reader = BinaryReader(bytes);
      final GsubTable result = parseGsub(reader)!;
      expect(result.lookups[0].ligatureSets[36], hasLength(2));
      expect(result.lookups[0].ligatureSets[36]![0].ligGlyph, equals(500));
      expect(result.lookups[0].ligatureSets[36]![1].ligGlyph, equals(501));
    });

    test(
      'does not throw an exception when parsing a LigatureSet with multiple rules',
      () {
        expect(() {
          final Uint8List bytes = _buildGsubTable(<int, List<(List<int>, int)>>{
            36: <(List<int>, int)>[
              (<int>[74], 500),
              (<int>[36, 74], 501),
            ],
          });
          parseGsub(BinaryReader(bytes));
        }, returnsNormally);
      },
    );

    test('Lookups other than Type 4 are skipped', () {
      final Uint8List bytes = _buildGsubTableWithNonType4Lookup();
      final BinaryReader reader = BinaryReader(bytes);
      final GsubTable result = parseGsub(reader)!;
      // liga indices exist but the lookup type is 1, so it gets skipped
      expect(result.lookups, isEmpty);
    });

    test(
      'ligaLookupIndices retains original LookupList index even when lookup is skipped',
      () {
        // LookupList index [0] is Type 1 (not Type 4), so it gets skipped in
        // lookups, but ligaLookupIndices must still reflect the raw index from
        // the GSUB FeatureTable — it is NOT an index into GsubTable.lookups.
        final Uint8List bytes = _buildGsubTableWithNonType4Lookup();
        final BinaryReader reader = BinaryReader(bytes);
        final GsubTable result = parseGsub(reader)!;
        expect(result.ligaLookupIndices, equals(<int>[0]));
        expect(result.lookups, isEmpty);
      },
    );

    test('subtableCount exceeding maxGsubSubtablesPerLookup throws '
        'FontParseException (L3)', () {
      // Identical layout to _buildGsubTableWithNonType4Lookup but with
      // lookupType=4 and subtableCount=65 (just over the 64-subtable cap).
      // The buffer ends immediately after the LookupTable header, with no
      // subtable-offset data — without the cap, the parser would attempt
      // to read 65 offsets and hit a RangeError deep in the loop instead
      // of rejecting the declared count up front.
      const int headerSize = 10;
      const int scriptListOffset = headerSize;
      const int featureListOffset = scriptListOffset + 2;
      const int featureTableOffset = featureListOffset + 8;
      const int lookupListOffset = featureTableOffset + 6;
      const int lookupTableOffset = lookupListOffset + 4;
      const int totalSize = lookupTableOffset + 8;

      final Uint8List bytes = Uint8List(totalSize);
      final ByteData v = ByteData.sublistView(bytes);

      v.setUint16(0, 1, Endian.big);
      v.setUint16(2, 0, Endian.big);
      v.setUint16(4, scriptListOffset, Endian.big);
      v.setUint16(6, featureListOffset, Endian.big);
      v.setUint16(8, lookupListOffset, Endian.big);

      v.setUint16(scriptListOffset, 0, Endian.big);

      v.setUint16(featureListOffset, 1, Endian.big);
      bytes[featureListOffset + 2] = 0x6c;
      bytes[featureListOffset + 3] = 0x69;
      bytes[featureListOffset + 4] = 0x67;
      bytes[featureListOffset + 5] = 0x61;
      v.setUint16(
        featureListOffset + 6,
        featureTableOffset - featureListOffset,
        Endian.big,
      );

      v.setUint16(featureTableOffset, 0, Endian.big);
      v.setUint16(featureTableOffset + 2, 1, Endian.big);
      v.setUint16(featureTableOffset + 4, 0, Endian.big);

      v.setUint16(lookupListOffset, 1, Endian.big);
      v.setUint16(
        lookupListOffset + 2,
        lookupTableOffset - lookupListOffset,
        Endian.big,
      );

      v.setUint16(lookupTableOffset, 4, Endian.big); // lookupType = 4
      v.setUint16(lookupTableOffset + 2, 0, Endian.big); // flag
      v.setUint16(
        lookupTableOffset + 4,
        ResourceLimits.maxGsubSubtablesPerLookup + 1,
        Endian.big,
      ); // subtableCount = 65

      expect(
        () => parseGsub(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });

    test(
      'throws FontParseException when tableOffset + 10 exceeds buffer length',
      () {
        // 9 bytes — one byte short of the 10-byte GSUB header minimum.
        final BinaryReader reader = BinaryReader(Uint8List(9));
        expect(() => parseGsub(reader), throwsA(isA<FontParseException>()));
      },
    );

    test('featureCount × lookupIndexCount exceeding maxGsubFeatureLookupRefs '
        'throws FontParseException (L4)', () {
      // 300 'liga' features, all sharing one FeatureTable that declares
      // 300 lookup-index entries. Cumulative refs = 300 × 300 = 90 000 >
      // maxGsubFeatureLookupRefs (65535). All features share the same
      // FeatureTable offset, so the binary stays small regardless of
      // featureCount — only the iteration cost scales.
      const int featureCount = 300;
      const int lookupIndexCount = 300;
      const int headerSize = 10;
      const int scriptListOffset = headerSize;
      const int featureListOffset = scriptListOffset + 2;
      const int featureListSize = 2 + featureCount * 6;
      const int featureTableOffset = featureListOffset + featureListSize;
      const int featureTableSize = 4 + lookupIndexCount * 2;
      const int lookupListOffset = featureTableOffset + featureTableSize;
      const int totalSize = lookupListOffset + 2;

      final Uint8List bytes = Uint8List(totalSize);
      final ByteData v = ByteData.sublistView(bytes);

      v.setUint16(0, 1, Endian.big);
      v.setUint16(2, 0, Endian.big);
      v.setUint16(4, scriptListOffset, Endian.big);
      v.setUint16(6, featureListOffset, Endian.big);
      v.setUint16(8, lookupListOffset, Endian.big);

      v.setUint16(scriptListOffset, 0, Endian.big); // ScriptList: 0 scripts

      v.setUint16(featureListOffset, featureCount, Endian.big);
      for (int i = 0; i < featureCount; i++) {
        final int recordOffset = featureListOffset + 2 + i * 6;
        bytes[recordOffset] = 0x6c; // 'l'
        bytes[recordOffset + 1] = 0x69; // 'i'
        bytes[recordOffset + 2] = 0x67; // 'g'
        bytes[recordOffset + 3] = 0x61; // 'a'
        v.setUint16(
          recordOffset + 4,
          featureTableOffset - featureListOffset,
          Endian.big,
        );
      }

      v.setUint16(featureTableOffset, 0, Endian.big); // featureParams
      v.setUint16(
        featureTableOffset + 2,
        lookupIndexCount,
        Endian.big,
      ); // lookupIndexCount
      // lookupIndex entries left as zero — only the iteration count matters.

      v.setUint16(lookupListOffset, 0, Endian.big); // lookupCount = 0

      expect(
        () => parseGsub(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });

    test('returns empty lookups when no liga feature present', () {
      // Build a GSUB table with no features (we can reuse _buildGsubTable but
      // manually create a table with 0 features).
      // Use the builder but check that a table with no matching feature
      // returns empty lookups. Simplest: just build one and verify structure.
      //
      // Since our builder always includes 'liga', we test via a hand-crafted
      // minimal GSUB with a non-liga feature tag.
      final Uint8List bytes = _buildGsubTableNoLiga();
      final BinaryReader reader = BinaryReader(bytes);
      final GsubTable result = parseGsub(reader)!;
      expect(result.ligaLookupIndices, isEmpty);
      expect(result.lookups, isEmpty);
    });
  });

  group('parseGsub – compCount validation', () {
    test('compCount = 0 throws FontParseException', () {
      // ligature with compCount=0 is a spec violation (no glyphs at all).
      // components list has compCount-1 entries, so for compCount=0 we pass
      // an empty component list but override compCount in the binary to 0.
      final Uint8List bytes = _buildGsubTableWithCompCount(0);
      final BinaryReader reader = BinaryReader(bytes);
      expect(() => parseGsub(reader), throwsA(isA<FontParseException>()));
    });

    test('compCount > maxLigatureComponentCount throws FontParseException', () {
      const int overLimit = ResourceLimits.maxLigatureComponentCount + 1;
      final Uint8List bytes = _buildGsubTableWithCompCount(overLimit);
      final BinaryReader reader = BinaryReader(bytes);
      expect(() => parseGsub(reader), throwsA(isA<FontParseException>()));
    });

    test('compCount = maxLigatureComponentCount parses successfully', () {
      const int atLimit = ResourceLimits.maxLigatureComponentCount;
      final Uint8List bytes = _buildGsubTableWithCompCount(atLimit);
      final BinaryReader reader = BinaryReader(bytes);
      expect(() => parseGsub(reader), returnsNormally);
    });

    test('compCount = 1 (first glyph only) parses successfully', () {
      final Uint8List bytes = _buildGsubTableWithCompCount(1);
      final BinaryReader reader = BinaryReader(bytes);
      expect(() => parseGsub(reader), returnsNormally);
    });
  });

  group('parseGsub – Format 2 Coverage (_glyphAtCoverageIndex Format 2 path)', () {
    test('parses ligature sets correctly when coverage uses Format 2', () {
      final Uint8List bytes = _buildGsubTableWithFormat2Coverage();
      final GsubTable result = parseGsub(BinaryReader(bytes))!;
      expect(result.lookups, hasLength(1));
      final Map<int, List<LigatureRule>> sets = result.lookups[0].ligatureSets;
      expect(sets, contains(36));
      expect(sets, contains(37));
    });

    test(
      'targetIndex in range: correct glyph ID resolved for ls=0 (firstGlyph=36)',
      () {
        final Uint8List bytes = _buildGsubTableWithFormat2Coverage();
        final GsubTable result = parseGsub(BinaryReader(bytes))!;
        final List<LigatureRule> rules = result.lookups[0].ligatureSets[36]!;
        expect(rules, hasLength(1));
        expect(rules[0].components, equals(<int>[74]));
        expect(rules[0].ligGlyph, equals(500));
      },
    );

    test(
      'targetIndex in range: correct glyph ID resolved for ls=1 (firstGlyph=37)',
      () {
        final Uint8List bytes = _buildGsubTableWithFormat2Coverage();
        final GsubTable result = parseGsub(BinaryReader(bytes))!;
        final List<LigatureRule> rules = result.lookups[0].ligatureSets[37]!;
        expect(rules, hasLength(1));
        expect(rules[0].components, equals(<int>[75]));
        expect(rules[0].ligGlyph, equals(501));
      },
    );

    test(
      'targetIndex out of range: ls=2 is skipped (ligatureSets has exactly 2 entries)',
      () {
        // Coverage range (36,37,0) has rangeSize=2; ls=2 → targetIndex=2 → -1 → skipped.
        final Uint8List bytes = _buildGsubTableWithFormat2Coverage();
        final GsubTable result = parseGsub(BinaryReader(bytes))!;
        expect(result.lookups[0].ligatureSets, hasLength(2));
        expect(result.lookups[0].ligatureSets, isNot(contains(-1)));
      },
    );

    test(
      'multiple ranges: ls=1 resolved via 2nd range record (firstGlyph=37)',
      () {
        // ls=0: range0 hits → glyph=36; ls=1: range0 misses, range1 hits → glyph=37.
        final Uint8List bytes = _buildGsubTableWithFormat2MultiRanges();
        final GsubTable result = parseGsub(BinaryReader(bytes))!;
        expect(result.lookups[0].ligatureSets, contains(36));
        expect(result.lookups[0].ligatureSets, contains(37));
        expect(result.lookups[0].ligatureSets[37]![0].ligGlyph, equals(501));
      },
    );

    test('unknown coverage format: all ligature sets skipped (returns -1)', () {
      // Coverage format=3 → _glyphAtCoverageIndex returns -1 for every ls → empty sets.
      final Uint8List bytes = _buildGsubTableWithUnknownCoverageFormat();
      final GsubTable result = parseGsub(BinaryReader(bytes))!;
      expect(result.lookups[0].ligatureSets, isEmpty);
    });

    test('ligSetCount × rangeCount scan cost exceeds maxGsubCoverageScanSteps '
        'throws FontParseException (M3)', () {
      // ligSetCount=1001 LigatureSets (each with ligCount=0, so the
      // existing maxLigaRules rule counter never increments) sharing one
      // Coverage Format 2 table with rangeCount=1000. Every range's
      // startCoverageIndex is set far outside [0, ligSetCount) so every
      // _glyphAtCoverageIndex call scans all 1000 ranges without a match.
      // Total scan cost = 1001 × 1000 ≈ 1.001M > maxGsubCoverageScanSteps
      // (1,000,000). Without the cumulative guard this silently completes
      // with an empty ligatureSets map instead of throwing.
      const int ligSetCount = 1001;
      const int rangeCount = 1000;
      final Uint8List bytes = _buildGsubTableWithManyEmptyLigSets(
        ligSetCount: ligSetCount,
        rangeCount: rangeCount,
      );
      expect(
        () => parseGsub(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });

    test('subtableCount × ligSetCount exceeding maxGsubLigSetVisits throws '
        'FontParseException (independent of coverage cost)', () {
      // 64 subtables (the maxGsubSubtablesPerLookup cap) all sharing the same
      // physical Ligature Substitution subtable data. Coverage is Format 1
      // with glyphCount=0, so _glyphAtCoverageIndex returns -1 in O(1) for
      // every `ls` without ever touching totalRules or coverageScanSteps —
      // isolating the LigatureSet-visit count itself as the only cost driver.
      // ligSetCount=15626 per subtable × 64 subtables = 1,000,064 total
      // LigatureSet visits > maxGsubLigSetVisits (1,000,000). All 15626
      // ligSetOffsets point at one shared dummy LigSet (ligCount=0), so the
      // binary stays ~31 KB regardless of the declared ligSetCount — without
      // a cumulative guard here, a small font can force hundreds of billions
      // of LigatureSet visits by also scaling up the number of distinct
      // `liga` lookup indices (bounded separately by
      // maxGsubFeatureLookupRefs).
      final Uint8List bytes = _buildGsubTableWithSharedLigSetBomb(
        subtableCount: ResourceLimits.maxGsubSubtablesPerLookup,
        ligSetCount: 15626,
      );
      expect(
        () => parseGsub(BinaryReader(bytes)),
        throwsA(isA<FontParseException>()),
      );
    });

    test(
      'Format 1 coverage: out-of-bounds targetIndex returns -1 and skips set',
      () {
        // Coverage Format 1 has 1 glyph (glyph 36); ligSetCount=2.
        // ls=0: targetIndex=0 < count=1 → firstGlyph=36 (in bounds).
        // ls=1: targetIndex=1 >= count=1 → -1 (out of bounds, line 268) → skipped.
        final Uint8List bytes = _buildGsubTableFormat1OutOfRange();
        final GsubTable result = parseGsub(BinaryReader(bytes))!;
        expect(result.lookups[0].ligatureSets, hasLength(1));
        expect(result.lookups[0].ligatureSets, contains(36));
      },
    );
  });

  group('parseGsub – multiple subtables accumulate rules for the same firstGlyph', () {
    // Build a GSUB table with ONE lookup that has TWO subtables, both covering
    // firstGlyph=5. Subtable 1 contributes rule (components=[6], ligGlyph=10);
    // subtable 2 contributes rule (components=[7], ligGlyph=11).
    // After parsing, ligatureSets[5] must contain both rules.
    //
    // This test guards against the ifAbsent: () => rules (shared-reference) bug:
    // if ifAbsent stores the live `rules` list and a later subtable mutates it
    // via ..addAll, the accumulated result must still be correct.

    Uint8List _buildGsubTwoSubtablesSameKey() {
      // Layout (all offsets absolute from buffer start):
      //   0: GSUB header (10)
      //  10: ScriptList (2) — count=0
      //  12: FeatureList (8) — 'liga'→featureTable
      //  20: FeatureTable (6) — lookupIndex=0
      //  26: LookupList (6) — count=1, offset→LookupTable
      //  32: LookupTable (10) — type=4, flag=0, subtableCount=2, off1, off2
      //  42: Subtable1 (24) — covers firstGlyph=5, rule: [6]→10
      //  66: Subtable2 (24) — covers firstGlyph=5, rule: [7]→11
      // Total: 90 bytes

      const int totalSize = 90;
      final Uint8List bytes = Uint8List(totalSize);
      final ByteData v = ByteData.sublistView(bytes);

      // GSUB header
      v.setUint16(0, 1, Endian.big); // majorVersion
      v.setUint16(2, 0, Endian.big); // minorVersion
      v.setUint16(4, 10, Endian.big); // scriptListOffset
      v.setUint16(6, 12, Endian.big); // featureListOffset
      v.setUint16(8, 26, Endian.big); // lookupListOffset

      // ScriptList: 0 scripts
      v.setUint16(10, 0, Endian.big);

      // FeatureList: 1 'liga' feature
      v.setUint16(12, 1, Endian.big); // featureCount
      bytes[14] = 0x6c;
      bytes[15] = 0x69;
      bytes[16] = 0x67;
      bytes[17] = 0x61; // 'liga'
      v.setUint16(
        18,
        20 - 12,
        Endian.big,
      ); // featureOffset relative to featureList

      // FeatureTable
      v.setUint16(20, 0, Endian.big); // featureParams
      v.setUint16(22, 1, Endian.big); // lookupIndexCount
      v.setUint16(24, 0, Endian.big); // lookupIndex=0

      // LookupList
      v.setUint16(26, 1, Endian.big); // count
      v.setUint16(28, 32 - 26, Endian.big); // offset to LookupTable

      // LookupTable: type=4, flag=0, subtableCount=2
      v.setUint16(32, 4, Endian.big); // type
      v.setUint16(34, 0, Endian.big); // flag
      v.setUint16(36, 2, Endian.big); // subtableCount
      v.setUint16(
        38,
        42 - 32,
        Endian.big,
      ); // offset to Subtable1 (relative to lookup)
      v.setUint16(40, 66 - 32, Endian.big); // offset to Subtable2

      // Helper: write a 24-byte ligature subtable at [base] covering firstGlyph=[glyph]
      // with one rule: (components=[comp], ligGlyph=[lig]).
      // Layout within subtable:
      //   0: substFormat=1 (2)
      //   2: coverageOffset=8 (2)   → coverage at base+8
      //   4: ligSetCount=1 (2)
      //   6: ligSetOffset=14 (2)    → ligSet at base+14
      //   8: coverage: fmt=1,cnt=1,[glyph] (6)
      //  14: ligSet: cnt=1, off=4 (4) + record: ligGlyph,compCount=2,comp (6) → 10
      void writeSubtable(int base, int glyph, int comp, int lig) {
        v.setUint16(base, 1, Endian.big); // substFormat
        v.setUint16(base + 2, 8, Endian.big); // coverageOffset (relative)
        v.setUint16(base + 4, 1, Endian.big); // ligSetCount
        v.setUint16(base + 6, 14, Endian.big); // ligSetOffset (relative)
        // Coverage Format 1
        v.setUint16(base + 8, 1, Endian.big);
        v.setUint16(base + 10, 1, Endian.big);
        v.setUint16(base + 12, glyph, Endian.big);
        // LigatureSet
        v.setUint16(base + 14, 1, Endian.big); // ligCount
        v.setUint16(
          base + 16,
          4,
          Endian.big,
        ); // offset to LigRecord (relative to ligSet)
        // LigRecord at base+18
        v.setUint16(base + 18, lig, Endian.big); // ligGlyph
        v.setUint16(base + 20, 2, Endian.big); // compCount (incl. first glyph)
        v.setUint16(base + 22, comp, Endian.big); // component[0]
      }

      writeSubtable(42, 5, 6, 10); // firstGlyph=5, comp=[6], lig=10
      writeSubtable(66, 5, 7, 11); // firstGlyph=5, comp=[7], lig=11

      return bytes;
    }

    test(
      'both rules from two subtables are accumulated in ligatureSets[5]',
      () {
        final Uint8List bytes = _buildGsubTwoSubtablesSameKey();
        final GsubTable result = parseGsub(BinaryReader(bytes))!;
        expect(result.lookups, hasLength(1));
        final List<LigatureRule>? rules = result.lookups[0].ligatureSets[5];
        expect(rules, isNotNull);
        expect(rules, hasLength(2));
        expect(
          rules!.map((LigatureRule r) => r.ligGlyph),
          containsAll(<int>[10, 11]),
        );
        expect(
          rules.map((LigatureRule r) => r.components.first),
          containsAll(<int>[6, 7]),
        );
      },
    );
  });
}

/// Builds a GSUB table with [subtableCount] identical subtable offsets in a
/// single Lookup, each pointing at ONE shared Ligature Substitution Format 1
/// subtable with [ligSetCount] LigatureSet offsets, all pointing at ONE
/// shared dummy LigatureSet (ligCount=0). Coverage is Format 1 with
/// glyphCount=0, so every `_glyphAtCoverageIndex` call is O(1) and returns -1
/// without scanning anything.
///
/// Because every offset within a repeated array can point at the same
/// physical bytes, the resulting binary is small regardless of how large
/// [subtableCount] × [ligSetCount] is — only the declared counts drive the
/// parser's iteration cost.
Uint8List _buildGsubTableWithSharedLigSetBomb({
  required int subtableCount,
  required int ligSetCount,
}) {
  const int headerSize = 10;
  const int scriptListSize = 2;
  const int featureListSize = 8;
  const int featureTableSize = 6;
  const int lookupListSize = 4;
  final int lookupTableSize = 6 + subtableCount * 2;

  const int scriptListOffset = headerSize;
  const int featureListOffset = scriptListOffset + scriptListSize;
  const int featureTableOffset = featureListOffset + featureListSize;
  const int lookupListOffset = featureTableOffset + featureTableSize;
  const int lookupTableOffset = lookupListOffset + lookupListSize;
  final int subtableOffset = lookupTableOffset + lookupTableSize;

  // Shared subtable layout (relative to subtableOffset):
  //   header: substFormat(2) + coverageOffset(2) + ligSetCount(2) = 6
  //   + ligSetOffsets: ligSetCount * 2 (all identical values)
  //   + Coverage Format 1: format(2) + glyphCount(2) = 4 (glyphCount=0)
  //   + shared dummy LigSet: ligCount(2) = 2
  const int subtableHeaderSize = 6;
  final int ligSetOffsetsSize = ligSetCount * 2;
  final int coverageOffsetInSubtable = subtableHeaderSize + ligSetOffsetsSize;
  const int coverageSize = 4;
  final int dummyLigSetOffsetInSubtable =
      coverageOffsetInSubtable + coverageSize;
  final int subtableSize = dummyLigSetOffsetInSubtable + 2;
  final int totalSize = subtableOffset + subtableSize;

  final Uint8List bytes = Uint8List(totalSize);
  final ByteData v = ByteData.sublistView(bytes);

  v.setUint16(0, 1, Endian.big); // majorVersion
  v.setUint16(2, 0, Endian.big); // minorVersion
  v.setUint16(4, scriptListOffset, Endian.big);
  v.setUint16(6, featureListOffset, Endian.big);
  v.setUint16(8, lookupListOffset, Endian.big);

  v.setUint16(scriptListOffset, 0, Endian.big); // ScriptList: 0 scripts

  v.setUint16(featureListOffset, 1, Endian.big); // featureCount = 1
  bytes[featureListOffset + 2] = 0x6c; // 'l'
  bytes[featureListOffset + 3] = 0x69; // 'i'
  bytes[featureListOffset + 4] = 0x67; // 'g'
  bytes[featureListOffset + 5] = 0x61; // 'a'
  v.setUint16(
    featureListOffset + 6,
    featureTableOffset - featureListOffset,
    Endian.big,
  );

  v.setUint16(featureTableOffset, 0, Endian.big); // featureParams
  v.setUint16(featureTableOffset + 2, 1, Endian.big); // lookupIndexCount
  v.setUint16(featureTableOffset + 4, 0, Endian.big); // lookupIndex = 0

  v.setUint16(lookupListOffset, 1, Endian.big); // lookupCount
  v.setUint16(
    lookupListOffset + 2,
    lookupTableOffset - lookupListOffset,
    Endian.big,
  );

  v.setUint16(lookupTableOffset, 4, Endian.big); // lookupType = 4
  v.setUint16(lookupTableOffset + 2, 0, Endian.big); // lookupFlag
  v.setUint16(lookupTableOffset + 4, subtableCount, Endian.big);
  final int sharedSubtableRelOffset = subtableOffset - lookupTableOffset;
  for (int s = 0; s < subtableCount; s++) {
    v.setUint16(
      lookupTableOffset + 6 + s * 2,
      sharedSubtableRelOffset,
      Endian.big,
    );
  }

  // Shared subtable header
  v.setUint16(subtableOffset, 1, Endian.big); // substFormat
  v.setUint16(subtableOffset + 2, coverageOffsetInSubtable, Endian.big);
  v.setUint16(subtableOffset + 4, ligSetCount, Endian.big);
  for (int i = 0; i < ligSetCount; i++) {
    v.setUint16(
      subtableOffset + subtableHeaderSize + i * 2,
      dummyLigSetOffsetInSubtable,
      Endian.big,
    );
  }

  // Coverage Format 1, glyphCount = 0 (every lookup returns -1 immediately)
  final int covPos = subtableOffset + coverageOffsetInSubtable;
  v.setUint16(covPos, 1, Endian.big); // format = 1
  v.setUint16(covPos + 2, 0, Endian.big); // glyphCount = 0

  // Shared dummy LigatureSet: ligCount = 0 (never reached; -1 skips it)
  v.setUint16(subtableOffset + dummyLigSetOffsetInSubtable, 0, Endian.big);

  return bytes;
}

/// Builds a GSUB Ligature Substitution table with a Format 2 Coverage subtable.
///
/// Coverage: 1 range (startGlyph=36, endGlyph=37, startCoverageIndex=0), rangeSize=2.
/// Subtable has ligSetCount=3:
///   ls=0 (targetIndex=0 → in range → firstGlyph=36): rule [74] → 500
///   ls=1 (targetIndex=1 → in range → firstGlyph=37): rule [75] → 501
///   ls=2 (targetIndex=2 → out of range → firstGlyph=-1): skipped
Uint8List _buildGsubTableWithFormat2Coverage() {
  const int totalSize = 82;
  final Uint8List bytes = Uint8List(totalSize);
  final ByteData v = ByteData.sublistView(bytes);

  // GSUB header (0-9)
  v.setUint16(0, 1, Endian.big); // majorVersion
  v.setUint16(2, 0, Endian.big); // minorVersion
  v.setUint16(4, 10, Endian.big); // scriptListOffset
  v.setUint16(6, 12, Endian.big); // featureListOffset
  v.setUint16(8, 26, Endian.big); // lookupListOffset

  // ScriptList (10-11): 0 scripts
  v.setUint16(10, 0, Endian.big);

  // FeatureList (12-19): 1 'liga' feature
  v.setUint16(12, 1, Endian.big);
  bytes[14] = 0x6c;
  bytes[15] = 0x69;
  bytes[16] = 0x67;
  bytes[17] = 0x61; // 'liga'
  v.setUint16(18, 20 - 12, Endian.big); // featureOffset relative to featureList

  // FeatureTable (20-25)
  v.setUint16(20, 0, Endian.big); // featureParams
  v.setUint16(22, 1, Endian.big); // lookupIndexCount
  v.setUint16(24, 0, Endian.big); // lookupIndex = 0

  // LookupList (26-29)
  v.setUint16(26, 1, Endian.big); // lookupCount
  v.setUint16(28, 30 - 26, Endian.big); // offset to LookupTable

  // LookupTable (30-37)
  v.setUint16(30, 4, Endian.big); // lookupType = 4
  v.setUint16(32, 0, Endian.big); // lookupFlag
  v.setUint16(34, 1, Endian.big); // subtableCount
  v.setUint16(36, 38 - 30, Endian.big); // offset to subtable

  // Subtable (38-81):
  //   header+offsets [38-49], Coverage [50-59],
  //   LigSet0 [60-69], LigSet1 [70-79], LigSet2 dummy [80-81]
  v.setUint16(38, 1, Endian.big); // substFormat
  v.setUint16(
    40,
    50 - 38,
    Endian.big,
  ); // coverageOffset relative to subtable = 12
  v.setUint16(42, 3, Endian.big); // ligSetCount = 3
  v.setUint16(44, 60 - 38, Endian.big); // ligSetOffset[0] = 22
  v.setUint16(46, 70 - 38, Endian.big); // ligSetOffset[1] = 32
  v.setUint16(48, 80 - 38, Endian.big); // ligSetOffset[2] = 42 (dummy)

  // Coverage Format 2 (50-59)
  v.setUint16(50, 2, Endian.big); // format = 2
  v.setUint16(52, 1, Endian.big); // rangeCount = 1
  v.setUint16(54, 36, Endian.big); // startGlyph = 36
  v.setUint16(56, 37, Endian.big); // endGlyph = 37
  v.setUint16(58, 0, Endian.big); // startCoverageIndex = 0

  // LigatureSet 0 (60-69): firstGlyph=36, rule [74]→500
  v.setUint16(60, 1, Endian.big); // ligCount
  v.setUint16(62, 4, Endian.big); // offset to LigRecord (relative to LigSet)
  v.setUint16(64, 500, Endian.big); // ligGlyph
  v.setUint16(66, 2, Endian.big); // compCount
  v.setUint16(68, 74, Endian.big); // component[0]

  // LigatureSet 1 (70-79): firstGlyph=37, rule [75]→501
  v.setUint16(70, 1, Endian.big);
  v.setUint16(72, 4, Endian.big);
  v.setUint16(74, 501, Endian.big);
  v.setUint16(76, 2, Endian.big);
  v.setUint16(78, 75, Endian.big);

  // LigatureSet 2 dummy (80-81): out-of-range, skipped after firstGlyph=-1
  v.setUint16(80, 0, Endian.big); // ligCount = 0

  return bytes;
}

/// Builds a GSUB Ligature Substitution table with Format 2 Coverage, 2 ranges.
///
/// Range 0: (startGlyph=36, endGlyph=36, startCovIdx=0), covers index 0 → glyph 36
/// Range 1: (startGlyph=37, endGlyph=37, startCovIdx=1), covers index 1 → glyph 37
/// Tests that _glyphAtCoverageIndex loops through multiple range records.
Uint8List _buildGsubTableWithFormat2MultiRanges() {
  // Subtable layout (base=38):
  //   header+offsets: 6+4=10 bytes [38-47]
  //   Coverage Format 2 (2 ranges): 4+12=16 bytes [48-63]
  //   LigSet0: 10 bytes [64-73]
  //   LigSet1: 10 bytes [74-83]
  const int totalSize = 84;
  final Uint8List bytes = Uint8List(totalSize);
  final ByteData v = ByteData.sublistView(bytes);

  // GSUB header
  v.setUint16(0, 1, Endian.big);
  v.setUint16(2, 0, Endian.big);
  v.setUint16(4, 10, Endian.big);
  v.setUint16(6, 12, Endian.big);
  v.setUint16(8, 26, Endian.big);

  v.setUint16(10, 0, Endian.big); // ScriptList

  // FeatureList
  v.setUint16(12, 1, Endian.big);
  bytes[14] = 0x6c;
  bytes[15] = 0x69;
  bytes[16] = 0x67;
  bytes[17] = 0x61;
  v.setUint16(18, 20 - 12, Endian.big);

  // FeatureTable
  v.setUint16(20, 0, Endian.big);
  v.setUint16(22, 1, Endian.big);
  v.setUint16(24, 0, Endian.big);

  // LookupList
  v.setUint16(26, 1, Endian.big);
  v.setUint16(28, 30 - 26, Endian.big);

  // LookupTable
  v.setUint16(30, 4, Endian.big);
  v.setUint16(32, 0, Endian.big);
  v.setUint16(34, 1, Endian.big);
  v.setUint16(36, 38 - 30, Endian.big);

  // Subtable header+offsets [38-47]
  v.setUint16(38, 1, Endian.big); // substFormat
  v.setUint16(40, 48 - 38, Endian.big); // coverageOffset = 10
  v.setUint16(42, 2, Endian.big); // ligSetCount = 2
  v.setUint16(44, 64 - 38, Endian.big); // ligSetOffset[0] = 26
  v.setUint16(46, 74 - 38, Endian.big); // ligSetOffset[1] = 36

  // Coverage Format 2 with 2 ranges [48-63]
  v.setUint16(48, 2, Endian.big); // format = 2
  v.setUint16(50, 2, Endian.big); // rangeCount = 2
  // Range 0: glyph 36 only, startCovIdx=0
  v.setUint16(52, 36, Endian.big);
  v.setUint16(54, 36, Endian.big);
  v.setUint16(56, 0, Endian.big);
  // Range 1: glyph 37 only, startCovIdx=1
  v.setUint16(58, 37, Endian.big);
  v.setUint16(60, 37, Endian.big);
  v.setUint16(62, 1, Endian.big);

  // LigatureSet 0 [64-73]: firstGlyph=36
  v.setUint16(64, 1, Endian.big);
  v.setUint16(66, 4, Endian.big);
  v.setUint16(68, 500, Endian.big);
  v.setUint16(70, 2, Endian.big);
  v.setUint16(72, 74, Endian.big);

  // LigatureSet 1 [74-83]: firstGlyph=37
  v.setUint16(74, 1, Endian.big);
  v.setUint16(76, 4, Endian.big);
  v.setUint16(78, 501, Endian.big);
  v.setUint16(80, 2, Endian.big);
  v.setUint16(82, 75, Endian.big);

  return bytes;
}

/// Builds a GSUB Ligature Substitution table with [ligSetCount] empty
/// LigatureSets (ligCount=0) and a Coverage Format 2 table with [rangeCount]
/// ranges, none of which ever match any `ls` value in [0, ligSetCount).
///
/// Forces every `_glyphAtCoverageIndex` call during parsing to scan all
/// [rangeCount] ranges without finding a match — the worst case for the
/// O(ligSetCount × rangeCount) cost described in the M3 finding.
Uint8List _buildGsubTableWithManyEmptyLigSets({
  required int ligSetCount,
  required int rangeCount,
}) {
  const int headerSize = 10;
  const int scriptListSize = 2;
  const int featureListSize = 8;
  const int featureTableSize = 6;
  const int lookupListSize = 4;
  const int lookupTableSize = 8;

  const int scriptListOffset = headerSize;
  const int featureListOffset = scriptListOffset + scriptListSize;
  const int featureTableOffset = featureListOffset + featureListSize;
  const int lookupListOffset = featureTableOffset + featureTableSize;
  const int lookupTableOffset = lookupListOffset + lookupListSize;
  const int subtableOffset = lookupTableOffset + lookupTableSize;

  // Subtable layout (relative to subtableOffset):
  //   header: substFormat(2) + coverageOffset(2) + ligSetCount(2) = 6
  //   + ligSetOffsets: ligSetCount * 2
  //   + Coverage Format 2: 4 + rangeCount * 6
  //   + LigSets: ligSetCount * 2 (each just ligCount=0)
  const int subtableHeaderSize = 6;
  final int ligSetOffsetsSize = ligSetCount * 2;
  final int coverageOffsetInSubtable = subtableHeaderSize + ligSetOffsetsSize;
  final int coverageSize = 4 + rangeCount * 6;
  final int ligSetsOffsetInSubtable = coverageOffsetInSubtable + coverageSize;
  final int subtableSize = ligSetsOffsetInSubtable + ligSetCount * 2;
  final int totalSize = subtableOffset + subtableSize;

  final Uint8List bytes = Uint8List(totalSize);
  final ByteData v = ByteData.sublistView(bytes);

  v.setUint16(0, 1, Endian.big); // majorVersion
  v.setUint16(2, 0, Endian.big); // minorVersion
  v.setUint16(4, scriptListOffset, Endian.big);
  v.setUint16(6, featureListOffset, Endian.big);
  v.setUint16(8, lookupListOffset, Endian.big);

  v.setUint16(scriptListOffset, 0, Endian.big); // ScriptList: 0 scripts

  v.setUint16(featureListOffset, 1, Endian.big); // featureCount = 1
  bytes[featureListOffset + 2] = 0x6c; // 'l'
  bytes[featureListOffset + 3] = 0x69; // 'i'
  bytes[featureListOffset + 4] = 0x67; // 'g'
  bytes[featureListOffset + 5] = 0x61; // 'a'
  v.setUint16(
    featureListOffset + 6,
    featureTableOffset - featureListOffset,
    Endian.big,
  );

  v.setUint16(featureTableOffset, 0, Endian.big); // featureParams
  v.setUint16(featureTableOffset + 2, 1, Endian.big); // lookupIndexCount
  v.setUint16(featureTableOffset + 4, 0, Endian.big); // lookupIndex = 0

  v.setUint16(lookupListOffset, 1, Endian.big); // lookupCount
  v.setUint16(
    lookupListOffset + 2,
    lookupTableOffset - lookupListOffset,
    Endian.big,
  );

  v.setUint16(lookupTableOffset, 4, Endian.big); // lookupType = 4
  v.setUint16(lookupTableOffset + 2, 0, Endian.big); // lookupFlag
  v.setUint16(lookupTableOffset + 4, 1, Endian.big); // subtableCount
  v.setUint16(
    lookupTableOffset + 6,
    subtableOffset - lookupTableOffset,
    Endian.big,
  );

  // Subtable header
  v.setUint16(subtableOffset, 1, Endian.big); // substFormat
  v.setUint16(
    subtableOffset + 2,
    coverageOffsetInSubtable,
    Endian.big,
  ); // coverageOffset (relative)
  v.setUint16(subtableOffset + 4, ligSetCount, Endian.big); // ligSetCount

  for (int i = 0; i < ligSetCount; i++) {
    v.setUint16(
      subtableOffset + subtableHeaderSize + i * 2,
      ligSetsOffsetInSubtable + i * 2,
      Endian.big,
    );
  }

  // Coverage Format 2: rangeCount ranges, all with startCoverageIndex far
  // outside [0, ligSetCount) so no `ls` value ever matches.
  final int covPos = subtableOffset + coverageOffsetInSubtable;
  v.setUint16(covPos, 2, Endian.big); // format = 2
  v.setUint16(covPos + 2, rangeCount, Endian.big); // rangeCount
  for (int i = 0; i < rangeCount; i++) {
    final int entryOffset = covPos + 4 + i * 6;
    v.setUint16(entryOffset, 1, Endian.big); // startGlyph (unused)
    v.setUint16(entryOffset + 2, 1, Endian.big); // endGlyph (unused)
    v.setUint16(entryOffset + 4, 1000000 % 65536, Endian.big);
  }

  // LigSets: each just ligCount = 0
  for (int i = 0; i < ligSetCount; i++) {
    v.setUint16(
      subtableOffset + ligSetsOffsetInSubtable + i * 2,
      0,
      Endian.big,
    );
  }

  return bytes;
}

/// Builds a GSUB Ligature Substitution table where the Coverage table uses an
/// unknown format (3), so _glyphAtCoverageIndex returns -1 for all LigatureSets.
Uint8List _buildGsubTableWithUnknownCoverageFormat() {
  // Identical to _buildGsubTableWithFormat2Coverage but coverage format = 3.
  final Uint8List bytes = _buildGsubTableWithFormat2Coverage();
  // Override coverage format byte at offset 50 from 2 → 3
  ByteData.sublistView(bytes).setUint16(50, 3, Endian.big);
  return bytes;
}

/// Builds a GSUB table with Format 1 Coverage where ligSetCount=2 but glyphCount=1.
///
/// Coverage Format 1: [36] (glyphCount=1).
/// ligSetCount=2: ls=0 (targetIndex=0 < 1 → glyph=36), ls=1 (targetIndex=1 >= 1 → -1).
/// This tests the `return -1` at line 268 (_glyphAtCoverageIndex Format 1 out-of-bounds).
Uint8List _buildGsubTableFormat1OutOfRange() {
  // Layout (same as _buildGsubTableWithFormat2Coverage but smaller, format 1, 2 ligSets):
  //   GSUB header:      10 [0-9]
  //   ScriptList:        2 [10-11]
  //   FeatureList:       8 [12-19]
  //   FeatureTable:      6 [20-25]
  //   LookupList:        4 [26-29]
  //   LookupTable:       8 [30-37]
  //   Subtable at 38:
  //     header+offsets: 6 + 2*2 = 10  [38-47]
  //     Coverage Fmt1:  4 + 1*2 = 6   [48-53]
  //     LigSet0:        2+2+2+2+2=10  [54-63]
  //     LigSet1 dummy:  2             [64-65]
  // Total: 66 bytes
  const int totalSize = 66;
  final Uint8List bytes = Uint8List(totalSize);
  final ByteData v = ByteData.sublistView(bytes);

  v.setUint16(0, 1, Endian.big);
  v.setUint16(2, 0, Endian.big);
  v.setUint16(4, 10, Endian.big);
  v.setUint16(6, 12, Endian.big);
  v.setUint16(8, 26, Endian.big);
  v.setUint16(10, 0, Endian.big);
  v.setUint16(12, 1, Endian.big);
  bytes[14] = 0x6c;
  bytes[15] = 0x69;
  bytes[16] = 0x67;
  bytes[17] = 0x61;
  v.setUint16(18, 20 - 12, Endian.big);
  v.setUint16(20, 0, Endian.big);
  v.setUint16(22, 1, Endian.big);
  v.setUint16(24, 0, Endian.big);
  v.setUint16(26, 1, Endian.big);
  v.setUint16(28, 30 - 26, Endian.big);
  v.setUint16(30, 4, Endian.big);
  v.setUint16(32, 0, Endian.big);
  v.setUint16(34, 1, Endian.big);
  v.setUint16(36, 38 - 30, Endian.big);

  // Subtable header + offsets
  v.setUint16(38, 1, Endian.big); // substFormat
  v.setUint16(40, 48 - 38, Endian.big); // coverageOffset = 10
  v.setUint16(42, 2, Endian.big); // ligSetCount = 2 (> glyphCount=1)
  v.setUint16(44, 54 - 38, Endian.big); // ligSetOffset[0] = 16
  v.setUint16(46, 64 - 38, Endian.big); // ligSetOffset[1] = 26 (dummy)

  // Coverage Format 1: [36] (glyphCount=1)
  v.setUint16(48, 1, Endian.big); // format = 1
  v.setUint16(50, 1, Endian.big); // glyphCount = 1
  v.setUint16(52, 36, Endian.big); // glyphId[0] = 36

  // LigatureSet 0 (54-63): firstGlyph=36, rule [74]→500
  v.setUint16(54, 1, Endian.big);
  v.setUint16(56, 4, Endian.big);
  v.setUint16(58, 500, Endian.big);
  v.setUint16(60, 2, Endian.big);
  v.setUint16(62, 74, Endian.big);

  // LigatureSet 1 dummy (64-65): will never be used (firstGlyph=-1)
  v.setUint16(64, 0, Endian.big);

  return bytes;
}

/// Builds a GSUB table with one feature tagged 'calt' (not 'liga'), so
/// ligaLookupIndices should be empty.
Uint8List _buildGsubTableNoLiga() {
  // GSUB header(10) + ScriptList(2) + FeatureList(8) + FeatureTable(6)
  // + LookupList(2) = 28 bytes total
  const int headerSize = 10;
  const int scriptListOffset = headerSize;
  const int featureListOffset = scriptListOffset + 2;
  const int featureTableOffset = featureListOffset + 8;
  const int lookupListOffset = featureTableOffset + 6;
  const int totalSize = lookupListOffset + 2;

  final Uint8List bytes = Uint8List(totalSize);
  final ByteData v = ByteData.sublistView(bytes);

  // Header
  v.setUint16(0, 1, Endian.big); // majorVersion
  v.setUint16(2, 0, Endian.big); // minorVersion
  v.setUint16(4, scriptListOffset, Endian.big);
  v.setUint16(6, featureListOffset, Endian.big);
  v.setUint16(8, lookupListOffset, Endian.big);

  // ScriptList: 0 scripts
  v.setUint16(scriptListOffset, 0, Endian.big);

  // FeatureList: 1 feature 'calt'
  v.setUint16(featureListOffset, 1, Endian.big); // count
  bytes[featureListOffset + 2] = 0x63; // 'c'
  bytes[featureListOffset + 3] = 0x61; // 'a'
  bytes[featureListOffset + 4] = 0x6c; // 'l'
  bytes[featureListOffset + 5] = 0x74; // 't'
  v.setUint16(
    featureListOffset + 6,
    featureTableOffset - featureListOffset,
    Endian.big,
  );

  // FeatureTable
  v.setUint16(featureTableOffset, 0, Endian.big); // featureParams
  v.setUint16(featureTableOffset + 2, 0, Endian.big); // lookupIndexCount = 0

  // LookupList: 0 lookups
  v.setUint16(lookupListOffset, 0, Endian.big);

  return bytes;
}

/// Builds a GSUB table where 'liga' references a Lookup of type 1 (not type 4).
/// The parser should skip it and return an empty lookups list.
Uint8List _buildGsubTableWithNonType4Lookup() {
  // Structure: header(10) + scriptList(2) + featureList(8) + featureTable(6)
  //            + lookupList(4) + lookupTable(8) = 38
  const int headerSize = 10;
  const int scriptListOffset = headerSize;
  const int featureListOffset = scriptListOffset + 2;
  const int featureTableOffset = featureListOffset + 8;
  const int lookupListOffset = featureTableOffset + 6;
  const int lookupTableOffset = lookupListOffset + 4;
  const int totalSize = lookupTableOffset + 8;

  final Uint8List bytes = Uint8List(totalSize);
  final ByteData v = ByteData.sublistView(bytes);

  // Header
  v.setUint16(0, 1, Endian.big); // majorVersion
  v.setUint16(2, 0, Endian.big); // minorVersion
  v.setUint16(4, scriptListOffset, Endian.big);
  v.setUint16(6, featureListOffset, Endian.big);
  v.setUint16(8, lookupListOffset, Endian.big);

  // ScriptList: 0 scripts
  v.setUint16(scriptListOffset, 0, Endian.big);

  // FeatureList: 1 feature 'liga' -> lookupIndex=0
  v.setUint16(featureListOffset, 1, Endian.big);
  bytes[featureListOffset + 2] = 0x6c; // 'l'
  bytes[featureListOffset + 3] = 0x69; // 'i'
  bytes[featureListOffset + 4] = 0x67; // 'g'
  bytes[featureListOffset + 5] = 0x61; // 'a'
  v.setUint16(
    featureListOffset + 6,
    featureTableOffset - featureListOffset,
    Endian.big,
  );

  // FeatureTable: lookupIndex = 0
  v.setUint16(featureTableOffset, 0, Endian.big); // featureParams
  v.setUint16(featureTableOffset + 2, 1, Endian.big); // lookupIndexCount
  v.setUint16(featureTableOffset + 4, 0, Endian.big); // lookupIndex = 0

  // LookupList: 1 lookup, offset to lookupTable
  v.setUint16(lookupListOffset, 1, Endian.big);
  v.setUint16(
    lookupListOffset + 2,
    lookupTableOffset - lookupListOffset,
    Endian.big,
  );

  // LookupTable: type=1 (Single Substitution, NOT 4), flag=0, subtableCount=0
  v.setUint16(lookupTableOffset, 1, Endian.big); // lookupType = 1 (skipped)
  v.setUint16(lookupTableOffset + 2, 0, Endian.big); // flag
  v.setUint16(lookupTableOffset + 4, 0, Endian.big); // subtableCount = 0

  return bytes;
}

/// Builds a minimal GSUB table whose single ligature record has [compCount]
/// written verbatim into the binary `compCount` field.
///
/// The Coverage table lists glyph 1 as the first glyph. When [compCount] >= 1
/// the record declares compCount-1 component glyphs (filled with glyph ID 2).
/// When [compCount] == 0 the component array is empty but the field still
/// carries the value 0, which is the spec violation under test.
Uint8List _buildGsubTableWithCompCount(int compCount) {
  // Safe component count for building the binary structure: always non-negative.
  final int safeComponents = compCount > 0 ? compCount - 1 : 0;

  // Ligature record: ligGlyph(2) + compCount(2) + components(2*safeComponents)
  final int ligRecordSize = 4 + safeComponents * 2;

  // LigatureSet: count(2) + offset(2) + ligRecord
  final int ligSetSize = 4 + ligRecordSize;

  // Coverage Format 1: format(2) + count(2) + glyph(2) = 6
  const int coverageSize = 6;

  // Subtable: substFormat(2) + coverageOffset(2) + ligSetCount(2) +
  //           ligSetOffset(2) + coverageData + ligSetData
  const int subtableHeaderSize = 8;
  final int subtableSize = subtableHeaderSize + coverageSize + ligSetSize;

  // LookupTable: type(2) + flag(2) + count(2) + subtableOffset(2) = 8
  const int lookupSize = 8;
  // LookupList: count(2) + offset(2) = 4
  const int lookupListSize = 4;
  // FeatureTable: featureParams(2) + lookupCount(2) + index(2) = 6
  const int featureTableSize = 6;
  // FeatureList: count(2) + tag(4) + offset(2) = 8
  const int featureListSize = 8;
  // ScriptList: count(2)
  const int scriptListSize = 2;
  // GSUB Header: 10 bytes
  const int headerSize = 10;

  const int scriptListOffset = headerSize;
  const int featureListOffset = scriptListOffset + scriptListSize;
  const int featureTableOffset = featureListOffset + featureListSize;
  const int lookupListOffset = featureTableOffset + featureTableSize;
  const int lookupTableOffset = lookupListOffset + lookupListSize;
  const int subtableOffset = lookupTableOffset + lookupSize;
  final int totalSize = subtableOffset + subtableSize;

  final Uint8List bytes = Uint8List(totalSize);
  final ByteData v = ByteData.sublistView(bytes);

  // GSUB header
  v.setUint16(0, 1, Endian.big); // majorVersion
  v.setUint16(2, 0, Endian.big); // minorVersion
  v.setUint16(4, scriptListOffset, Endian.big);
  v.setUint16(6, featureListOffset, Endian.big);
  v.setUint16(8, lookupListOffset, Endian.big);

  // ScriptList: 0 scripts
  v.setUint16(scriptListOffset, 0, Endian.big);

  // FeatureList: 1 'liga' feature
  v.setUint16(featureListOffset, 1, Endian.big);
  bytes[featureListOffset + 2] = 0x6c; // 'l'
  bytes[featureListOffset + 3] = 0x69; // 'i'
  bytes[featureListOffset + 4] = 0x67; // 'g'
  bytes[featureListOffset + 5] = 0x61; // 'a'
  v.setUint16(
    featureListOffset + 6,
    featureTableOffset - featureListOffset,
    Endian.big,
  );

  // FeatureTable
  v.setUint16(featureTableOffset, 0, Endian.big); // featureParams
  v.setUint16(featureTableOffset + 2, 1, Endian.big); // lookupIndexCount
  v.setUint16(featureTableOffset + 4, 0, Endian.big); // lookupIndex = 0

  // LookupList
  v.setUint16(lookupListOffset, 1, Endian.big); // lookupCount
  v.setUint16(
    lookupListOffset + 2,
    lookupTableOffset - lookupListOffset,
    Endian.big,
  );

  // LookupTable
  v.setUint16(lookupTableOffset, 4, Endian.big); // lookupType = 4
  v.setUint16(lookupTableOffset + 2, 0, Endian.big); // flag
  v.setUint16(lookupTableOffset + 4, 1, Endian.big); // subtableCount
  v.setUint16(
    lookupTableOffset + 6,
    subtableOffset - lookupTableOffset,
    Endian.big,
  );

  // Subtable (Ligature Substitution Format 1)
  const int coverageOffsetInSubtable = subtableHeaderSize;
  const int ligSetOffsetInSubtable = subtableHeaderSize + coverageSize;
  v.setUint16(subtableOffset, 1, Endian.big); // substFormat
  v.setUint16(
    subtableOffset + 2,
    coverageOffsetInSubtable,
    Endian.big,
  ); // coverageOffset
  v.setUint16(subtableOffset + 4, 1, Endian.big); // ligSetCount
  v.setUint16(
    subtableOffset + 6,
    ligSetOffsetInSubtable,
    Endian.big,
  ); // offset to ligSet

  // Coverage Format 1: glyph 1
  const int covPos = subtableOffset + coverageOffsetInSubtable;
  v.setUint16(covPos, 1, Endian.big); // format
  v.setUint16(covPos + 2, 1, Endian.big); // glyphCount
  v.setUint16(covPos + 4, 1, Endian.big); // glyphId = 1

  // LigatureSet: 1 ligature record
  const int lsPos = subtableOffset + ligSetOffsetInSubtable;
  v.setUint16(lsPos, 1, Endian.big); // ligCount
  v.setUint16(
    lsPos + 2,
    4,
    Endian.big,
  ); // offset to ligature record (within ligSet)

  // Ligature record at lsPos + 4
  const int ligPos = lsPos + 4;
  v.setUint16(ligPos, 10, Endian.big); // ligGlyph
  v.setUint16(
    ligPos + 2,
    compCount,
    Endian.big,
  ); // compCount (the value under test)
  for (int c = 0; c < safeComponents; c++) {
    v.setUint16(ligPos + 4 + c * 2, 2, Endian.big); // component glyph IDs
  }

  return bytes;
}
