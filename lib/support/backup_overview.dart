import 'dart:convert';
import 'dart:io';

import 'db_backup.dart';
import 'deployer.dart' show RunFunction;
import 'repo_status.dart';
import 'server.dart';

enum BackupKind {
  /// A database dump from a dated nightly set.
  database,

  /// The final archive `site-remove` writes before deleting a site.
  removedSite,

  /// The mirror of a site's shared files: the latest state only, no dated versions.
  files,
}

/// Where a backup is.
enum BackupPlace { local, server, cloud }

/// One backup of one database or site, on this computer, on a server or in the cloud.
class BackupEntry {
  final BackupKind kind;

  /// The database or site name the backup belongs to.
  final String name;

  final BackupPlace place;

  /// The folder below the local backup folder, or the server's name.
  final String source;

  /// `YYYY-MM-DD`; empty for [BackupKind.files].
  final String date;

  /// The file name, or the folder for [BackupKind.files].
  final String file;

  /// Null when unknown: servers list their dumps without sizes.
  final int? bytes;

  const BackupEntry({
    required this.kind,
    required this.name,
    required this.source,
    required this.file,
    this.date = '',
    this.place = BackupPlace.local,
    this.bytes,
  });
}

/// A project with the exact names its backups can have: the backup database name and
/// its site names on the servers. Never guessed from the project's title.
class BackupProject {
  final String title;
  final Set<String> names;

  const BackupProject({required this.title, required this.names});
}

/// The backups of one project, newest first (undated file mirrors last).
class ProjectBackups {
  final BackupProject project;
  final List<BackupEntry> entries;

  ProjectBackups(this.project, Iterable<BackupEntry> entries)
      : entries = sortBackups(entries);

  Iterable<BackupEntry> at(BackupPlace place) =>
      entries.where((e) => e.place == place);

  /// The date of the newest database dump in [entries]; empty without one.
  static String newest(Iterable<BackupEntry> entries) => entries
      .where((e) => e.kind == BackupKind.database)
      .fold('', (best, e) => e.date.compareTo(best) > 0 ? e.date : best);
}

List<BackupEntry> sortBackups(Iterable<BackupEntry> entries) => entries.toList()
  ..sort((a, b) {
    final byDate = b.date.compareTo(a.date);
    if (byDate != 0) return byDate;
    final bySource = a.source.compareTo(b.source);
    return bySource != 0 ? bySource : a.file.compareTo(b.file);
  });

/// Every project with its backups (projects without any included), and the backups no
/// project claims.
(List<ProjectBackups>, List<BackupEntry>) groupBackups(
    List<BackupProject> projects, List<BackupEntry> entries) {
  final claimed = {for (final project in projects) ...project.names};
  return (
    [
      for (final project in projects)
        ProjectBackups(
            project, entries.where((e) => project.names.contains(e.name))),
    ],
    sortBackups(entries.where((e) => !claimed.contains(e.name))),
  );
}

/// Whole days from a backup's [date] to [now]; null for an invalid date. Servers date
/// their sets in UTC, so both sides are compared as UTC days.
int? backupAgeDays(String date, DateTime now) {
  final day = DateTime.tryParse('${date}T00:00:00Z');
  if (day == null) return null;
  final utc = now.toUtc();
  return DateTime.utc(utc.year, utc.month, utc.day).difference(day).inDays;
}

/// Sets are nightly and pulled during the next day, so a two-day-old copy can be normal.
bool backupIsStale(String date, DateTime now) =>
    (backupAgeDays(date, now) ?? 999) > 2;

/// Server dumps as overview entries.
List<BackupEntry> serverBackupEntries(
        String server, List<DbDumpChoice> dumps) =>
    [
      for (final dump in dumps)
        if (LocalBackupScan.databaseOf(dump.file) case final String name?)
          BackupEntry(
            kind: BackupKind.database,
            name: name,
            place: BackupPlace.server,
            source: server,
            date: dump.date,
            file: dump.file,
          ),
    ];

/// What a KMyServer last uploaded to Backblaze B2 (`server-b2`): its encrypted copy of the
/// nightly database dumps, as listed by the newest snapshot itself.
class CloudBackups {
  static const name = 'Backblaze B2';

  final DateTime lastOk;
  final int snapshots;
  final int bytes;

  /// The free allowance.
  final int freeBytes;
  final List<BackupEntry> entries;

  const CloudBackups({
    required this.lastOk,
    required this.snapshots,
    required this.bytes,
    required this.freeBytes,
    required this.entries,
  });

  /// The server uploads every night.
  bool isStale(DateTime now) => now.difference(lastOk).inHours > 26;

