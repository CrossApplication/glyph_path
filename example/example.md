# Examples

Here are several examples demonstrating how to use the `glyph_path` package.

* [01 Basic Usage](01_basic_usage.dart) - Demonstrates the fundamental usage of retrieving glyph paths for a string of text.
* [02 SVG Export](02_svg_export.dart) - Shows how to export glyph paths as SVG files, including Latin and CJK fonts.
* [03 PDF Content Stream](03_pdf_content_stream.dart) - Explains how to generate a PDF content stream from glyph paths.
* [04 Multiline Layout](04_multiline_layout.dart) - Demonstrates laying out wrapped, multiline text and exporting it to SVG.
* [05 JSON Export](05_json_export.dart) - Shows how to export path data to JSON format.
* [06 Flutter Canvas](06_flutter_canvas.dart) - Demonstrates rendering glyph paths onto a Flutter `Canvas`.

Examples 01-05 can be run directly with `dart run example/<file>.dart`, passing one or more font file paths as arguments (02 takes two: a Latin font and a CJK font). See the usage message printed by each file for the exact arguments it expects. Example 06 depends on the Flutter SDK and must be copied into a Flutter project to run.
