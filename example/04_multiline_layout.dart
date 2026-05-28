import 'dart:io';
import 'package:glyph_path/glyph_path.dart';
import 'utils.dart';

const String _outputPath = 'example/04_multiline_layout.svg';
const double _fontSize = 36.0;
const double _maxWidth = 400.0;
const double _sectionGap = 40.0;

const String _sampleText =
    'The quick brown fox jumps over the lazy dog. '
    'Pack my box with five dozen liquor jugs.';

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln(
      'Usage: dart run example/04_multiline_layout.dart <font.ttf>\n'
      '  <font.ttf>  Path to a TrueType/OpenType font file.\n'
      '              Free fonts: https://fonts.google.com  (download *.ttf)\n'
      '                          https://notofonts.github.io',
    );
    exit(1);
  }

  final File fontFile = File(args[0]);
  if (!fontFile.existsSync()) {
    stderr.writeln('Error: font not found at ${args[0]}');
    exit(1);
  }

  final FontParser font = FontParser.parse(fontFile.readAsBytesSync());
  final TextLayout engine = TextLayout(font);

  final TextLayoutResult left = engine.layout(
    _sampleText,
    fontSize: _fontSize,
    maxWidth: _maxWidth,
    alignment: TextAlign.left,
  );
  final TextLayoutResult center = engine.layout(
    _sampleText,
    fontSize: _fontSize,
    maxWidth: _maxWidth,
    alignment: TextAlign.center,
  );
  final TextLayoutResult right = engine.layout(
    _sampleText,
    fontSize: _fontSize,
    maxWidth: _maxWidth,
    alignment: TextAlign.right,
  );

  final TextLayoutResult combined = _mergeLayouts(<TextLayoutResult>[
    left,
    center,
    right,
  ], gap: _sectionGap);
  writeSvgFromLayout(_outputPath, combined);
  stdout.writeln('Written: $_outputPath');
}

/// Merges multiple [TextLayoutResult] objects into one by stacking them
/// vertically with [gap] units of space between each section.
TextLayoutResult _mergeLayouts(
  List<TextLayoutResult> results, {
  double gap = 40.0,
}) {
  final List<TextLineResult> merged = <TextLineResult>[];
  double yOffset = 0.0;
  for (final TextLayoutResult r in results) {
    for (final TextLineResult line in r.lines) {
      merged.add(
        TextLineResult(
          glyphs: line.glyphs,
          alignmentOffset: line.alignmentOffset,
          baselineY: line.baselineY + yOffset,
          lineWidth: line.lineWidth,
        ),
      );
    }
    yOffset += r.totalHeight + gap;
  }
  final TextLayoutResult first = results.first;
  return TextLayoutResult(
    lines: merged,
    totalHeight: yOffset - gap,
    unitsPerEm: first.unitsPerEm,
    ascender: first.ascender,
    descender: first.descender,
    alignment: TextAlign.left,
  );
}
