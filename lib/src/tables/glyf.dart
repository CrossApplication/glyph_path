/// Parser for the OpenType `glyf` (Glyph Data) table.
library;

import '../binary_reader.dart';
import '../font_header.dart';
import '../resource_limits.dart';

/// A single point in a TrueType glyph contour.
class GlyphPoint {
  /// Creates a [GlyphPoint] at ([x], [y]) with the given [onCurve] flag.
  GlyphPoint(this.x, this.y, this.onCurve);

  /// X coordinate in font design units.
  final double x;

  /// Y coordinate in font design units.
  final double y;

  /// Whether this point lies on the curve (true) or is a Bézier control point (false).
  final bool onCurve;
}

/// Base class for parsed glyph data.
sealed class GlyphData {}

/// A single component within a [CompositeGlyph].
///
/// Holds the referenced glyph index, a translation offset ([dx], [dy] in font
/// design units), and a 2×2 affine matrix ([a], [b], [c], [d]).
///
/// The full transform applied to a point (x, y) is:
/// ```
/// x' = a·x + c·y + dx
/// y' = b·x + d·y + dy
/// ```
class CompositeComponent {
  /// Creates a [CompositeComponent] with the given glyph index, offset, and transform.
  const CompositeComponent({
    required this.glyphIndex,
    required this.dx,
    required this.dy,
    required this.a,
    required this.b,
    required this.c,
    required this.d,
  });

  /// Index of the referenced glyph.
  final int glyphIndex;

  /// X translation in font design units.
  final double dx;

  /// Y translation in font design units.
  final double dy;

  /// Matrix element: x scale / x component of x-vector (xscale).
  final double a;

  /// Matrix element: y component of x-vector (scale01).
  final double b;

  /// Matrix element: x component of y-vector (scale10).
  final double c;

  /// Matrix element: y scale / y component of y-vector (yscale).
  final double d;
}

/// A simple (non-composite) TrueType glyph made up of one or more contours.
class SimpleGlyph extends GlyphData {
  /// Creates a [SimpleGlyph] with the given contour data.
  SimpleGlyph({required this.numberOfContours, required this.contours});

  /// Number of contours in this glyph.
  final int numberOfContours;

  /// Each contour is an ordered list of [GlyphPoint] values.
  final List<List<GlyphPoint>> contours;
}

/// A composite glyph that references and transforms other glyphs.
class CompositeGlyph extends GlyphData {
  /// Creates a [CompositeGlyph] with the given [components].
  CompositeGlyph({required this.components});

  /// Ordered list of component references that make up this glyph.
  final List<CompositeComponent> components;
}

// Composite glyph flag constants.
const int _argWordsFlag = 0x0001;
const int _argsAreXYFlag = 0x0002;
const int _moreComponentsFlag = 0x0020;
const int _weHaveScaleFlag = 0x0008;
const int _weHaveXYScaleFlag = 0x0040;
const int _weHaveTwoByTwoFlag = 0x0080;
const int _weHaveInstructionsFlag = 0x0100;

/// Reads one glyph from [reader] at its current position.
///
/// Returns a [SimpleGlyph] or [CompositeGlyph] depending on the contour count field.
GlyphData parseGlyph(BinaryReader reader) {
  final int numberOfContours = reader.readInt16();
  reader.readInt16(); // xMin
  reader.readInt16(); // yMin
  reader.readInt16(); // xMax
  reader.readInt16(); // yMax

  if (numberOfContours < 0) {
    return _parseCompositeGlyph(reader);
  }

  return _parseSimpleGlyph(reader, numberOfContours);
}

CompositeGlyph _parseCompositeGlyph(BinaryReader reader) {
  final List<CompositeComponent> components = <CompositeComponent>[];
  int flags;

  do {
    flags = reader.readUint16();
    final int glyphIndex = reader.readUint16();

    double dx, dy;
    if (flags & _argWordsFlag != 0) {
      // 16-bit arguments
      if (flags & _argsAreXYFlag != 0) {
        dx = reader.readInt16().toDouble();
        dy = reader.readInt16().toDouble();
      } else {
        // Point-index mode is not supported; silent dx=0 would produce wrong outlines.
        throw FontParseException(
          'Composite glyph uses point-index arguments (16-bit); '
          'ARGS_ARE_XY_VALUES must be set.',
        );
      }
    } else {
      // 8-bit arguments
      if (flags & _argsAreXYFlag != 0) {
        dx = reader.readInt8().toDouble();
        dy = reader.readInt8().toDouble();
      } else {
        // Point-index mode is not supported; silent dx=0 would produce wrong outlines.
        throw FontParseException(
          'Composite glyph uses point-index arguments (8-bit); '
          'ARGS_ARE_XY_VALUES must be set.',
        );
      }
    }

    double a = 1.0, b = 0.0, c = 0.0, d = 1.0;
    if (flags & _weHaveScaleFlag != 0) {
      final double s = reader.readF2Dot14();
      a = s;
      d = s;
    } else if (flags & _weHaveXYScaleFlag != 0) {
      a = reader.readF2Dot14();
      d = reader.readF2Dot14();
    } else if (flags & _weHaveTwoByTwoFlag != 0) {
      a = reader.readF2Dot14();
      b = reader.readF2Dot14();
      c = reader.readF2Dot14();
      d = reader.readF2Dot14();
    }

    if (components.length >= ResourceLimits.maxCompositeComponents) {
      throw FontParseException(
        'Composite glyph exceeds maxCompositeComponents limit '
        '(${ResourceLimits.maxCompositeComponents})',
      );
    }
    components.add(
      CompositeComponent(
        glyphIndex: glyphIndex,
        dx: dx,
        dy: dy,
        a: a,
        b: b,
        c: c,
        d: d,
      ),
    );
  } while (flags & _moreComponentsFlag != 0);

  // Skip hinting instructions if present after the last component.
  if (flags & _weHaveInstructionsFlag != 0) {
    final int instrLength = reader.readUint16();
    reader.seek(reader.position + instrLength);
  }

  return CompositeGlyph(components: components);
}

