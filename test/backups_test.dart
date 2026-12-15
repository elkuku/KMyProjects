import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kmy_projects/main.dart';
import 'package:kmy_projects/screens/backups_screen.dart';
import 'package:kmy_projects/support/app_services.dart';
import 'package:kmy_projects/support/backup_overview.dart';
import 'package:kmy_projects/support/db_backup.dart';
import 'package:kmy_projects/support/server.dart';
import 'package:kmy_projects/support/server_health.dart';
import 'package:kmy_projects/support/settings.dart';
import 'package:kmy_projects/support/site.dart';

import 'helpers.dart';

const ionos = Server(
    name: 'IONOS', remote: 'ionos', sshHost: 'h', baseUrl: 'https://x.dev');

BackupEntry dump(String name, String date, {bool local = true}) => BackupEntry(
      kind: BackupKind.database,
      name: name,
      source: local ? 'host' : 'IONOS',
      date: date,
      file: 'pg-$name.dump',
      bytes: local ? 2048 : null,
      place: local ? BackupPlace.local : BackupPlace.server,
    );

class _Sites extends Settings {
  @override
  Future<List<Site>> readSettings() async => const [
        Site(
            name: 'Shop',
            repoPath: '/repos/shop',
            githubRepo: 'https://github.com/elkuku/shop',
            backupDb: 'admin_shop',
            targets: [
              SiteTarget(name: 'IONOS', server: 'IONOS', subdomain: 's')
            ]),
      ];
}

