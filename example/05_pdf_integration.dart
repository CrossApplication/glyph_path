import 'dart:io';
import 'dart:typed_data';
import 'package:glyph_path/glyph_path.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

const String _fontPath = 'example/fonts/NotoSans-Regular.ttf';
const String _outputPath = 'example/05_pdf_integration.pdf';
const PdfPageFormat _pageFormat = PdfPageFormat.a4;

void main() async {
  final File fontFile = File(_fontPath);
  if (!fontFile.existsSync()) {
    stderr.writeln('Error: font not found at $_fontPath');
    exit(1);
  }

  final FontParser font = FontParser.parse(fontFile.readAsBytesSync());
  final TextPathResult result = font.generatePath('Hello PDF', fontSize: 48.0);

  final pw.Document document = pw.Document();
  document.addPage(
    pw.Page(
      pageFormat: _pageFormat,
      build: (_) => pw.CustomPaint(
        size: PdfPoint(_pageFormat.width, _pageFormat.height),
        painter: (PdfGraphics canvas, PdfPoint size) {
          _drawGlyphPath(canvas, result, originX: 72, originY: size.y - 150);
        },
      ),
    ),
  );

  final Uint8List bytes = await document.save();
  File(_outputPath).writeAsBytesSync(bytes);
  stdout.writeln('Written: $_outputPath');
}

/// Draws [result] onto [canvas] with its baseline at ([originX], [originY]).
///
/// TrueType and PDF share the same coordinate orientation (y=0 at origin,
/// increasing upward), so only a translation to the desired baseline position
/// is required — no Y-flip, unlike SVG.
///
/// [QuadTo] commands are elevated to cubic Bézier curves because
/// [PdfGraphics.curveTo] only supports cubic curves, matching the same
/// conversion that [toPdfContentStream] performs internally.
void _drawGlyphPath(
  PdfGraphics canvas,
  TextPathResult result, {
  required double originX,
  required double originY,
}) {
  double currentX = 0.0;
  double currentY = 0.0;

  for (final PathCommand cmd in result.commands) {
    switch (cmd) {
      case MoveTo(:final double x, :final double y):
        canvas.moveTo(originX + x, originY + y);
        currentX = x;
        currentY = y;
      case LineTo(:final double x, :final double y):
        canvas.lineTo(originX + x, originY + y);
        currentX = x;
        currentY = y;
      case QuadTo(:final double controlX, :final double controlY, :final double x, :final double y):
        // Degree elevation: P0=current, P1=control, P2=end
        final double cp1x = currentX + 2 / 3 * (controlX - currentX);
        final double cp1y = currentY + 2 / 3 * (controlY - currentY);
        final double cp2x = x + 2 / 3 * (controlX - x);
        final double cp2y = y + 2 / 3 * (controlY - y);
        canvas.curveTo(
          originX + cp1x, originY + cp1y,
          originX + cp2x, originY + cp2y,
          originX + x, originY + y,
        );
        currentX = x;
        currentY = y;
      case CubicTo(
          :final double control1X,
          :final double control1Y,
          :final double control2X,
          :final double control2Y,
          :final double x,
          :final double y,
        ):
        canvas.curveTo(
          originX + control1X, originY + control1Y,
          originX + control2X, originY + control2Y,
          originX + x, originY + y,
        );
        currentX = x;
        currentY = y;
      case ClosePath():
        canvas.closePath();
    }
  }

  canvas.setStrokeColor(PdfColors.black);
  canvas.setLineWidth(1.0);
  canvas.strokePath();
}
