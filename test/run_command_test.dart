import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kmy_projects/support/deployer.dart';

void main() {
  test('a command that waits for input gets end-of-input instead of hanging',
      () async {
    final lines = <String>[];
    final exitCode = await runCommand(
      'bash',
      ['-c', 'read -r answer || echo eof'],
      lines.add,
      timeout: const Duration(seconds: 10),
    );
    expect(exitCode, 0);
    expect(lines, ['eof']);
  });

  test('a command past its timeout is stopped with a TimeoutException',
      () async {
    final watch = Stopwatch()..start();
    await expectLater(
      runCommand('sleep', ['30'], (_) {},
          timeout: const Duration(milliseconds: 300)),
      throwsA(isA<TimeoutException>()),
    );
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
  });

  test('a background process holding the output does not block the result',
      () async {
    final watch = Stopwatch()..start();
    final exitCode =
        await runCommand('bash', ['-c', 'echo done; sleep 20 &'], (_) {});
    expect(exitCode, 0);
    expect(watch.elapsed, lessThan(const Duration(seconds: 10)));
  });
}
