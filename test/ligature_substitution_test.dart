import 'package:test/test.dart';
import 'package:glyph_path/src/tables/gsub_table.dart';
import 'package:glyph_path/src/ligature_substitution.dart';

/// Builds a GsubTable with a single Lookup containing the given rules.
GsubTable _makeGsub(Map<int, List<(List<int>, int)>> sets) {
  final Map<int, List<LigatureRule>> ligatureSets = sets.map(
    (int firstGlyph, List<(List<int>, int)> rules) =>
        MapEntry<int, List<LigatureRule>>(
          firstGlyph,
          rules
              .map(
                ((List<int>, int) r) =>
                    LigatureRule(components: r.$1, ligGlyph: r.$2),
              )
              .toList(),
        ),
  );
  return GsubTable(
    ligaLookupIndices: <int>[0],
    lookups: <GsubLookup>[GsubLookup(ligatureSets: ligatureSets)],
  );
}

void main() {
  group('applyLigatures', () {
    test('substitutes a 2-glyph ligature', () {
      final GsubTable gsub = _makeGsub(<int, List<(List<int>, int)>>{
        36: <(List<int>, int)>[
          (<int>[74], 500),
        ],
      });
      expect(applyLigatures(<int>[36, 74], gsub), equals(<int>[500]));
    });

    test('substitutes a 3-glyph ligature', () {
      final GsubTable gsub = _makeGsub(<int, List<(List<int>, int)>>{
        36: <(List<int>, int)>[
          (<int>[36, 74], 501),
        ],
      });
      expect(applyLigatures(<int>[36, 36, 74], gsub), equals(<int>[501]));
    });

    test('keeps non-matching glyphs as they are', () {
      final GsubTable gsub = _makeGsub(<int, List<(List<int>, int)>>{
        36: <(List<int>, int)>[
          (<int>[74], 500),
        ],
      });
      expect(applyLigatures(<int>[36, 99], gsub), equals(<int>[36, 99]));
    });

    test('returns original input if gsubTable is null', () {
      expect(applyLigatures(<int>[36, 74], null), equals(<int>[36, 74]));
    });

    test('returns original input when enabled=false', () {
      final GsubTable gsub = _makeGsub(<int, List<(List<int>, int)>>{
        36: <(List<int>, int)>[
          (<int>[74], 500),
        ],
      });
      expect(
        applyLigatures(<int>[36, 74], gsub, enabled: false),
        equals(<int>[36, 74]),
      );
    });

    test('prioritizes longest match (e.g., ffi > ff)', () {
      final GsubTable gsub = _makeGsub(<int, List<(List<int>, int)>>{
        36: <(List<int>, int)>[
          (<int>[36, 74], 501), // ffi (3 glyphs, 2 components)
          (<int>[36], 502), // ff  (2 glyphs, 1 component)
        ],
      });
      // applyLigatures should match ffi (longer) over ff
      expect(applyLigatures(<int>[36, 36, 74], gsub), equals(<int>[501]));
    });

    test('applies substitution to the remaining sequence', () {
      final GsubTable gsub = _makeGsub(<int, List<(List<int>, int)>>{
        36: <(List<int>, int)>[
          (<int>[74], 500),
        ], // f+i -> fi_ligature
        37: <(List<int>, int)>[
          (<int>[75], 501),
        ], // g+j -> gj_ligature
      });
      expect(
        applyLigatures(<int>[36, 74, 37, 75], gsub),
        equals(<int>[500, 501]),
      );
    });

    test('returns original input when there are no matches (entire list)', () {
      final GsubTable gsub = _makeGsub(<int, List<(List<int>, int)>>{
        36: <(List<int>, int)>[
          (<int>[74], 500),
        ],
      });
      expect(applyLigatures(<int>[1, 2, 3], gsub), equals(<int>[1, 2, 3]));
    });

    test('returns empty list when an empty list is provided', () {
      final GsubTable gsub = _makeGsub(<int, List<(List<int>, int)>>{
        36: <(List<int>, int)>[
          (<int>[74], 500),
        ],
      });
      expect(applyLigatures(<int>[], gsub), equals(<int>[]));
    });

    test('returns original input if GsubTable has no lookups', () {
      const GsubTable gsub = GsubTable(
        ligaLookupIndices: <int>[],
        lookups: <GsubLookup>[],
      );
      expect(applyLigatures(<int>[36, 74], gsub), equals(<int>[36, 74]));
    });

    test('partial match: keeps trailing characters as they are', () {
      final GsubTable gsub = _makeGsub(<int, List<(List<int>, int)>>{
        36: <(List<int>, int)>[
          (<int>[74], 500),
        ],
      });
      expect(applyLigatures(<int>[36, 74, 99], gsub), equals(<int>[500, 99]));
    });

    test('leading match: keeps subsequent characters as they are', () {
      final GsubTable gsub = _makeGsub(<int, List<(List<int>, int)>>{
        36: <(List<int>, int)>[
          (<int>[74], 500),
        ],
      });
      expect(applyLigatures(<int>[99, 36, 74], gsub), equals(<int>[99, 500]));
    });
  });
}
