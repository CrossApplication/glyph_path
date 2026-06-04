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
}
