/// Multi-line text layout engine for the glyph_path package.
library;

import 'package:meta/meta.dart';

import 'font_parser.dart';
import 'path_commands.dart';
import 'resource_limits.dart';

typedef _WrappedLine = ({String text});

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

  /// Vertical offset of this line's baseline relative to the first line's baseline (y=0).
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

  /// Typographic ascender height in the same pixel coordinate space as [TextLineResult.baselineY].
  ///
  /// Equals `font.ascender * (fontSize / unitsPerEm)`. Use `ascender / (fontSize / unitsPerEm)`
  /// to recover the design-unit value if needed.
  final double ascender;

  /// Typographic descender depth in the same pixel coordinate space as [TextLineResult.baselineY].
  ///
  /// Equals `font.descender * (fontSize / unitsPerEm)`. Typically negative.
  final double descender;

  /// The alignment used when this result was produced.
  final TextAlign alignment;
}

/// Multi-line text layout engine that wraps a [Font].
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
  /// Creates a [TextLayout] that uses a [Font] for glyph metrics and path data.
  TextLayout(this._font);
  final Font _font;

  /// Spy hook for tests: called with each string if [Font.measureText] were
  /// invoked during word-wrap. Word-wrap uses the glyph-ID path instead, so
  /// this will never be called under normal operation; tests set it to assert
  /// that the call count remains zero.
  @visibleForTesting
  void Function(String text)? debugMeasureHook;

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
  ///
  /// Throws [FontParseException] if GSUB ligature evaluation for any line of
  /// [text] exceeds [ResourceLimits.maxLigatureEvalOps] — this can occur even
  /// for a well-formed font when combined with `text` that drives the font's
  /// ligature rule set past the per-call evaluation budget, and is not
  /// swallowed the way other GSUB parse failures are (see
  /// [SECURITY.md](https://github.com/CrossApplication/glyph_path/blob/main/SECURITY.md#exception-model)).
  TextLayoutResult layout(
    String text, {
    required double fontSize,
    double? maxWidth,
    bool kerning = true,
    bool ligatures = true,
    TextAlign alignment = TextAlign.left,
    bool normalizeToCubic = true,
  }) {
    if (text.length > ResourceLimits.maxInputTextLength) {
      throw ArgumentError.value(
        text.length,
        'text',
        'must not exceed ${ResourceLimits.maxInputTextLength} UTF-16 code units',
      );
    }
    // Validated directly (rather than relying on Font.generateGlyphPaths)
    // because that method is never called for text made only of empty lines
    // (e.g. '' or '\n\n'), which would otherwise let an invalid fontSize
    // silently bypass the "finite, positive, and bounded" contract enforced
    // everywhere else in the public API.
    if (!fontSize.isFinite ||
        fontSize <= 0.0 ||
        fontSize > ResourceLimits.maxFontSize) {
      throw ArgumentError.value(
        fontSize,
        'fontSize',
        'must be finite, positive, and not exceed '
            '${ResourceLimits.maxFontSize}',
      );
    }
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
        wrappedLines.add((text: para));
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
        lineWidths.add(
          glyphs.isEmpty
              ? 0.0
              : glyphs.last.positionX + glyphs.last.advanceWidth,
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
      ascender: _font.ascender * scale,
      descender: _font.descender * scale,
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
    if (para.isEmpty) return <_WrappedLine>[(text: '')];

    final double scale = fontSize / _font.unitsPerEm;

    // Resolve glyph IDs for the entire paragraph in a single pass.
    final List<({int glyphId, String sourceText})> allGlyphs = _font
        .resolveGlyphIdsForLayout(para, ligatures: ligatures);

    // Tokenize, then map each token to its contiguous glyph span using rune counts.
    final List<String> tokenStrings = RegExp(
      r'(\s+|\S+)',
    ).allMatches(para).map((RegExpMatch m) => m.group(0)!).toList();

    final List<List<int>> tokenGlyphIds = <List<int>>[];
    int glyphIdx = 0;
    for (final String token in tokenStrings) {
      final List<int> ids = <int>[];
      int runesLeft = token.runes.length;
      while (runesLeft > 0 && glyphIdx < allGlyphs.length) {
        final ({int glyphId, String sourceText}) entry = allGlyphs[glyphIdx];
        ids.add(entry.glyphId);
        runesLeft -= entry.sourceText.runes.length;
        glyphIdx++;
      }
      tokenGlyphIds.add(ids);
    }

    final List<_WrappedLine> lines = <_WrappedLine>[];
    final StringBuffer currentLine = StringBuffer();
    double currentWidth = 0.0;
    int? lastGlyphId;
    int? pendingSpaceIdx;

    for (int ti = 0; ti < tokenStrings.length; ti++) {
      final String token = tokenStrings[ti];
      final List<int> tGlyphs = tokenGlyphIds[ti];
      final bool isWhitespace = token.trimLeft().isEmpty;

      if (isWhitespace) {
        if (currentLine.isEmpty) {
          // Leading whitespace: anchor at line start.
          currentLine.write(token);
          currentWidth = _font.computeLineWidthForGlyphs(
            tGlyphs,
            scale,
            kerning: kerning,
          );
          lastGlyphId = tGlyphs.isEmpty ? null : tGlyphs.last;
        } else {
          pendingSpaceIdx = ti;
        }
      } else {
        if (currentLine.isEmpty) {
          // First word on a fresh line.
          currentLine.write(token);
          currentWidth = _font.computeLineWidthForGlyphs(
            tGlyphs,
            scale,
            kerning: kerning,
          );
          lastGlyphId = tGlyphs.isEmpty ? null : tGlyphs.last;
        } else {
          final double delta = _glyphDelta(
            prevLastGlyphId: lastGlyphId!,
            spaceGlyphs: pendingSpaceIdx != null
                ? tokenGlyphIds[pendingSpaceIdx]
                : <int>[],
            wordGlyphs: tGlyphs,
            scale: scale,
            kerning: kerning,
          );
          if (currentWidth + delta > maxWidth) {
            // Line break: flush current line, start fresh.
            lines.add((text: currentLine.toString()));
            currentLine.clear();
            pendingSpaceIdx = null;
            currentLine.write(token);
            currentWidth = _font.computeLineWidthForGlyphs(
              tGlyphs,
              scale,
              kerning: kerning,
            );
            lastGlyphId = tGlyphs.isEmpty ? null : tGlyphs.last;
          } else {
            if (pendingSpaceIdx != null) {
              currentLine.write(tokenStrings[pendingSpaceIdx]);
              pendingSpaceIdx = null;
            }
            currentLine.write(token);
            currentWidth += delta;
            lastGlyphId = tGlyphs.isEmpty ? null : tGlyphs.last;
          }
        }
      }
    }

    if (pendingSpaceIdx != null) {
      currentLine.write(tokenStrings[pendingSpaceIdx]);
    }
    lines.add((text: currentLine.toString()));
    return lines;
  }

  // Computes the width delta for appending (spaceGlyphs, wordGlyphs) to a line
  // ending at prevLastGlyphId. Cross-boundary kern is captured by prepending
  // prevLastGlyphId to the combined sequence.
  double _glyphDelta({
    required int prevLastGlyphId,
    required List<int> spaceGlyphs,
    required List<int> wordGlyphs,
    required double scale,
    required bool kerning,
  }) {
    final List<int> combined = <int>[
      prevLastGlyphId,
      ...spaceGlyphs,
      ...wordGlyphs,
    ];
    return _font.computeLineWidthForGlyphs(combined, scale, kerning: kerning) -
        _font.computeLineWidthForGlyphs(
          <int>[prevLastGlyphId],
          scale,
          kerning: false,
        );
  }
}