  /// Null while the upload is not set up (`lastOk` is null).
  static CloudBackups? fromJson(Map<String, dynamic> json, String server) {
    if (json['schema'] != 1) {
      throw const FormatException('Unknown server-b2 status');
    }
    final lastOk = json['lastOk'];
    if (lastOk is! String) return null;
    int number(Object? value) => value is num ? value.toInt() : 0;
    return CloudBackups(
      lastOk: DateTime.parse(lastOk),
      snapshots: number(json['snapshots']),
      bytes: number(json['bytes']),
      freeBytes: number(json['freeBytes']),
      entries: [
        for (final item in json['dumps'] as List? ?? const [])
          if (item case {'date': final String date, 'file': final String file})
            if (LocalBackupScan.databaseOf(file) case final String name?)
              BackupEntry(
                kind: BackupKind.database,
                name: name,
                place: BackupPlace.cloud,
                source: server,
                date: date,
                file: file,
                bytes: number(item['bytes']),
              ),
      ],
    );
  }

  /// Runs the fixed, read-only `server-b2 status` as root on [server]. Null when it is not
  /// installed (exit 127) or not set up.
  static Future<CloudBackups?> fetch(Server server, RunFunction run) async {
    final lines = <String>[];
    final code = await run(
      'ssh',
      server.sshArgs('root', ['/usr/local/sbin/server-b2', 'status']),
      lines.add,
    );
    if (code == 127) return null;
    if (code != 0) {
      throw StateError('server-b2 failed (exit $code)\n${lines.join('\n')}');
    }
    // ssh notices are merged into the output; the status itself is one line.
    final report =
        lines.where((line) => line.startsWith('{"schema":')).firstOrNull;
    if (report == null) {
      throw FormatException('No server-b2 status', lines.join('\n'));
    }
    return fromJson(jsonDecode(report) as Map<String, dynamic>, server.name);
  }
}

/// Lists every backup below the local backup folder:
/// `<host>/db/<date>/`, `<host>/removed/<date>/` and `<host>/files/<site>/`.
class LocalBackupScan {
  static final _date = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  static final _postgres = RegExp(r'^pg-([A-Za-z0-9_.-]+)\.dump$');
  static final _mariadb = RegExp(r'^mariadb-([A-Za-z0-9_.-]+)\.sql\.gz$');
  // site-remove: removed-<site>-<time>.tar.gz
  static final _removed =
      RegExp(r'^removed-([a-z][a-z0-9-]*?)-[0-9].*\.tar\.gz$');

  /// The database a dump file holds; null for other files (roles, secrets).
  static String? databaseOf(String file) =>
      (_postgres.firstMatch(file) ?? _mariadb.firstMatch(file))?[1];

  /// The backup at `<host>/db|removed/<date>/<file>` or `<host>/files/<site>`; null for
  /// anything else.
  static BackupEntry? classify(List<String> path, {int? bytes}) {
    switch (path) {
      case [final host, 'files', final site]:
        return BackupEntry(
            kind: BackupKind.files,
            name: site,
            source: host,
            file: 'files/$site',
            bytes: bytes);
      case [final host, 'db' || 'removed', final date, final file]
          when _date.hasMatch(date):
        final removed = path[1] == 'removed';
        final name =
            removed ? _removed.firstMatch(file)?.group(1) : databaseOf(file);
        if (name == null) return null;
        return BackupEntry(
            kind: removed ? BackupKind.removedSite : BackupKind.database,
            name: name,
            source: host,
            date: date,
            file: file,
            bytes: bytes);
    }
    return null;
  }

  static Future<List<BackupEntry>> scan(String folder) async {
    if (folder.trim().isEmpty) return const [];
    final root = Directory(RepoStatus.expandHome(folder.trim()));
    if (!await root.exists()) {
      throw StateError('The folder ${folder.trim()} does not exist');
    }
    final found = <BackupEntry>[];
    for (final host in await _folders(root)) {
      final source = _name(host);
      for (final sub in const ['db', 'removed']) {
        for (final day in await _folders(Directory('${host.path}/$sub'))) {
          await for (final file in day.list(followLinks: false)) {
            if (file is! File) continue;
            final entry = classify([source, sub, _name(day), _name(file)],
                bytes: await file.length());
            if (entry != null) found.add(entry);
          }
        }
      }
      for (final site in await _folders(Directory('${host.path}/files'))) {
        var bytes = 0;
        await for (final file
            in site.list(recursive: true, followLinks: false)) {
          if (file is File) bytes += await file.length();
        }
        found.add(classify([source, 'files', _name(site)], bytes: bytes)!);
      }
    }
    return found;
  }

  static Future<List<Directory>> _folders(Directory parent) async {
    if (!await parent.exists()) return const [];
    return [
      await for (final entry in parent.list(followLinks: false))
        if (entry is Directory) entry,
    ];
  }

  static String _name(FileSystemEntity entity) =>
      entity.uri.pathSegments.where((s) => s.isNotEmpty).last;
}
