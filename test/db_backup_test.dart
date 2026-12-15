import 'package:flutter_test/flutter_test.dart';
import 'package:kmy_projects/support/db_backup.dart';
import 'package:kmy_projects/support/server.dart';

const vm = Server(
  name: 'Test VM',
  remote: 'vm',
  sshHost: 'localhost',
  sshPort: 2222,
);

void main() {
  test('reads dated sets and rejects unsafe dump names', () async {
    final calls = <List<String>>[];
    final choices = await ServerDbBackups.fetch(
      vm,
      (executable, arguments, onOutput, {workingDirectory}) async {
        calls.add(arguments);
        onOutput(
          '{"sets":[{'
          '"date":"2026-11-26","dumps":["pg-good.dump","../bad.dump",'
          '"bad;sh.dump","pg-shop.dump"]},'
          '{"date":"not-a-date","dumps":["pg-ignored.dump"]}'
          ']}',
        );
        return 0;
      },
    );

    expect(calls, [
      [
        '-p',
        '2222',
        'root@localhost',
        '/usr/local/sbin/site-db-backups',
        'list',
      ],
    ]);
    expect(choices, [
      const DbDumpChoice(date: '2026-11-26', file: 'pg-good.dump'),
      const DbDumpChoice(date: '2026-11-26', file: 'pg-shop.dump'),
    ]);
    expect(
        choices.first.path, '/var/backups/server/db/2026-11-26/pg-good.dump');
    expect(choices.first.label, '2026-11-26 · pg-good.dump');
  });

  test('connection notices around the report are ignored', () async {
    final choices = await ServerDbBackups.fetch(
      vm,
      (executable, arguments, onOutput, {workingDirectory}) async {
        onOutput('Fontconfig error: No writable cache directories');
        onOutput('{"sets":[{"date":"2026-11-26","dumps":["pg-a.dump"]}]}');
        onOutput('Connection closed');
        return 0;
      },
    );
    expect(choices.single.file, 'pg-a.dump');
  });

  test('an empty report means no dumps', () async {
    final choices = await ServerDbBackups.fetch(
      vm,
      (_, __, onOutput, {workingDirectory}) async {
        onOutput('{"sets":[]}');
        return 0;
      },
    );
    expect(choices, isEmpty);
  });

  test('a failed read is reported', () async {
    expect(
      () => ServerDbBackups.fetch(
        vm,
        (_, __, onOutput, {workingDirectory}) async {
          onOutput('site-db-backups: denied');
          return 1;
        },
      ),
      throwsStateError,
    );
  });

  test('only the site\'s own dumps belong to it, newest first', () {
    const dumps = [
      DbDumpChoice(date: '2026-11-27', file: 'pg-atacames.dump'),
      DbDumpChoice(date: '2026-11-27', file: 'pg-shop.dump'),
      DbDumpChoice(date: '2026-11-26', file: 'pg-shop.dump'),
      DbDumpChoice(date: '2026-11-26', file: 'pg-shop-old.dump'),
    ];
    expect(DbDumpChoice.forSite(dumps, 'shop'), [dumps[1], dumps[2]]);
    expect(DbDumpChoice.defaultFor(dumps, ' shop '), dumps[1]);
    expect(DbDumpChoice.forSite(dumps, 'minicc-kuku'), isEmpty);
    expect(DbDumpChoice.defaultFor(dumps, 'minicc-kuku'), isNull);
  });
}
