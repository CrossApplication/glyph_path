import 'package:glyph_path/glyph_path.dart';
import 'package:test/test.dart';

void main() {
  group('UiPathExporter stub (non-Flutter)', () {
    late TextPathResult result;

    setUp(() {
      result = TextPathResult(
        glyphs: <GlyphPathResult>[],
        unitsPerEm: 1000,
        ascender: 800,
        descender: -200,
        scale: 1.0,
      );
    });

    test('toUiPath() throws UnsupportedError in non-Flutter environment', () {
      expect(() => result.toUiPath(), throwsUnsupportedError);
    });

    test('UnsupportedError message mentions dart:ui or Flutter', () {
      expect(
        () => result.toUiPath(),
        throwsA(
          isA<UnsupportedError>().having(
            (UnsupportedError e) => e.message,
            'message',
            anyOf(contains('dart:ui'), contains('Flutter')),
          ),
        ),
      );
    });
  });
}
