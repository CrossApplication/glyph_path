import 'dart:io';
import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/src/font_parser.dart';
import 'package:glyph_path/src/path_commands.dart';
import 'package:glyph_path/src/exporters/svg_exporter.dart';

void main() {
  late Uint8List otfBytes;
  late FontParser font;

  setUpAll(() {
    final File file = File('test/fixtures/STIXSizThreeSymBol.otf');
    otfBytes = file.readAsBytesSync();
    font = FontParser.parse(otfBytes);
  });

  group('Integration: TrueType font with CJK glyphs (NotoSansJP)', () {
    late Uint8List cidBytes;

    setUpAll(() {
      cidBytes = File('example/fonts/NotoSansJP-Regular.ttf').readAsBytesSync();
    });

    test('FontParser.parse succeeds on TrueType CJK font without throwing', () {
      expect(() => FontParser.parse(cidBytes), returnsNormally);
    });

    test('generateGlyphPaths returns non-empty commands for hiragana', () {
      final FontParser cidFont = FontParser.parse(cidBytes);
      final TextPathResult result = cidFont.generateGlyphPaths(
        'あ',
        fontSize: 24.0,
      );
      expect(result.commands, isNotEmpty);
    });

    test(
      'generateGlyphPaths produces MoveTo as first command for CJK glyph',
      () {
        final FontParser cidFont = FontParser.parse(cidBytes);
        final TextPathResult result = cidFont.generateGlyphPaths(
          'あ',
          fontSize: 24.0,
        );
        expect(result.commands.first, isA<MoveTo>());
      },
    );
  });

  group('Integration: OTF/CFF font', () {
    test('FontParser.parse succeeds on CFF font without throwing', () {
      expect(() => FontParser.parse(otfBytes), returnsNormally);
    });

    // STIXSizThreeSymBol is a bracket/delimiter symbol font; use chars it actually contains.
    test('generateGlyphPaths returns non-empty commands for brackets', () {
      final TextPathResult result = font.generateGlyphPaths(
        '({[',
        fontSize: 24.0,
      );
      expect(result.commands, isNotEmpty);
    });

    test('generateGlyphPaths unitsPerEm is valid (> 0)', () {
      final TextPathResult result = font.generateGlyphPaths(
        '(',
        fontSize: 24.0,
      );
      expect(result.unitsPerEm, greaterThan(0));
    });

    test('generateGlyphPaths produces MoveTo as first command', () {
      final TextPathResult result = font.generateGlyphPaths(
        '(',
        fontSize: 12.0,
      );
      expect(result.commands, isNotEmpty);
      expect(result.commands.first, isA<MoveTo>());
    });

    test('toSvgPathData returns non-empty string with M and C tokens', () {
      final TextPathResult result = font.generateGlyphPaths(
        '({',
        fontSize: 24.0,
      );
      final String svg = result.toSvgPathData();
      expect(svg, isNotEmpty);
      expect(svg, contains('M'));
      expect(svg, contains('C'));
    });
  });
}