SimpleGlyph _parseSimpleGlyph(BinaryReader reader, int numberOfContours) {
  if (numberOfContours > ResourceLimits.maxContoursPerGlyph) {
    throw FontParseException(
      'numberOfContours $numberOfContours exceeds maximum of '
      '${ResourceLimits.maxContoursPerGlyph}.',
    );
  }

  final List<int> endPtsOfContours = List<int>.generate(
    numberOfContours,
    (_) => reader.readUint16(),
  );
  for (int c = 1; c < endPtsOfContours.length; c++) {
    if (endPtsOfContours[c] <= endPtsOfContours[c - 1]) {
      throw FontParseException(
        'SimpleGlyph endPtsOfContours is not strictly increasing: '
        'endPtsOfContours[$c] (${endPtsOfContours[c]}) <= '
        'endPtsOfContours[${c - 1}] (${endPtsOfContours[c - 1]}).',
      );
    }
  }
  final int numPoints = numberOfContours > 0 ? endPtsOfContours.last + 1 : 0;

  if (numPoints > ResourceLimits.maxPointsPerGlyph) {
    throw FontParseException(
      'numPoints $numPoints exceeds maximum of '
      '${ResourceLimits.maxPointsPerGlyph}.',
    );
  }

  final int instructionLength = reader.readUint16();
  reader.seek(reader.position + instructionLength);

  // Read flags with repeat expansion
  final List<int> flags = <int>[];
  while (flags.length < numPoints) {
    if (reader.position >= reader.length) break;
    final int flag = reader.readUint8();
    flags.add(flag);
    if (flag & 0x08 != 0) {
      // repeat flag
      final int repeatCount = reader.readUint8();
      if (flags.length + repeatCount > numPoints) {
        throw FontParseException(
          'SimpleGlyph repeat flag over-expansion: '
          'flags.length (${flags.length}) + repeatCount ($repeatCount) '
          '> numPoints ($numPoints).',
        );
      }
      for (int r = 0; r < repeatCount; r++) {
        flags.add(flag & ~0x08); // add the flag without repeat bit
      }
    }
  }
  if (flags.length != numPoints) {
    throw FontParseException(
      'SimpleGlyph flag count mismatch: '
      'flags.length (${flags.length}) != numPoints ($numPoints).',
    );
  }

  // Read x-coordinates (delta encoded)
  final List<int> xCoords = _readCoordinates(
    reader,
    flags,
    shortBit: 0x02,
    sameBit: 0x10,
  );

  // Read y-coordinates (delta encoded)
  final List<int> yCoords = _readCoordinates(
    reader,
    flags,
    shortBit: 0x04,
    sameBit: 0x20,
  );

  // Build contours
  final List<List<GlyphPoint>> contours = <List<GlyphPoint>>[];
  int pointIndex = 0;
  for (int c = 0; c < numberOfContours; c++) {
    final int endPt = endPtsOfContours[c];
    final List<GlyphPoint> contour = <GlyphPoint>[];
    while (pointIndex <= endPt) {
      contour.add(
        GlyphPoint(
          xCoords[pointIndex].toDouble(),
          yCoords[pointIndex].toDouble(),
          flags[pointIndex] & 0x01 != 0,
        ),
      );
      pointIndex++;
    }
    contours.add(contour);
  }

  return SimpleGlyph(numberOfContours: numberOfContours, contours: contours);
}

List<int> _readCoordinates(
  BinaryReader reader,
  List<int> flags, {
  required int shortBit,
  required int sameBit,
}) {
  final List<int> coords = <int>[];
  int current = 0;
  for (final int flag in flags) {
    if (flag & shortBit != 0) {
      // 1-byte unsigned delta
      final int delta = reader.readUint8();
      current += (flag & sameBit != 0) ? delta : -delta;
    } else if (flag & sameBit != 0) {
      // same as previous (delta = 0)
    } else {
      // 2-byte signed delta
      current += reader.readInt16();
    }
    coords.add(current);
  }
  return coords;
}
