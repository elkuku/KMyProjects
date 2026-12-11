import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kmy_projects/support/app_layout.dart';
import 'package:kmy_projects/support/repo_status.dart';
import 'package:kmy_projects/support/server.dart';
import 'package:kmy_projects/support/site_info.dart';
import 'package:kmy_projects/widgets/deploy_to_server_dialog.dart';

void main() {
  late Directory repo;
  // Synchronous on purpose: testWidgets runs in fake time, where async file I/O never ends.
  setUp(() => repo = Directory.systemTemp.createTempSync('kmy-layout'));
  tearDown(() => repo.deleteSync(recursive: true));

  void touch(String rel) {
    final file = File('${repo.path}/$rel');
    file.parent.createSync(recursive: true);
    file.writeAsStringSync('x');
  }

  group('AppLayout.detect', () {
    test('composer.json at the root', () async {
      touch('composer.json');
      touch('web/composer.json');
      final layout = AppLayout.detect(repo.path);
      expect(layout.appDir, '.');
      expect(layout.isStatic, isFalse);
    });

    test('composer.json in web/ (AgentTools, KGPSDiary)', () async {
      touch('web/composer.json');
      expect(AppLayout.detect(repo.path).appDir, 'web');
    });

    test('a static site: index.html, no composer.json', () async {
      touch('index.html');
      final layout = AppLayout.detect(repo.path);
      expect(layout.isStatic, isTrue);
      expect(layout.appDir, '.');
    });

    test('nothing found or no repository: the default', () {
      expect(AppLayout.detect(repo.path).appDir, '.');
      expect(AppLayout.detect('${repo.path}/missing').isStatic, isFalse);
    });

    test('app folder input', () {
      expect(AppLayout.appDirError('web'), isNull);
      expect(AppLayout.appDirError('.'), isNull);
      expect(AppLayout.appDirError(''), isNotNull);
      expect(AppLayout.appDirError('../x'), isNotNull);
      expect(AppLayout.appDirError('/srv'), isNotNull);
    });
  });

  group('Deploy to server passes the layout to site-add', () {
    const server = Server(
        name: 'IONOS US',
        remote: 'ionos-us',
        sshHost: '74.208.197.178',
        baseUrl: 'https://74.208.197.178.sslip.io');

    Future<String> preview(WidgetTester tester,
        {bool dbDetected = false}) async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDeployToServerDialog(
              context,
              server: server,
              site: SiteInfo(url: '', name: 'AgentTools'),
              subdomain: 'agenttools',
              repoPath: repo.path,
              status: const RepoStatus(branch: 'master', uncommitted: 0),
              remotes: const [],
              dbDetected: dbDetected,
              run: (_, __, ___, {workingDirectory}) async => 0,
              push: (_, __, ___, ____) async => 0,
            ),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return tester
          .widgetList<Text>(find.byType(Text))
          .map((text) => text.data ?? '')
          .firstWhere((text) => text.contains('/usr/local/sbin/site-add'));
    }

    testWidgets('an app in web/ gets --app-dir web', (tester) async {
      touch('web/composer.json');
      final command = await preview(tester);
      expect(command, contains('--app-dir web'));
      expect(command, isNot(contains('--web-root')));
      expect(find.text('App folder'), findsOneWidget);
    });

    testWidgets('an app at the root gets neither option', (tester) async {
      touch('composer.json');
      final command = await preview(tester);
      expect(command, isNot(contains('--app-dir')));
      expect(command, isNot(contains('--web-root')));
    });

    testWidgets('a static site gets --web-root . and no database',
        (tester) async {
      touch('index.html');
      final command = await preview(tester, dbDetected: true);
      expect(command, contains('--web-root .'));
      expect(command, isNot(contains('--db')));
    });
  });
}