void main() {
  test('scans databases, removed sites and shared files; skips the rest',
      () async {
    final tmp = await Directory.systemTemp.createTemp('kmy-backups');
    addTearDown(() => tmp.delete(recursive: true));
    for (final path in [
      'a/db/2026-12-15/pg-web-4e.dump',
      'a/db/2026-12-15/pg-roles.sql.gz',
      'a/db/2026-12-15/secrets.tar.gz',
      'a/db/.tmp-2026-12-16/pg-web-4e.dump',
      'a/db/2026-12-14/mariadb-minicc.sql.gz',
      'a/removed/2026-12-11/removed-my-shop-132219.tar.gz',
      'a/files/maxfielder/maxfields/1.png',
      'plesk/backup_info.xml',
    ]) {
      final file = File('${tmp.path}/$path');
      await file.parent.create(recursive: true);
      await file.writeAsString('12345');
    }
    final found = sortBackups(await LocalBackupScan.scan(tmp.path));
    expect([
      for (final e in found) '${e.kind.name} ${e.name} ${e.date}'
    ], [
      'database web-4e 2026-12-15',
      'database minicc 2026-12-14',
      'removedSite my-shop 2026-12-11',
      'files maxfielder ',
    ]);
    expect(found.every((e) => e.bytes == 5 && e.place == BackupPlace.local),
        isTrue);
    expect(LocalBackupScan.scan('${tmp.path}/nope'), throwsStateError);
  });

  test('groups by exact name and keeps unlinked backups', () {
    final (projects, others) = groupBackups(const [
      BackupProject(title: 'Shop', names: {'admin_shop', 'shop'}),
      BackupProject(title: 'Empty', names: {}),
    ], [
      dump('shop', '2026-12-14'),
      dump('admin_shop', '2026-12-15'),
      dump('shop-old', '2026-12-15'),
    ]);
    expect(projects.first.entries.map((e) => e.name), ['admin_shop', 'shop']);
    expect(projects.last.entries, isEmpty);
    expect(others.single.name, 'shop-old');
  });

  test('server dumps become entries; age counts UTC days', () {
    final entry = serverBackupEntries('IONOS',
        const [DbDumpChoice(date: '2026-12-15', file: 'pg-a.dump')]).single;
    expect((entry.name, entry.source, entry.place),
        ('a', 'IONOS', BackupPlace.server));
    final now = DateTime.utc(2026, 12, 15, 23);
    expect(backupAgeDays('2026-12-15', now), 0);
    expect(backupIsStale('2026-12-13', now), isFalse);
    expect(backupIsStale('2026-12-12', now), isTrue);
  });

  Future<void> pumpPanel(WidgetTester tester,
      {required List<BackupEntry> local,
      CloudBackups? cloud,
      Future<List<BackupEntry>> Function(Server)? fetch}) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: BackupsPanel(
          projects: const [
            BackupProject(title: 'Shop', names: {'shop'}),
            BackupProject(title: 'Static', names: {}),
          ],
          folder: '~/backups',
          server: ionos,
          scanLocal: (_) async => local,
          fetchServer: fetch ?? (_) async => [],
          fetchCloud: (_) async => cloud,
          siteNames: () async => {},
          now: () => DateTime.utc(2026, 12, 15),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  test('reads the B2 status of a server; null when there is none', () async {
    late List<String> command;
    Future<CloudBackups?> fetch(int code, List<String> output) =>
        CloudBackups.fetch(ionos, (executable, arguments, onOutput,
            {workingDirectory}) async {
          command = arguments;
          output.forEach(onOutput);
          return code;
        });

    final cloud = (await fetch(0, [
      'Fontconfig error: No writable cache directories',
      jsonEncode({
        'schema': 1,
        'lastOk': '2026-12-15T03:15:00+00:00',
        'snapshots': 3,
        'bytes': 1000,
        'freeBytes': 10000000000,
        'dumps': [
          {'date': '2026-12-15', 'file': 'pg-shop.dump', 'bytes': 6},
          {'date': '2026-12-15', 'file': 'other.txt', 'bytes': 1},
        ],
      }),
    ]))!;
    expect(command, ['root@h', '/usr/local/sbin/server-b2', 'status']);
    final entry = cloud.entries.single;
    expect((entry.name, entry.date, entry.bytes, entry.place),
        ('shop', '2026-12-15', 6, BackupPlace.cloud));
    expect(cloud.isStale(DateTime.utc(2026, 12, 16, 4)), isFalse);
    expect(cloud.isStale(DateTime.utc(2026, 12, 16, 7)), isTrue);

    expect(await fetch(0, ['{"schema":1,"lastOk":null}']), isNull);
    expect(await fetch(127, ['command not found']), isNull);
    expect(fetch(255, ['timeout']), throwsStateError);
    expect(fetch(0, ['{"schema":2}']), throwsFormatException);
  });

  testWidgets('shows the B2 upload and its copies per project', (tester) async {
    await pumpPanel(tester,
        local: [dump('shop', '2026-12-15')],
        cloud: CloudBackups(
          lastOk: DateTime.utc(2026, 12, 10),
          snapshots: 3,
          bytes: 1024,
          freeBytes: 10000000000,
          entries: const [
            BackupEntry(
                kind: BackupKind.database,
                name: 'shop',
                place: BackupPlace.cloud,
                source: 'new-server',
                date: '2026-12-10',
                file: 'pg-shop.dump'),
          ],
        ));
    expect(find.textContaining('No upload since 2026-12-'), findsOneWidget);
    expect(
        find.textContaining('Backblaze B2: 1 database backup'), findsOneWidget);
  });

  testWidgets('warns about old local copies', (tester) async {
    await pumpPanel(tester,
        local: [dump('shop', '2026-12-01')],
        fetch: (_) async => [dump('shop', '2026-12-15', local: false)]);
    expect(find.byIcon(Icons.warning_amber), findsOneWidget);
    expect(
        find.textContaining('newest 2026-12-01 (14 days ago)'), findsOneWidget);
    expect(find.textContaining('newest 2026-12-15 (today)'), findsOneWidget);
    expect(find.text('No backups'), findsOneWidget);
  });

  testWidgets('an unreachable server keeps the local list', (tester) async {
    await pumpPanel(tester,
        local: [dump('shop', '2026-12-15')],
        fetch: (_) => Future.error(StateError('timeout')));
    expect(find.textContaining('Could not read the backups on IONOS'),
        findsOneWidget);
    expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
    expect(find.text('No backups'), findsNothing);
  });

  testWidgets('the Backups view links by database name and git remote',
      (tester) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MyApp(
      preferences: TestPreferences(servers: const [ionos], active: 'IONOS'),
      services: AppServices(
        settings: _Sites(),
        openInTargets: const [],
        fetchInfo: (_) => Future.error('offline'),
        checkRepo: (_, __) => Future.error('none'),
        readLocal: (_) => Future.error('none'),
        fetchServerHealth: (_) async =>
            ServerHealth.fromJson({'schema': 1, 'host': 'h'}),
        listRemotes: (_) async =>
            [('ionos', 'web-shop@h:/srv/sites/web-shop/repo.git')],
        scanLocalBackups: (_) async =>
            [dump('admin_shop', '2026-12-11'), dump('stray', '2026-12-11')],
        fetchCloudBackups: (_) async => null,
        fetchServerBackups: (_) async =>
            [dump('web-shop', '2026-12-15', local: false)],
      ),
    ));
    await tester.pumpAndSettle();
    await showView(tester, MainView.backups);
    expect(find.textContaining('This computer: 1 database backup'),
        findsOneWidget);
    expect(find.textContaining('IONOS: 1 database backup'), findsOneWidget);
    expect(find.text('Not linked to a project'), findsOneWidget);
    await tester.tap(find.text('Shop'));
    await tester.pumpAndSettle();
    expect(find.text('2026-12-15 · pg-web-shop.dump'), findsOneWidget);
    expect(find.text('2026-12-11 · pg-admin_shop.dump'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
