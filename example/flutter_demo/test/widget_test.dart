import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_demo/main.dart';

void main() {
  testWidgets('app renders smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const GlyphPathDemoApp());
    await tester.pump();
    expect(find.text('glyph_path Demo'), findsOneWidget);
  });
}
