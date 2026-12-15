import 'dart:io';

import 'db_backup.dart';
import 'repo_status.dart';

enum BackupKind {
  /// A database dump from a dated nightly set.
  database,

  /// The final archive `site-remove` writes before deleting a site.
  removedSite,

  /// The mirror of a site's shared files: the latest state only, no dated versions.
  files,
}

/// One backup of one database or site, on this computer or on a server.
class BackupEntry {
  final BackupKind kind;

  /// The database or site name the backup belongs to.
  final String name;

  /// The folder below the local backup folder, or the server's name.
  final String source;

  /// `YYYY-MM-DD`; empty for [BackupKind.files].
  final String date;

  /// The file name, or the folder for [BackupKind.files].
  final String file;

  /// Null when unknown: servers list their dumps without sizes.
  final int? bytes;

  /// The local path; empty for a backup on a server.
  final String path;

  const BackupEntry({
    required this.kind,
    required this.name,
    required this.source,
    required this.file,
    this.date = '',
    this.bytes,
    this.path = '',
  });

  bool get isLocal => path.isNotEmpty;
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

  Iterable<BackupEntry> get local => entries.where((e) => e.isLocal);
  Iterable<BackupEntry> get remote => entries.where((e) => !e.isLocal);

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
            source: server,
            date: dump.date,
            file: dump.file,
          ),
    ];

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

  static Future<List<BackupEntry>> scan(String folder) async {
    if (folder.trim().isEmpty) return const [];
    final root = Directory(RepoStatus.expandHome(folder.trim()));
    if (!await root.exists()) {
      throw StateError('The folder ${folder.trim()} does not exist');
    }
    final found = <BackupEntry>[];
    for (final host in await _folders(root)) {
      final source = _name(host);
      for (final (sub, kind, nameOf) in [
        ('db', BackupKind.database, databaseOf),
        (
          'removed',
          BackupKind.removedSite,
          (String file) => _removed.firstMatch(file)?[1],
        ),
      ]) {
        for (final day in await _folders(Directory('${host.path}/$sub'))) {
          final date = _name(day);
          if (!_date.hasMatch(date)) continue;
          await for (final file in day.list(followLinks: false)) {
            if (file is! File) continue;
            final name = nameOf(_name(file));
            if (name == null) continue;
            found.add(BackupEntry(
              kind: kind,
              name: name,
              source: source,
              date: date,
              file: _name(file),
              bytes: await file.length(),
              path: file.path,
            ));
          }
        }
      }
      for (final site in await _folders(Directory('${host.path}/files'))) {
        var bytes = 0;
        await for (final file
            in site.list(recursive: true, followLinks: false)) {
          if (file is File) bytes += await file.length();
        }
        found.add(BackupEntry(
          kind: BackupKind.files,
          name: _name(site),
          source: source,
          file: 'files/${_name(site)}',
          bytes: bytes,
          path: site.path,
        ));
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
