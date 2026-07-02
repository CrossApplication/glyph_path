// Tests for the cumulative evalOps budget enforced during GSUB ligature
// evaluation.  The budget is a local counter in _resolveGlyphIdsWithSource
// that resets at the start of each text-string evaluation and increments
// once per candidate rule visited (outer `for rule in rules` loop) and once
// more per component comparison (inner `for c` loop iteration).  Exceeding
// ResourceLimits.maxLigatureEvalOps throws FontParseException.
import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/font_parser.dart';

// ---------------------------------------------------------------------------
// Glyph helpers (self-contained)
// ---------------------------------------------------------------------------

Uint8List _simpleTriangle() => Uint8List.fromList(<int>[
  0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x03, 0xE8, 0x03, 0xE8,
  0x00, 0x02, 0x00, 0x00,
  0x37, 0x37, 0x37,
  0x00, 0x64, 0x64,
  0x00, 0x64, 0x00,
  0x00, // padding
]);

Uint8List _headTable(int unitsPerEm) {
  final Uint8List b = Uint8List(54);
  ByteData.sublistView(b)
    ..setUint32(0, 0x00010000, Endian.big)
    ..setUint32(12, 0x5F0F3CF5, Endian.big)
    ..setUint16(18, unitsPerEm, Endian.big)
    ..setInt16(50, 0, Endian.big);
  return b;
}

Uint8List _hheaTable(int ascender, int descender, int numHMetrics) {
  final Uint8List b = Uint8List(36);
  ByteData.sublistView(b)
    ..setUint32(0, 0x00010000, Endian.big)
    ..setInt16(4, ascender, Endian.big)
    ..setInt16(6, descender, Endian.big)
    ..setUint16(34, numHMetrics, Endian.big);
  return b;
}

Uint8List _maxpTable(int numGlyphs) {
  final Uint8List b = Uint8List(6);
  ByteData.sublistView(b)
    ..setUint32(0, 0x00005000, Endian.big)
    ..setUint16(4, numGlyphs, Endian.big);
  return b;
}

Uint8List _hmtxTable(List<int> advances) {
  final Uint8List b = Uint8List(advances.length * 4);
  final ByteData v = ByteData.sublistView(b);
  for (int i = 0; i < advances.length; i++) {
    v.setUint16(i * 4, advances[i], Endian.big);
    v.setInt16(i * 4 + 2, 0, Endian.big);
  }
  return b;
}

// cmap Format 4 mapping [charCode] -> [glyphIndex].
Uint8List _buildCmap(int charCode, int glyphIndex) {
  const int segCount = 2;
  const int headerSize = 14;
  const int subtableLength = headerSize + (segCount * 4 + 1) * 2;
  const int cmapHeaderSize = 12;
  final Uint8List b = Uint8List(cmapHeaderSize + subtableLength);
  final ByteData v = ByteData.sublistView(b);
  int pos = 0;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, 1, Endian.big);
  pos += 2;
  v.setUint16(pos, 3, Endian.big);
  pos += 2;
  v.setUint16(pos, 1, Endian.big);
  pos += 2;
  v.setUint32(pos, cmapHeaderSize, Endian.big);
  pos += 4;
  v.setUint16(pos, 4, Endian.big);
  pos += 2;
  v.setUint16(pos, subtableLength, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, segCount * 2, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, charCode, Endian.big);
  pos += 2;
  v.setUint16(pos, 0xFFFF, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, charCode, Endian.big);
  pos += 2;
  v.setUint16(pos, 0xFFFF, Endian.big);
  pos += 2;
  v.setInt16(pos, glyphIndex - charCode, Endian.big);
  pos += 2;
  v.setInt16(pos, 1, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  return b;
}

Uint8List _assembleFont(Map<String, Uint8List> tables) {
  final List<String> names = tables.keys.toList()..sort();
  final int numTables = names.length;
  int cur = 12 + numTables * 16;
  final Map<String, int> offsets = <String, int>{};
  for (final String n in names) {
    offsets[n] = cur;
    cur += tables[n]!.length;
    if (cur % 4 != 0) cur += 4 - cur % 4;
  }
  final Uint8List font = Uint8List(cur);
  final ByteData fv = ByteData.sublistView(font);
  fv.setUint32(0, 0x00010000, Endian.big);
  fv.setUint16(4, numTables, Endian.big);
  int dp = 12;
  for (final String n in names) {
    font[dp] = n.codeUnitAt(0);
    font[dp + 1] = n.codeUnitAt(1);
    font[dp + 2] = n.codeUnitAt(2);
    font[dp + 3] = n.codeUnitAt(3);
    fv.setUint32(dp + 4, 0, Endian.big);
    fv.setUint32(dp + 8, offsets[n]!, Endian.big);
    fv.setUint32(dp + 12, tables[n]!.length, Endian.big);
    dp += 16;
  }
  for (final String n in names) {
    font.setRange(offsets[n]!, offsets[n]! + tables[n]!.length, tables[n]!);
  }
  return font;
}

