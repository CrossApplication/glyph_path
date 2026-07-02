import 'package:test/test.dart';
import 'package:glyph_path/glyph_path.dart';

void main() {
  group('ResourceLimits', () {
    test('maxTables is at least 64', () {
      expect(ResourceLimits.maxTables, greaterThanOrEqualTo(64));
    });

    test('maxGlyphs is at most 65536', () {
      expect(ResourceLimits.maxGlyphs, lessThanOrEqualTo(65536));
    });

    test('maxGlyphs is a positive integer', () {
      expect(ResourceLimits.maxGlyphs, greaterThan(0));
    });

    test('maxCompositeDepth is at least 8', () {
      expect(ResourceLimits.maxCompositeDepth, greaterThanOrEqualTo(8));
    });

    test('maxContoursPerGlyph is at least 256', () {
      expect(ResourceLimits.maxContoursPerGlyph, greaterThanOrEqualTo(256));
    });

    test('maxPointsPerGlyph is at least 32768', () {
      expect(ResourceLimits.maxPointsPerGlyph, greaterThanOrEqualTo(32768));
    });

    test('maxUnicodeCodePoint is 0x10FFFF', () {
      expect(ResourceLimits.maxUnicodeCodePoint, equals(0x10FFFF));
    });

    test('maxGposPairs is 65535', () {
      expect(ResourceLimits.maxGposPairs, equals(65535));
    });

    test('maxCffSubrDepth is 10', () {
      expect(ResourceLimits.maxCffSubrDepth, equals(10));
    });

    test('maxCffStackDepth is 513', () {
      expect(ResourceLimits.maxCffStackDepth, equals(513));
    });

    test('maxClassDefEntries is 65535', () {
      expect(ResourceLimits.maxClassDefEntries, equals(65535));
    });

    test('maxGposMatrixCells is 65535', () {
      expect(ResourceLimits.maxGposMatrixCells, equals(65535));
    });

    test('maxCompositeComponents is 64', () {
      expect(ResourceLimits.maxCompositeComponents, equals(64));
    });

    test('maxInputTextLength is 4096', () {
      expect(ResourceLimits.maxInputTextLength, equals(4096));
    });

    test('maxLigatureComponentCount is 16', () {
      expect(ResourceLimits.maxLigatureComponentCount, equals(16));
    });

    test('maxCompositeOutputCommands is 65535', () {
      expect(ResourceLimits.maxCompositeOutputCommands, equals(65535));
    });

    test('maxCffTotalSubrCalls is 10000', () {
      expect(ResourceLimits.maxCffTotalSubrCalls, equals(10000));
    });

    test('maxCffOutputCommands is 32768', () {
      expect(ResourceLimits.maxCffOutputCommands, equals(32768));
    });

    test('maxPathCommandsPerGlyph is 131072', () {
      expect(ResourceLimits.maxPathCommandsPerGlyph, equals(131072));
    });

    test('maxLigatureEvalOps is 1000000', () {
      expect(ResourceLimits.maxLigatureEvalOps, equals(1000000));
    });
  });
}
