/// Multi-line text layout engine for the glyph_path package.
import 'font_parser.dart';
import 'path_commands.dart';

// Internal record returned by _wrapParagraph.
// precomputedWidth is non-null when the width was already measured during wrapping.
typedef _WrappedLine = ({String text, double? precomputedWidth});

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
  /// Creates a [TextLineResult] with the given metrics and per-glyph data.
  TextLineResult({
    required this.baselineY,
    required this.lineWidth,
    this.glyphs = const <GlyphPathResult>[],
    this.alignmentOffset = 0.0,
  });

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

  /// Path commands in baseline-relative coordinates (y=0 at the baseline).
  ///
  /// Each glyph's local commands are translated by `positionX + alignmentOffset`.
  /// Computed once on first access and cached; subsequent calls return the same
  /// list instance.
  late final List<PathCommand> commands = _buildCommands();

  List<PathCommand> _buildCommands() {
    if (glyphs.isEmpty) return const <PathCommand>[];
    final List<PathCommand> result = <PathCommand>[];
    for (final GlyphPathResult g in glyphs) {
      result.addAll(g.commands.translate(g.positionX + alignmentOffset));
    }
    return List<PathCommand>.unmodifiable(result);
  }
}

/// Result of laying out a multi-line text string.
class TextLayoutResult {
  /// Creates a [TextLayoutResult] with the given lines and font metrics.
  TextLayoutResult({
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
    final double? effectiveMaxWidth = (maxWidth != null && maxWidth > 0)
        ? maxWidth
        : null;

    final List<String> paragraphs = text.split('\n');
    final List<_WrappedLine> wrappedLines = <_WrappedLine>[];

    for (final String para in paragraphs) {
      if (effectiveMaxWidth != null) {
        wrappedLines.addAll(
          _wrapParagraph(
            para,
            effectiveMaxWidth,
            fontSize: fontSize,
            kerning: kerning,
            ligatures: ligatures,
          ),
        );
      } else {
        wrappedLines.add((text: para, precomputedWidth: null));
      }
    }

    // Generate per-line glyph data.
    final List<List<GlyphPathResult>> lineGlyphs = <List<GlyphPathResult>>[];
    final List<double> lineWidths = <double>[];
    for (final _WrappedLine wrapped in wrappedLines) {
      final String lineText = wrapped.text;
      if (lineText.isEmpty) {
        lineGlyphs.add(<GlyphPathResult>[]);
        lineWidths.add(0.0);
      } else {
        final List<GlyphPathResult> glyphs = _font
            .generateGlyphPaths(
              lineText,
              fontSize: fontSize,
              kerning: kerning,
              ligatures: ligatures,
              normalizeToCubic: normalizeToCubic,
            )
            .glyphs;
        lineGlyphs.add(glyphs);
        // Use precomputed width when available to avoid re-deriving from glyph data.
        lineWidths.add(
          wrapped.precomputedWidth ??
              (glyphs.isEmpty
                  ? 0.0
                  : glyphs.last.positionX + glyphs.last.advanceWidth),
        );
      }
    }

    // Compute reference width for alignment.
    final double referenceWidth =
        effectiveMaxWidth ??
        lineWidths.fold<double>(
          0.0,
          (double max, double w) => w > max ? w : max,
        );

    // Build TextLineResult for each line with alignment applied.
    final List<TextLineResult> lines = <TextLineResult>[];
    for (int i = 0; i < wrappedLines.length; i++) {
      final double baselineY = i * lineHeight;
      final List<GlyphPathResult> glyphs = lineGlyphs[i];
      final double lineWidth = lineWidths[i];

      final double offset = switch (alignment) {
        TextAlign.left => 0.0,
        TextAlign.center => (referenceWidth - lineWidth) / 2,
        TextAlign.right => referenceWidth - lineWidth,
      };

      lines.add(
        TextLineResult(
          baselineY: baselineY,
          lineWidth: lineWidth,
          glyphs: glyphs,
          alignmentOffset: offset,
        ),
      );
    }

    return TextLayoutResult(
      lines: lines,
      totalHeight: wrappedLines.length * lineHeight,
      unitsPerEm: _font.unitsPerEm,
      ascender: _font.ascender,
      descender: _font.descender,
      alignment: alignment,
    );
  }

  List<_WrappedLine> _wrapParagraph(
    String para,
    double maxWidth, {
    required double fontSize,
    required bool kerning,
    required bool ligatures,
  }) {
    if (para.isEmpty) return <_WrappedLine>[(text: '', precomputedWidth: 0.0)];

    final List<String> tokens = RegExp(
      r'(\s+|\S+)',
    ).allMatches(para).map((RegExpMatch m) => m.group(0)!).toList();

    final List<_WrappedLine> lines = <_WrappedLine>[];
    final StringBuffer currentLine = StringBuffer();
    double currentWidth = 0.0;

    // Whitespace token waiting to be prepended when the next word is placed.
    String? pendingSpace;
    double pendingSpaceWidth = 0.0;

    for (final String token in tokens) {
      final bool isWhitespace = token.trimLeft().isEmpty;

      if (isWhitespace) {
        final double tokenWidth = _font.measureText(
          token,
          fontSize: fontSize,
          kerning: false,
          ligatures: false,
        );
        if (currentLine.isEmpty) {
          // Leading whitespace: write directly so it anchors the line.
          currentLine.write(token);
          currentWidth += tokenWidth;
        } else {
          pendingSpace = token;
          pendingSpaceWidth = tokenWidth;
        }
      } else {
        final double wordWidth = _font.measureText(
          token,
          fontSize: fontSize,
          kerning: kerning,
          ligatures: ligatures,
        );
        if (currentLine.isEmpty) {
          currentLine.write(token);
          currentWidth = wordWidth;
        } else {
          final double spaceW = pendingSpace != null ? pendingSpaceWidth : 0.0;
          if (currentWidth + spaceW + wordWidth > maxWidth) {
            lines.add((
              text: currentLine.toString(),
              precomputedWidth: currentWidth,
            ));
            currentLine.clear();
            // Carry the whitespace token forward to the beginning of the new line.
            if (pendingSpace != null) {
              currentLine.write(pendingSpace);
              pendingSpace = null;
              pendingSpaceWidth = 0.0;
            }
            currentLine.write(token);
            currentWidth = spaceW + wordWidth;
          } else {
            if (pendingSpace != null) {
              currentLine.write(pendingSpace);
              pendingSpace = null;
              pendingSpaceWidth = 0.0;
            }
            currentLine.write(token);
            currentWidth += spaceW + wordWidth;
          }
        }
      }
    }

    // Flush any trailing whitespace token before closing the last line.
    if (pendingSpace != null) {
      currentLine.write(pendingSpace);
      currentWidth += pendingSpaceWidth;
    }
    lines.add((text: currentLine.toString(), precomputedWidth: currentWidth));
    return lines;
  }
}