// Builds a minimal GSUB table with one liga lookup.
// [ligatureSets] maps firstGlyphId to (components, ligGlyph) pairs.
Uint8List _buildGsubTable(Map<int, List<(List<int>, int)>> ligatureSets) {
  final List<int> firstGlyphs = ligatureSets.keys.toList()..sort();
  final Map<int, List<int>> recordSizes = <int, List<int>>{};
  for (final int fg in firstGlyphs) {
    recordSizes[fg] = ligatureSets[fg]!
        .map(((List<int>, int) r) => 4 + r.$1.length * 2)
        .toList();
  }
  final List<int> ligSetSizes = <int>[];
  for (final int fg in firstGlyphs) {
    final List<int> recs = recordSizes[fg]!;
    ligSetSizes.add(
      2 + 2 * ligatureSets[fg]!.length + recs.reduce((int a, int b) => a + b),
    );
  }
  final int coverageSize = 4 + firstGlyphs.length * 2;
  final int ligSetCount = firstGlyphs.length;
  final int subtableHeaderSize = 6 + 2 * ligSetCount;
  final int coverageOffset = subtableHeaderSize;
  int ligSetBase = coverageOffset + coverageSize;
  final List<int> ligSetOffsets = <int>[];
  for (int i = 0; i < ligSetCount; i++) {
    ligSetOffsets.add(ligSetBase);
    ligSetBase += ligSetSizes[i];
  }
  final int subtableSize = ligSetBase;
  const int lookupSize = 8;
  const int lookupListSize = 4;
  const int featureTableSize = 6;
  const int featureListSize = 8;
  const int scriptListSize = 2;
  const int headerSize = 10;
  const int scriptListAbs = headerSize;
  const int featureListAbs = scriptListAbs + scriptListSize;
  const int featureTableAbs = featureListAbs + featureListSize;
  const int lookupListAbs = featureTableAbs + featureTableSize;
  const int lookupTableAbs = lookupListAbs + lookupListSize;
  const int subtableAbs = lookupTableAbs + lookupSize;
  final int total = subtableAbs + subtableSize;
  final Uint8List bytes = Uint8List(total);
  final ByteData v = ByteData.sublistView(bytes);
  int pos = 0;
  v.setUint16(pos, 1, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, scriptListAbs, Endian.big);
  pos += 2;
  v.setUint16(pos, featureListAbs, Endian.big);
  pos += 2;
  v.setUint16(pos, lookupListAbs, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2; // ScriptList empty
  v.setUint16(pos, 1, Endian.big);
  pos += 2;
  bytes[pos] = 0x6c;
  bytes[pos + 1] = 0x69;
  bytes[pos + 2] = 0x67;
  bytes[pos + 3] = 0x61;
  pos += 4;
  v.setUint16(pos, featureTableAbs - featureListAbs, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, 1, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, 1, Endian.big);
  pos += 2;
  v.setUint16(pos, lookupTableAbs - lookupListAbs, Endian.big);
  pos += 2;
  v.setUint16(pos, 4, Endian.big);
  pos += 2;
  v.setUint16(pos, 0, Endian.big);
  pos += 2;
  v.setUint16(pos, 1, Endian.big);
  pos += 2;
  v.setUint16(pos, subtableAbs - lookupTableAbs, Endian.big);
  pos += 2;
  final int subtableStart = pos;
  v.setUint16(pos, 1, Endian.big);
  pos += 2;
  v.setUint16(pos, coverageOffset, Endian.big);
  pos += 2;
  v.setUint16(pos, ligSetCount, Endian.big);
  pos += 2;
  for (final int off in ligSetOffsets) {
    v.setUint16(pos, off, Endian.big);
    pos += 2;
  }
  assert(pos == subtableStart + coverageOffset);
  v.setUint16(pos, 1, Endian.big);
  pos += 2;
  v.setUint16(pos, firstGlyphs.length, Endian.big);
  pos += 2;
  for (final int fg in firstGlyphs) {
    v.setUint16(pos, fg, Endian.big);
    pos += 2;
  }
  for (int i = 0; i < firstGlyphs.length; i++) {
    final int fg = firstGlyphs[i];
    final List<(List<int>, int)> rules = ligatureSets[fg]!;
    assert(pos == subtableStart + ligSetOffsets[i]);
    v.setUint16(pos, rules.length, Endian.big);
    pos += 2;
    int recOff = 2 + 2 * rules.length;
    for (final (List<int>, int) rule in rules) {
      v.setUint16(pos, recOff, Endian.big);
      pos += 2;
      recOff += 4 + rule.$1.length * 2;
    }
    for (final (List<int>, int) rule in rules) {
      v.setUint16(pos, rule.$2, Endian.big);
      pos += 2;
      v.setUint16(pos, rule.$1.length + 1, Endian.big);
      pos += 2;
      for (final int c in rule.$1) {
        v.setUint16(pos, c, Endian.big);
        pos += 2;
      }
    }
  }
  return bytes;
}

// ---------------------------------------------------------------------------
// Font builders
// ---------------------------------------------------------------------------

// Builds a 3-glyph font ('A' -> glyph 1) with [numRules] ligature rules
// for firstGlyph=1, each rule having component=[0] (glyph 0, which is
// .notdef and never appears in an 'A'-only input string), unless
// [component] overrides it (e.g. an empty list for a degenerate
// zero-component rule).
//
// evalOps per valid text position = numRules x 1 (each rule checks 1
// component, then breaks because glyphIds[i+1] != 0) — for the default
// 1-component case.
Uint8List _buildEvalBudgetFont(
  int numRules, {
  List<int> component = const <int>[0],
}) {
  final Uint8List tri = _simpleTriangle();
  final Uint8List glyfData = Uint8List.fromList(
    <List<int>>[tri.toList(), tri.toList()].expand((List<int> x) => x).toList(),
  );
  final Uint8List loca = Uint8List(12);
  final ByteData lv = ByteData.sublistView(loca);
  lv.setUint16(0, 0, Endian.big); // glyph 0 start
  lv.setUint16(2, 0, Endian.big); // glyph 0 end=0 (empty)
  lv.setUint16(4, tri.length ~/ 2, Endian.big); // glyph 1 end
  lv.setUint16(6, tri.length, Endian.big); // glyph 2 end

  final List<(List<int>, int)> rules = List<(List<int>, int)>.generate(
    numRules,
    (_) => (component, 2),
  );
  final Uint8List gsub = _buildGsubTable(<int, List<(List<int>, int)>>{
    1: rules,
  });

  return _assembleFont(<String, Uint8List>{
    'head': _headTable(1000),
    'hhea': _hheaTable(800, -200, 3),
    'maxp': _maxpTable(3),
    'cmap': _buildCmap(0x41, 1), // 'A' -> glyph 1
    'hmtx': _hmtxTable(<int>[500, 600, 600]),
    'glyf': glyfData,
    'loca': loca,
    'GSUB': gsub,
  });
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  group('GSUB ligature evalOps budget (maxLigatureEvalOps)', () {
    // Few rules, short text: total evalOps << maxLigatureEvalOps.
    // 3 rules x 3 valid positions (i=0..1 for 3-char text) x 1 component = 6 ops.
    test('normal evaluation succeeds when evalOps stays within limit', () {
      final Font font = Font.parse(_buildEvalBudgetFont(3));
      expect(
        () => font.generateGlyphPaths('AAA', fontSize: 10),
        returnsNormally,
      );
    });

    // 245 rules x ~4 095 valid positions x 1 component = ~1 003 275 evalOps
    // > maxLigatureEvalOps (1 000 000) -> FontParseException.
    test('evaluation throws FontParseException when evalOps exceeds limit', () {
      final Font font = Font.parse(_buildEvalBudgetFont(245));
      // maxInputTextLength = 4096; using 4096 'A' chars
      final String longText = 'A' * 4096;
      expect(
        () => font.generateGlyphPaths(longText, fontSize: 10),
        throwsA(isA<FontParseException>()),
      );
    });

    // When ligatures: false, _resolveGlyphIdsWithSource returns early before
    // entering the evaluation loop, so evalOps is never incremented.
    test('ligatures: false skips evaluation, no budget check fires', () {
      final Font font = Font.parse(_buildEvalBudgetFont(245));
      final String longText = 'A' * 4096;
      expect(
        () => font.generateGlyphPaths(longText, fontSize: 10, ligatures: false),
        returnsNormally,
      );
    });

    // Regression test: a candidate rule whose totalLength never exceeds the
    // current matchLength (e.g. a degenerate 0-component rule, compCount=1)
    // is skipped by the `totalLength <= matchLength` guard before the
    // component-comparison loop ever runs. evalOps must still count this
    // rule visit — otherwise a font with thousands of such rules bypasses
    // maxLigatureEvalOps entirely regardless of text length, since these
    // rules can never match and therefore never reach the counted inner
    // loop.
    //
    // 245 rules x 4096 positions x 1 visit-op = 1 003 520 > maxLigatureEvalOps
    // (1 000 000). Before the fix this scenario returned normally (0 evalOps
    // accumulated, since the component loop never executed).
    test('zero-component rules are counted per rule visit, not silently '
        'exempt from the evalOps budget', () {
      final Font font = Font.parse(
        _buildEvalBudgetFont(245, component: const <int>[]),
      );
      final String longText = 'A' * 4096;
      expect(
        () => font.generateGlyphPaths(longText, fontSize: 10),
        throwsA(isA<FontParseException>()),
      );
    });
  });
}
