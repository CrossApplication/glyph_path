// This file is intended to be copied into a Flutter project and run as part
// of a Flutter application. It cannot be executed with `dart run` because it
// depends on the Flutter SDK (dart:ui, package:flutter).
//
// Prerequisites in your Flutter project's pubspec.yaml:
//   dependencies:
//     glyph_path: ^1.0.0
//
// Place a .ttf font file in your assets folder and declare it:
//   flutter:
//     assets:
//       - assets/fonts/MyFont.ttf

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:glyph_path/glyph_path.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: const GlyphPathView(
            fontAsset: 'assets/fonts/MyFont.ttf',
            text: 'Hello Flutter',
            fontSize: 64.0,
          ),
        ),
      ),
    );
  }
}

class GlyphPathView extends StatefulWidget {
  const GlyphPathView({
    super.key,
    required this.fontAsset,
    required this.text,
    required this.fontSize,
  });

  final String fontAsset;
  final String text;
  final double fontSize;

  @override
  State<GlyphPathView> createState() => _GlyphPathViewState();
}

class _GlyphPathViewState extends State<GlyphPathView> {
  late final Future<TextPathResult> _pathFuture;

  @override
  void initState() {
    super.initState();
    _pathFuture = _loadPath();
  }

  Future<TextPathResult> _loadPath() async {
    final ByteData data = await rootBundle.load(widget.fontAsset);
    final Uint8List bytes = data.buffer.asUint8List();
    final Font font = Font.parse(bytes);
    return font.generateGlyphPaths(widget.text, fontSize: widget.fontSize);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<TextPathResult>(
      future: _pathFuture,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Text('Error: ${snapshot.error}');
        }
        if (!snapshot.hasData) {
          return const CircularProgressIndicator();
        }
        return CustomPaint(
          size: const Size(400, 120),
          painter: GlyphPainter(result: snapshot.data!),
        );
      },
    );
  }
}

class GlyphPainter extends CustomPainter {
  const GlyphPainter({required this.result});

  final TextPathResult result;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.fill;

    // Flip y-axis: font coordinates grow upward, Canvas grows downward.
    canvas.translate(0, size.height);
    canvas.scale(1, -1);

    canvas.drawPath(result.toUiPath(), paint);
  }

  @override
  bool shouldRepaint(GlyphPainter oldDelegate) => oldDelegate.result != result;
}
