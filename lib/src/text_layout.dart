/// Multi-line text layout engine for the glyph_path package.
import 'font_parser.dart';
import 'path_commands.dart';

/// Horizontal alignment for multi-line text layout.
enum TextAlign {
  /// Aligns text to the left edge.
  left,

  /// Centers text within the available width.
  center,

  /// Aligns text to the right edge.
  right,
}

/// Result for a single rendered line of text.
class TextLineResult {
  /// Creates a [TextLineResult] with the given path data and metrics.
  const TextLineResult({
    required this.commands,
    required this.baselineY,
    required this.lineWidth,
    this.glyphs = const <GlyphPathResult>[],
    this.alignmentOffset = 0.0,
  });

  /// Path commands in baseline-relative coordinates (y=0 at the baseline).
  ///
  /// Alignment is baked into the x-coordinates of these commands.
  /// Each command's absolute x equals the corresponding glyph's
  /// `positionX + alignmentOffset` added to its glyph-local x coordinate.
  final List<PathCommand> commands;

  /// Vertical offset of this line's baseline from the top of the text block.
  final double baselineY;

  /// Total advance width of this line in scaled units.
  final double lineWidth;

  /// Per-glyph path data in glyph-local coordinates, one entry per rendered
  /// glyph in visual left-to-right order.
  ///
  /// Commands in each entry are in glyph-local coordinates (origin at 0, 0).
  /// To obtain absolute x: `glyph.positionX + line.alignmentOffset + glyph_local_x`.
  final List<GlyphPathResult> glyphs;

  /// Horizontal offset applied to this line by text alignment.
  ///
  /// - [TextAlign.left]: always `0.0`
  /// - [TextAlign.center]: `(referenceWidth - lineWidth) / 2`
  /// - [TextAlign.right]: `referenceWidth - lineWidth`
  ///
  /// Absolute x of a glyph: `glyph.positionX + alignmentOffset`.
  final double alignmentOffset;
}

/// Result of laying out a multi-line text string.
class TextLayoutResult {
  /// Creates a [TextLayoutResult] with the given lines and font metrics.
  const TextLayoutResult({
    required this.lines,
    required this.totalHeight,
    required this.unitsPerEm,
    required this.ascender,
    required this.descender,
    required this.alignment,
  });

  /// One entry per logical line, in document order.
  final List<TextLineResult> lines;

  /// Total height of the text block: `lines.length × lineHeight`.
  final double totalHeight;

  /// Number of design units per em square.
  final double unitsPerEm;

  /// Typographic ascender in design units.
  final double ascender;

  /// Typographic descender in design units (typically negative).
  final double descender;

  /// The alignment used when this result was produced.
  final TextAlign alignment;
}

/// Multi-line text layout engine that wraps a [FontParser].
///
/// Handles explicit `\n` newlines and optional word-wrap against a [maxWidth]
/// constraint. Construct once and call [layout] for each text string.
///
/// Example:
/// ```dart
/// final layout = TextLayout(font);
/// final result = layout.layout('Hello\nWorld', fontSize: 16.0);
/// ```
class TextLayout {
  /// Creates a [TextLayout] that uses a [FontParser] for glyph metrics and path data.
  TextLayout(this._font);
  final FontParser _font;

