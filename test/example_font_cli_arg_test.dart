import 'dart:io';

import 'package:test/test.dart';

void main() {
  group('01_basic_usage.dart CLI args', () {
    test(
      'exits with code 1 and prints fonts.google.com to stderr when no args',
      () async {
        final ProcessResult result = await Process.run(
          Platform.executable,
          <String>['run', 'example/01_basic_usage.dart'],
          workingDirectory: Directory.current.path,
        );
        expect(result.exitCode, equals(1));
        expect(result.stderr.toString(), contains('fonts.google.com'));
      },
    );

    test('exits with code 0 when a valid font path is provided', () async {
      final ProcessResult result = await Process.run(
        Platform.executable,
        <String>[
          'run',
          'example/01_basic_usage.dart',
          'example/fonts/NotoSans-Regular.ttf',
        ],
        workingDirectory: Directory.current.path,
      );
      expect(result.exitCode, equals(0));
    });
  }, timeout: const Timeout(Duration(minutes: 2)));
}
