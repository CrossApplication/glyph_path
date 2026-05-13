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
  });

  /// Path commands in baseline-relative coordinates (y=0 at the baseline).
  final List<PathCommand> commands;

  /// Vertical offset of this line's baseline from the top of the text block.
  final double baselineY;

  /// Total advance width of this line in scaled units.
  final double lineWidth;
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
  TextLayoutResult layout(
    String text, {
    required double fontSize,
    double? maxWidth,
    bool kerning = true,
    bool ligatures = true,
    TextAlign alignment = TextAlign.left,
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

    final List<TextLineResult> lines = <TextLineResult>[];
    for (int i = 0; i < lineTexts.length; i++) {
      final String lineText = lineTexts[i];
      final double baselineY = i * lineHeight;
      if (lineText.isEmpty) {
        lines.add(
          TextLineResult(
            commands: const <PathCommand>[],
            baselineY: baselineY,
            lineWidth: 0.0,
          ),
        );
      } else {
        final TextPathResult result = _font.generatePath(
          lineText,
          fontSize: fontSize,
          kerning: kerning,
          ligatures: ligatures,
        );
        final double lineWidth = _font.measureText(
          lineText,
          fontSize: fontSize,
          kerning: kerning,
          ligatures: ligatures,
        );
        lines.add(
          TextLineResult(
            commands: result.commands,
            baselineY: baselineY,
            lineWidth: lineWidth,
          ),
        );
      }
    }

    final List<TextLineResult> alignedLines;
    if (alignment == TextAlign.left) {
      alignedLines = lines;
    } else {
      final double referenceWidth = effectiveMaxWidth ??
          lines.fold<double>(
            0.0,
            (double max, TextLineResult line) =>
                line.lineWidth > max ? line.lineWidth : max,
          );
      alignedLines = <TextLineResult>[
        for (final TextLineResult line in lines)
          TextLineResult(
            commands: _applyXOffset(
              line.commands,
              switch (alignment) {
                TextAlign.left => 0.0,
                TextAlign.center => (referenceWidth - line.lineWidth) / 2,
                TextAlign.right => referenceWidth - line.lineWidth,
              },
            ),
            baselineY: line.baselineY,
            lineWidth: line.lineWidth,
          ),
      ];
    }

    return TextLayoutResult(
      lines: alignedLines,
      totalHeight: lineTexts.length * lineHeight,
      unitsPerEm: _font.unitsPerEm,
      ascender: _font.ascender,
      descender: _font.descender,
      alignment: alignment,
    );
  }

  List<PathCommand> _applyXOffset(List<PathCommand> commands, double dx) {
    if (dx == 0.0) return commands;
    return commands
        .map(
          (PathCommand cmd) => switch (cmd) {
            MoveTo(:final double x, :final double y) => MoveTo(x + dx, y),
            LineTo(:final double x, :final double y) => LineTo(x + dx, y),
            QuadTo(
              :final double controlX,
              :final double controlY,
              :final double x,
              :final double y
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
        )
        .toList();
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
