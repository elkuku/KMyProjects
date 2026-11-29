import 'package:flutter_test/flutter_test.dart';
import 'package:kuku_project_checker/support/panel_log.dart';

void main() {
  test('splits a Plesk log line into its parts', () {
    const raw = "[2026-11-29 04:25:08.761] ERR [panel] Failed login attempt with login 'admin'";
    final entry = parsePanelError(raw);

    expect(entry.timestamp, '2026-11-29 04:25:08.761');
    expect(entry.level, 'ERR');
    expect(entry.source, 'panel');
    expect(entry.message, "Failed login attempt with login 'admin'");
    expect(entry.raw, raw);
    expect(entry.isError, isTrue);
    expect(entry.isWarning, isFalse);
  });

  test('unstructured lines stay readable', () {
    final entry = parsePanelError('  something failed  ');
    expect(entry.message, 'something failed');
    expect(entry.timestamp, isEmpty);
    expect(entry.level, isEmpty);
  });
}