  /// Lays out [text] and returns a [TextLayoutResult] with per-line path data.
  ///
  /// [fontSize] is in the same scaled units as [maxWidth].
  /// When [maxWidth] is non-null and positive, lines are wrapped at space
  /// boundaries. A word wider than [maxWidth] is placed on its own line without
  /// character-level splitting.
  /// When [maxWidth] is null, no word-wrap is applied.
  /// When [normalizeToCubic] is `true` (the default), all [QuadTo] commands
  /// are converted to [CubicTo] in both [TextLineResult.glyphs] and
  /// [TextLineResult.commands].
  TextLayoutResult layout(
    String text, {
    required double fontSize,
    double? maxWidth,
    bool kerning = true,
    bool ligatures = true,
    TextAlign alignment = TextAlign.left,
    bool normalizeToCubic = true,
  }) {
    final double scale = fontSize / _font.unitsPerEm;
    final double lineHeight =
        (_font.ascender - _font.descender + _font.lineGap) * scale;
    final double? effectiveMaxWidth =
        (maxWidth != null && maxWidth > 0) ? maxWidth : null;

    final List<String> paragraphs = text.split('\n');
    final List<String> lineTexts = <String>[];

    for (final String para in paragraphs) {
      if (effectiveMaxWidth != null) {
        lineTexts.addAll(
          _wrapParagraph(
            para,
            effectiveMaxWidth,
            fontSize: fontSize,
            kerning: kerning,
            ligatures: ligatures,
          ),
        );
      } else {
        lineTexts.add(para);
      }
    }

    // Generate per-line glyph data.
    final List<List<GlyphPathResult>> lineGlyphs = <List<GlyphPathResult>>[];
    final List<double> lineWidths = <double>[];
    for (final String lineText in lineTexts) {
      if (lineText.isEmpty) {
        lineGlyphs.add(<GlyphPathResult>[]);
        lineWidths.add(0.0);
      } else {
        final List<GlyphPathResult> glyphs = _font.generateGlyphPaths(
          lineText,
          fontSize: fontSize,
          kerning: kerning,
          ligatures: ligatures,
          normalizeToCubic: normalizeToCubic,
        );
        lineGlyphs.add(glyphs);
        lineWidths.add(
          glyphs.isEmpty
              ? 0.0
              : glyphs.last.positionX + glyphs.last.advanceWidth,
        );
      }
    }

    // Compute reference width for alignment.
    final double referenceWidth = effectiveMaxWidth ??
        lineWidths.fold<double>(
          0.0,
          (double max, double w) => w > max ? w : max,
        );

    // Build TextLineResult for each line with alignment applied.
    final List<TextLineResult> lines = <TextLineResult>[];
    for (int i = 0; i < lineTexts.length; i++) {
      final double baselineY = i * lineHeight;
      final List<GlyphPathResult> glyphs = lineGlyphs[i];
      final double lineWidth = lineWidths[i];

      final double offset = switch (alignment) {
        TextAlign.left => 0.0,
        TextAlign.center => (referenceWidth - lineWidth) / 2,
        TextAlign.right => referenceWidth - lineWidth,
      };

      // Reconstruct commands: each glyph's local commands offset by
      // positionX + alignmentOffset.
      final List<PathCommand> commands = <PathCommand>[];
      for (final GlyphPathResult glyph in glyphs) {
        final double dx = glyph.positionX + offset;
        if (dx == 0.0) {
          commands.addAll(glyph.commands);
        } else {
          for (final PathCommand cmd in glyph.commands) {
            commands.add(
              switch (cmd) {
                MoveTo(:final double x, :final double y) => MoveTo(x + dx, y),
                LineTo(:final double x, :final double y) => LineTo(x + dx, y),
                QuadTo(
                  :final double controlX,
                  :final double controlY,
                  :final double x,
                  :final double y,
                ) =>
                  QuadTo(controlX + dx, controlY, x + dx, y),
                CubicTo(
                  :final double control1X,
                  :final double control1Y,
                  :final double control2X,
                  :final double control2Y,
                  :final double x,
                  :final double y,
                ) =>
                  CubicTo(
                    control1X + dx,
                    control1Y,
                    control2X + dx,
                    control2Y,
                    x + dx,
                    y,
                  ),
                ClosePath() => ClosePath(),
              },
            );
          }
        }
      }

      lines.add(
        TextLineResult(
          commands: commands,
          baselineY: baselineY,
          lineWidth: lineWidth,
          glyphs: glyphs,
          alignmentOffset: offset,
        ),
      );
    }

    return TextLayoutResult(
      lines: lines,
      totalHeight: lineTexts.length * lineHeight,
      unitsPerEm: _font.unitsPerEm,
      ascender: _font.ascender,
      descender: _font.descender,
      alignment: alignment,
    );
  }

  List<String> _wrapParagraph(
    String para,
    double maxWidth, {
    required double fontSize,
    required bool kerning,
    required bool ligatures,
  }) {
    if (para.isEmpty) return <String>[''];

    final List<String> words = para.split(' ');
    final List<String> lines = <String>[];
    String currentLine = '';
    double currentWidth = 0.0;

    for (final String word in words) {
      final double wordWidth = _font.measureText(
        word,
        fontSize: fontSize,
        kerning: kerning,
        ligatures: ligatures,
      );
      if (currentLine.isEmpty) {
        currentLine = word;
        currentWidth = wordWidth;
      } else {
        final double spaceWidth = _font.measureText(
          ' ',
          fontSize: fontSize,
          kerning: false,
          ligatures: false,
        );
        if (currentWidth + spaceWidth + wordWidth > maxWidth) {
          lines.add(currentLine);
          currentLine = word;
          currentWidth = wordWidth;
        } else {
          currentLine = '$currentLine $word';
          currentWidth += spaceWidth + wordWidth;
        }
      }
    }
    lines.add(currentLine);
    return lines;
  }
}
