import 'dart:io';
import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:glyph_path/glyph_path.dart';

void main() {
  late Uint8List fontBytes;
  late Font font;

  setUpAll(() {
    fontBytes = File('test/fixtures/NotoSans-Regular.ttf').readAsBytesSync();
    font = Font.parse(fontBytes);
  });

  group('Font.parse', () {
    test('returns a Font instance from valid font bytes', () {
      expect(Font.parse(fontBytes), isA<Font>());
    });
  });

  group('Font instance API', () {
    test('generateGlyphPaths returns a non-empty TextPathResult', () {
      final TextPathResult result = font.generateGlyphPaths(
        'Hello',
        fontSize: 24.0,
      );
      expect(result, isA<TextPathResult>());
      expect(result.commands, isNotEmpty);
    });

    test('measureText returns a positive width', () {
      final double width = font.measureText('A', fontSize: 24.0).width;
      expect(width, isA<double>());
      expect(width, greaterThan(0.0));
    });

    test('metrics getter returns FontMetrics', () {
      expect(font.metrics, isA<FontMetrics>());
    });
  });

  // Red: computeLineWidthForGlyphs must produce the same width as measureText
  // for the same string at the same scale.
  group('Font.computeLineWidthForGlyphs', () {
    const double fontSize = 24.0;

    test('equals measureText width for a single glyph (no kern)', () {
      const String text = 'A';
      final double scale = fontSize / font.unitsPerEm;
      final List<int> glyphIds = font
          .resolveGlyphIdsForLayout(text, ligatures: false)
          .map((final ({int glyphId, String sourceText}) g) => g.glyphId)
          .toList();
      final double fromGlyphs = font.computeLineWidthForGlyphs(
        glyphIds,
        scale,
        kerning: false,
      );
      final double fromMeasure = font
          .measureText(text, fontSize: fontSize, kerning: false)
          .width;
      expect(fromGlyphs, closeTo(fromMeasure, 1e-9));
    });

    test('equals measureText width for a multi-glyph string with kerning', () {
      const String text = 'Hello';
      final double scale = fontSize / font.unitsPerEm;
      final List<int> glyphIds = font
          .resolveGlyphIdsForLayout(text, ligatures: false)
          .map((final ({int glyphId, String sourceText}) g) => g.glyphId)
          .toList();
      final double fromGlyphs = font.computeLineWidthForGlyphs(
        glyphIds,
        scale,
        kerning: true,
      );
      final double fromMeasure = font
          .measureText(text, fontSize: fontSize, kerning: true)
          .width;
      expect(fromGlyphs, closeTo(fromMeasure, 1e-9));
    });

    test('returns 0.0 for an empty glyph list', () {
      final double result = font.computeLineWidthForGlyphs(
        <int>[],
        1.0,
        kerning: true,
      );
      expect(result, closeTo(0.0, 1e-9));
    });
  });
}
