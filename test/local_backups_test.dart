import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kmy_projects/support/local_backups.dart';
import 'package:kmy_projects/support/server.dart';
import 'package:kmy_projects/support/site.dart';

void main() {
  late Directory tmp;
  setUp(() async => tmp = await Directory.systemTemp.createTemp('kmy-bk'));
  tearDown(() async => tmp.delete(recursive: true));

  Future<void> dump(String rel) async {
    final file = File('${tmp.path}/$rel');
    await file.parent.create(recursive: true);
    await file.writeAsString('dump');
  }

  test('only the database\'s own dumps, newest first, across hosts', () async {
    await dump('server.elkuku.dev/db/2026-11-30/pg-admin_atacames.dump');
    await dump('server.elkuku.dev/db/2026-12-02/pg-admin_atacames.dump');
    await dump('other.host/db/2026-12-01/pg-admin_atacames.dump');
    await dump('server.elkuku.dev/db/2026-12-02/pg-admin_minicc.dump');
    await dump('server.elkuku.dev/db/2026-12-02/pg-admin_atacames-old.dump');
    await dump('server.elkuku.dev/db/not-a-date/pg-admin_atacames.dump');
    await dump('local-db-pg15/web-atacames.sql');
    await Link('${tmp.path}/server.elkuku.dev/db/2026-12-03')
        .create('${tmp.path}/server.elkuku.dev/db/2026-12-02');

    final found = await LocalDbBackups.find(tmp.path, 'admin_atacames');
    expect([
      for (final d in found) '${d.date} ${d.host}'
    ], [
      '2026-12-02 server.elkuku.dev',
      '2026-12-01 other.host',
      '2026-11-30 server.elkuku.dev',
    ]);
    expect(found.first.file, 'pg-admin_atacames.dump');
    expect(found.first.label,
        '2026-12-02 · pg-admin_atacames.dump (server.elkuku.dev)');
    expect(found.first.uploadPath,
        '/var/backups/site-import/2026-12-02/pg-admin_atacames.dump');
  });

  test('bad names, a missing folder and no match give nothing', () async {
    await dump('h/db/2026-12-02/pg-shop.dump');
    expect(await LocalDbBackups.find(tmp.path, '../shop'), isEmpty);
    expect(await LocalDbBackups.find(tmp.path, ''), isEmpty);
    expect(await LocalDbBackups.find('${tmp.path}/nope', 'shop'), isEmpty);
    expect(await LocalDbBackups.find(tmp.path, 'other'), isEmpty);
  });

  test('upload goes to root\'s upload folder over the server\'s ssh port', () {
    const server = Server(
        name: 'Test VM', remote: 'vm', sshHost: 'localhost', sshPort: 2222);
    const dump = LocalDbDump(
        host: 'h',
        date: '2026-12-02',
        file: 'pg-shop.dump',
        path: '/b/pg-shop.dump');
    expect(LocalDbBackups.uploadArgs(server, dump), [
      '-e',
      'ssh -p 2222',
      '--mkpath',
      '--chmod=D700,F600',
      '/b/pg-shop.dump',
      'root@localhost:/var/backups/site-import/2026-12-02/pg-shop.dump',
    ]);
  });

  test('backup database name: optional, validated, saved', () {
    expect(Site.backupDbError(''), isNull);
    expect(Site.backupDbError('admin_atacames'), isNull);
    expect(Site.backupDbError('a/b'), isNotNull);
    const site = Site(
        name: 'A',
        backupDb: 'admin_atacames',
        targets: [SiteTarget(name: 'x')]);
    expect(Site.fromJson(site.toJson()).backupDb, 'admin_atacames');
    expect(Site.fromJson({...site.toJson(), 'backupDb': '../x'}).backupDb, '');
    expect(site.withTargets(const []).backupDb, 'admin_atacames');
  });
}
