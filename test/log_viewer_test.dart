import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kmy_projects/support/log_entries.dart';
import 'package:kmy_projects/support/server.dart';
import 'package:kmy_projects/support/server_api.dart';
import 'package:kmy_projects/widgets/log_viewer_dialog.dart';

const vm = Server(
    name: 'Test VM',
    remote: 'vm',
    sshHost: 'localhost',
    sshPort: 2222,
    baseUrl: 'https://example.com');

/// The shape `server-log <site> --entries` prints.
Map<String, dynamic> entriesJson() => {
      'schema': 1,
      'site': 'shop',
      'sources': [
        '/srv/sites/shop/shared/var/log/prod.json',
        '/var/log/php8.5-fpm.log [pool shop]',
      ],
      'entries': [
        {
          'time': '2026-12-12T10:00:01',
          'level': 'CRITICAL',
          'channel': 'request',
          'message': 'Uncaught PHP Exception E: "GTFO!" at L.php line 41',
          'exception': {
            'class': 'UnexpectedValueException',
            'code': 0,
            'message': 'GTFO!',
            'file': '/srv/sites/shop/src/L.php:41',
          },
          'context': '{"route":"app_login"}',
        },
        {
          'time': '2026-12-12T09:59:00',
          'level': 'INFO',
          'channel': 'request',
          'message': 'Matched route "app_login".',
          'exception': null,
          'context': null,
        },
        {
          'time': '2026-12-12T09:58:00',
          'level': 'WARNING',
          'channel': 'php',
          'message': 'PHP Warning:  Undefined variable \$x',
          'exception': null,
          'context': null,
        },
        'not an entry',
      ],
    };

void main() {
  test('parses server-log --entries', () {
    final log = LogEntries.fromJson(entriesJson());

    expect(log.site, 'shop');
    expect(log.sources, hasLength(2));
    expect(log.entries.map((e) => e.level), ['CRITICAL', 'INFO', 'WARNING']);
    final first = log.entries.first;
    expect(first.exception?.className, 'UnexpectedValueException');
    expect(first.exception?.code, 0);
    expect(first.severity, lessThan(log.entries[1].severity));
    expect(first.plainText, '''
[2026-12-12T10:00:01] request.CRITICAL: Uncaught PHP Exception E: "GTFO!" at L.php line 41
UnexpectedValueException (code 0): GTFO! at /srv/sites/shop/src/L.php:41
Context: {"route":"app_login"}''');
    expect(() => LogEntries.fromJson({'schema': 2}), throwsFormatException);
  });

  test('runs the installed server-log for one site', () async {
    final calls = <String>[];
    final api = ServerApi(
      run: (executable, arguments, onOutput, {workingDirectory}) async {
        calls.add('$executable ${arguments.join(' ')}');
        onOutput(jsonEncode(entriesJson()));
        return 0;
      },
    );

    final log = await api.logEntries(vm, 'shop');

    expect(calls, [
      'ssh -p 2222 root@localhost /usr/local/sbin/server-log shop --entries'
    ]);
    expect(log.entries, hasLength(3));
    expect(() => api.logEntries(vm, '../etc'), throwsArgumentError);
  });

  testWidgets('filters by level and text and expands an entry',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var loads = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LogViewerDialog(
          title: 'shop on Test VM: log entries',
          load: () async {
            loads++;
            return LogEntries.fromJson(entriesJson());
          },
          initialLevels: const {'CRITICAL'},
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // Opened from the CRITICAL badge: only CRITICAL is shown.
    expect(find.text('1 of 3 entries, newest first · read from prod.json, '
            'php8.5-fpm.log [pool shop]'),
        findsOneWidget);
    expect(find.textContaining('Matched route'), findsNothing);

    await tester.tap(find.text('All 3'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Matched route'), findsOneWidget);
    expect(find.textContaining('PHP Warning'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'warning');
    await tester.pumpAndSettle();
    expect(find.textContaining('Matched route'), findsNothing);
    expect(find.textContaining('PHP Warning'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Uncaught PHP Exception'));
    await tester.pumpAndSettle();
    expect(find.text('Exception'), findsOneWidget);
    expect(find.textContaining('at /srv/sites/shop/src/L.php:41',
            findRichText: true),
        findsOneWidget);
    expect(find.text('{\n  "route": "app_login"\n}'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Copy'), findsOneWidget);

    await tester.tap(find.byTooltip('Reload'));
    await tester.pumpAndSettle();
    expect(loads, 2);
    expect(find.text('Exception'), findsNothing);
  });
}
