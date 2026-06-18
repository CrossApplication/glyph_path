import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:glyph_path/glyph_path.dart';

void main() {
  runApp(const GlyphPathDemoApp());
}

class GlyphPathDemoApp extends StatelessWidget {
  const GlyphPathDemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'glyph_path Demo',
      theme: ThemeData(colorSchemeSeed: Colors.indigo),
      home: const DemoPage(),
    );
  }
}

enum _Font {
  notoSans('NotoSans', 'assets/fonts/NotoSans-Regular.ttf'),
  notoSansJP('NotoSansJP', 'assets/fonts/NotoSansJP-Regular.ttf');

  const _Font(this.label, this.asset);
  final String label;
  final String asset;
}

enum _DrawMode { fill, stroke, both }

class DemoPage extends StatefulWidget {
  const DemoPage({super.key});

  @override
  State<DemoPage> createState() => _DemoPageState();
}

class _DemoPageState extends State<DemoPage> {
  final _controller = TextEditingController(text: 'Hello Flutter');
  final _parsers = <_Font, Font?>{};

  _Font _selectedFont = _Font.notoSans;
  Font? get _parser => _parsers[_selectedFont];

  TextPathResult? _result;
  String? _error;
  double _fontSize = 64;
  _DrawMode _drawMode = _DrawMode.fill;
  double _strokeWidth = 1.0;

  @override
  void initState() {
    super.initState();
    for (final font in _Font.values) {
      _loadFont(font);
    }
  }

  Future<void> _loadFont(_Font font) async {
    try {
      final data = await rootBundle.load(font.asset);
      _parsers[font] = Font.parse(data.buffer.asUint8List());
      if (font == _selectedFont) _generate();
    } catch (e) {
      if (font == _selectedFont) {
        setState(() => _error = 'Font load error: $e');
      }
    }
  }

  void _generate() {
    final parser = _parser;
    if (parser == null) return;
    try {
      final result = parser.generateGlyphPaths(
        _controller.text,
        fontSize: _fontSize,
      );
      setState(() {
        _result = result;
        _error = null;
      });
    } catch (e) {
      setState(() => _error = 'Render error: $e');
    }
  }

  void _switchFont(_Font font) {
    setState(() {
      _selectedFont = font;
      _result = null;
    });
    _generate();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('glyph_path Demo')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Font selector ──────────────────────────────────────
            SegmentedButton<_Font>(
              segments: [
                for (final f in _Font.values)
                  ButtonSegment(value: f, label: Text(f.label)),
              ],
              selected: {_selectedFont},
              onSelectionChanged: (s) => _switchFont(s.first),
            ),
            const SizedBox(height: 12),

            // ── Text input ─────────────────────────────────────────
            TextField(
              controller: _controller,
              decoration: const InputDecoration(
                labelText: 'Text',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => _generate(),
            ),
            const SizedBox(height: 8),

            // ── Font size ──────────────────────────────────────────
            _LabeledSlider(
              label: 'Size',
              value: _fontSize,
              min: 12,
              max: 128,
              divisions: 23,
              display: '${_fontSize.toStringAsFixed(0)} px',
              onChanged: (v) {
                setState(() => _fontSize = v);
                _generate();
              },
            ),

            // ── Draw mode ──────────────────────────────────────────
            SegmentedButton<_DrawMode>(
              segments: const [
                ButtonSegment(value: _DrawMode.fill, label: Text('Fill')),
                ButtonSegment(value: _DrawMode.stroke, label: Text('Stroke')),
                ButtonSegment(value: _DrawMode.both, label: Text('Both')),
              ],
              selected: {_drawMode},
              onSelectionChanged: (s) => setState(() => _drawMode = s.first),
            ),
            const SizedBox(height: 4),

            // ── Stroke width (visible in Stroke/Both mode) ─────────
            AnimatedOpacity(
              opacity: _drawMode == _DrawMode.fill ? 0 : 1,
              duration: const Duration(milliseconds: 150),
              child: _LabeledSlider(
                label: 'Stroke',
                value: _strokeWidth,
                min: 0.5,
                max: 8,
                divisions: 15,
                display: '${_strokeWidth.toStringAsFixed(1)} px',
                onChanged: (v) => setState(() => _strokeWidth = v),
              ),
            ),
            const SizedBox(height: 8),

            // ── Path rendering ─────────────────────────────────────
            Text('Path rendering', style: theme.textTheme.labelSmall),
            const SizedBox(height: 2),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade300),
                  borderRadius: BorderRadius.circular(8),
                  color: Colors.white,
                ),
                child: _buildCanvas(),
              ),
            ),

            // ── Debug info ─────────────────────────────────────────
            if (_result != null) ...[
              const SizedBox(height: 4),
              Text(
                'commands: ${_result!.commands.length}  '
                'unitsPerEm: ${_result!.unitsPerEm.toStringAsFixed(0)}  '
                'ascender: ${_result!.ascender.toStringAsFixed(1)}px',
                style: theme.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 8),

            // ── Text widget (reference) ────────────────────────────
            Text(
              'Text widget (${_selectedFont.label}, ${_fontSize.toStringAsFixed(0)}px)',
              style: theme.textTheme.labelSmall,
            ),
            const SizedBox(height: 2),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade300),
                  borderRadius: BorderRadius.circular(8),
                  color: Colors.white,
                ),
                child: Center(
                  child: Text(
                    _controller.text,
                    style: TextStyle(
                      fontFamily: _selectedFont == _Font.notoSans
                          ? 'NotoSans'
                          : 'NotoSansJP',
                      fontSize: _fontSize,
                      color: Colors.black,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCanvas() {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(_error!, style: const TextStyle(color: Colors.red)),
        ),
      );
    }
    if (_result == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return LayoutBuilder(
      builder: (context, constraints) => CustomPaint(
        size: constraints.biggest,
        painter: _GlyphPainter(
          result: _result!,
          drawMode: _drawMode,
          strokeWidth: _strokeWidth,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}

class _LabeledSlider extends StatelessWidget {
  const _LabeledSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.display,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String display;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(width: 44, child: Text(label)),
        Expanded(
          child: Slider(
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            label: display,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 56,
          child: Align(alignment: Alignment.centerRight, child: Text(display)),
        ),
      ],
    );
  }
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter({
    required this.result,
    required this.drawMode,
    required this.strokeWidth,
  });

  final TextPathResult result;
  final _DrawMode drawMode;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final uiPath = result.toUiPath();
    final bounds = uiPath.getBounds();
    if (bounds.isEmpty) return;

    // Path is in font-space (y grows upward, scaled to px).
    // Place the baseline so the text block (ascender..descender) is centred
    // vertically on the canvas, then flip y to convert to screen-space.
    final textHeight = result.ascender - result.descender;
    final baselineY = (size.height + textHeight) / 2 - result.ascender;
    final cx = size.width / 2 - (bounds.left + bounds.right) / 2;
    canvas.translate(cx, baselineY + result.ascender);
    canvas.scale(1, -1);

    if (drawMode == _DrawMode.fill || drawMode == _DrawMode.both) {
      canvas.drawPath(
        uiPath,
        Paint()
          ..color = Colors.black
          ..style = PaintingStyle.fill,
      );
    }
    if (drawMode == _DrawMode.stroke || drawMode == _DrawMode.both) {
      canvas.drawPath(
        uiPath,
        Paint()
          ..color = drawMode == _DrawMode.both ? Colors.red : Colors.black
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.result != result ||
      old.drawMode != drawMode ||
      old.strokeWidth != strokeWidth;
}
