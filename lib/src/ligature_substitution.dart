/// Ligature substitution engine for OpenType GSUB Lookup Type 4.
import 'tables/gsub_table.dart';

/// Applies GSUB `liga` ligature substitution to [glyphIds].
///
/// Scans [glyphIds] left-to-right and replaces the longest matching
/// ligature sequence at each position. Returns the resulting glyph ID list.
///
/// If [gsubTable] is null or [enabled] is false, returns [glyphIds] unchanged.
List<int> applyLigatures(
  List<int> glyphIds,
  GsubTable? gsubTable, {
  bool enabled = true,
}) {
  if (!enabled || gsubTable == null || gsubTable.lookups.isEmpty) {
    return List<int>.of(glyphIds);
  }

  final List<int> result = <int>[];
  int i = 0;
  while (i < glyphIds.length) {
    final int firstGlyph = glyphIds[i];
    int? replacementGlyph;
    int matchLength = 1;

    for (final GsubLookup lookup in gsubTable.lookups) {
      final List<LigatureRule>? rules = lookup.ligatureSets[firstGlyph];
      if (rules == null) continue;

      for (final LigatureRule rule in rules) {
        final int totalLength = 1 + rule.components.length;
        if (totalLength <= matchLength) continue; // only take longer matches
        if (i + totalLength > glyphIds.length) continue;

        bool matches = true;
        for (int c = 0; c < rule.components.length; c++) {
          if (glyphIds[i + 1 + c] != rule.components[c]) {
            matches = false;
            break;
          }
        }
        if (matches) {
          replacementGlyph = rule.ligGlyph;
          matchLength = totalLength;
        }
      }
    }

    result.add(replacementGlyph ?? firstGlyph);
    i += matchLength;
  }

  return result;
}
