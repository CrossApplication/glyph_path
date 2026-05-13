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
    test('2グリフのリガチャが置換される', () {
      final GsubTable gsub = _makeGsub(<int, List<(List<int>, int)>>{
        36: <(List<int>, int)>[
          (<int>[74], 500),
        ],
      });
      expect(applyLigatures(<int>[36, 74], gsub), equals(<int>[500]));
    });

    test('3グリフのリガチャが置換される', () {
      final GsubTable gsub = _makeGsub(<int, List<(List<int>, int)>>{
        36: <(List<int>, int)>[
          (<int>[36, 74], 501),
        ],
      });
      expect(applyLigatures(<int>[36, 36, 74], gsub), equals(<int>[501]));
    });

    test('一致しないグリフはそのまま保持される', () {
      final GsubTable gsub = _makeGsub(<int, List<(List<int>, int)>>{
        36: <(List<int>, int)>[
          (<int>[74], 500),
        ],
      });
      expect(applyLigatures(<int>[36, 99], gsub), equals(<int>[36, 99]));
    });

    test('gsubTableがnullの場合は入力をそのまま返す', () {
      expect(applyLigatures(<int>[36, 74], null), equals(<int>[36, 74]));
    });

    test('enabled=falseで入力がそのまま返される', () {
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

    test('最長一致のリガチャが優先される（ffi > ff）', () {
      final GsubTable gsub = _makeGsub(<int, List<(List<int>, int)>>{
        36: <(List<int>, int)>[
          (<int>[36, 74], 501), // ffi (3 glyphs, 2 components)
          (<int>[36], 502), // ff  (2 glyphs, 1 component)
        ],
      });
      // applyLigatures should match ffi (longer) over ff
      expect(applyLigatures(<int>[36, 36, 74], gsub), equals(<int>[501]));
    });

    test('置換後の残りシーケンスにも置換が適用される', () {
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

    test('一致なしの場合は入力をそのまま返す（全体）', () {
      final GsubTable gsub = _makeGsub(<int, List<(List<int>, int)>>{
        36: <(List<int>, int)>[
          (<int>[74], 500),
        ],
      });
      expect(applyLigatures(<int>[1, 2, 3], gsub), equals(<int>[1, 2, 3]));
    });

    test('空リストを渡すと空リストを返す', () {
      final GsubTable gsub = _makeGsub(<int, List<(List<int>, int)>>{
        36: <(List<int>, int)>[
          (<int>[74], 500),
        ],
      });
      expect(applyLigatures(<int>[], gsub), equals(<dynamic>[]));
    });

    test('ルックアップなしのGsubTableは入力をそのまま返す', () {
      const GsubTable gsub = GsubTable(
        ligaLookupIndices: <int>[],
        lookups: <GsubLookup>[],
      );
      expect(applyLigatures(<int>[36, 74], gsub), equals(<int>[36, 74]));
    });

    test('部分一致: リガチャの後ろの文字はそのまま保持される', () {
      final GsubTable gsub = _makeGsub(<int, List<(List<int>, int)>>{
        36: <(List<int>, int)>[
          (<int>[74], 500),
        ],
      });
      expect(applyLigatures(<int>[36, 74, 99], gsub), equals(<int>[500, 99]));
    });

    test('先頭のみ一致: 残りはそのまま', () {
      final GsubTable gsub = _makeGsub(<int, List<(List<int>, int)>>{
        36: <(List<int>, int)>[
          (<int>[74], 500),
        ],
      });
      expect(applyLigatures(<int>[99, 36, 74], gsub), equals(<int>[99, 500]));
    });
  });
}
