import 'dart:io';
import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/font_parser.dart';
import 'package:glyph_path/src/path_commands.dart';
import 'package:glyph_path/src/exporters/svg_exporter.dart';

void main() {
  late Uint8List fontBytes;
  late FontParser font;

  setUpAll(() {
    final File file = File('test/fixtures/NotoSans-Regular.ttf');
    fontBytes = file.readAsBytesSync();
    font = FontParser.parse(fontBytes);
  });

  group('Integration: real font', () {
    test('FontParser.parse returns FontParser without throwing', () {
      expect(() => FontParser.parse(fontBytes), returnsNormally);
    });

    test('generateGlyphPaths returns non-empty TextPathResult for "Hello"', () {
      final TextPathResult result = font.generateGlyphPaths(
        'Hello',
        fontSize: 24.0,
      );
      expect(result.commands, isNotEmpty);
    });

    test('generateGlyphPaths unitsPerEm is valid (> 0)', () {
      final TextPathResult result = font.generateGlyphPaths(
        'A',
        fontSize: 24.0,
      );
      expect(result.unitsPerEm, greaterThan(0));
    });

    test('toSvgPathData returns non-empty SVG path string', () {
      final TextPathResult result = font.generateGlyphPaths(
        'Hello',
        fontSize: 24.0,
      );
      final String svg = result.toSvgPathData();
      expect(svg, isNotEmpty);
      expect(svg, contains('M'));
    });

    test(
      'generateGlyphPaths produces MoveTo as first command for ASCII text',
      () {
        final TextPathResult result = font.generateGlyphPaths(
          'A',
          fontSize: 12.0,
        );
        expect(result.commands, isNotEmpty);
        expect(result.commands.first, isA<MoveTo>());
      },
    );
  });

  // Composite glyph integration test using a system font that has accented characters.
  // Skipped when the font is not available (non-macOS environments).
  group('Integration: composite glyph (system font)', () {
    const String arialPath = '/System/Library/Fonts/Supplemental/Arial.ttf';

    test('accented characters produce non-empty path (composite glyphs)', () {
      final File fontFile = File(arialPath);
      if (!fontFile.existsSync()) {
        return; // Font not available on this system – skip gracefully.
      }
      final FontParser arialFont = FontParser.parse(fontFile.readAsBytesSync());
      // 'é', 'ü', 'ñ' are composite glyphs in Arial (base letter + diacritic).
      for (final String ch in <String>['é', 'ü', 'ñ']) {
        final TextPathResult result = arialFont.generateGlyphPaths(
          ch,
          fontSize: 24.0,
        );
        expect(
          result.commands,
          isNotEmpty,
          reason: 'Composite glyph "$ch" should produce path commands',
        );
        expect(
          result.commands.first,
          isA<MoveTo>(),
          reason: 'First command for "$ch" should be MoveTo',
        );
      }
    });

    test('composite glyph produces more commands than base letter alone', () {
      final File fontFile = File(arialPath);
      if (!fontFile.existsSync()) {
        return;
      }
      final FontParser arialFont = FontParser.parse(fontFile.readAsBytesSync());
      final TextPathResult baseResult = arialFont.generateGlyphPaths(
        'e',
        fontSize: 24.0,
      );
      final TextPathResult compositeResult = arialFont.generateGlyphPaths(
        'é',
        fontSize: 24.0,
      );
      // 'é' = 'e' + combining accent → should have more path commands.
      expect(
        compositeResult.commands.length,
        greaterThan(baseResult.commands.length),
      );
    });
  });

  // Arial on macOS has a GPOS table with kern data; skip gracefully on other systems.
  group('Integration: GPOS kerning (system font)', () {
    const String arialPath = '/System/Library/Fonts/Supplemental/Arial.ttf';

    test('font with GPOS table parses without throwing', () {
      final File fontFile = File(arialPath);
      if (!fontFile.existsSync()) return;
      expect(
        () => FontParser.parse(fontFile.readAsBytesSync()),
        returnsNormally,
      );
    });

    test('generateGlyphPaths with kerning=true produces non-empty output', () {
      final File fontFile = File(arialPath);
      if (!fontFile.existsSync()) return;
      final FontParser arialFont = FontParser.parse(fontFile.readAsBytesSync());
      final TextPathResult result = arialFont.generateGlyphPaths(
        'AV',
        fontSize: 24.0,
      );
      expect(result.commands, isNotEmpty);
    });

    test('generateGlyphPaths with kerning=true completes without throwing', () {
      final File fontFile = File(arialPath);
      if (!fontFile.existsSync()) return;
      final FontParser arialFont = FontParser.parse(fontFile.readAsBytesSync());
      // Verify that kerning flag does not cause exceptions regardless of pair coverage.
      expect(
        () => arialFont.generateGlyphPaths('Hello World', fontSize: 24.0),
        returnsNormally,
      );
      expect(
        () => arialFont.generateGlyphPaths(
          'Hello World',
          fontSize: 24.0,
          kerning: false,
        ),
        returnsNormally,
      );
    });
  });
}
