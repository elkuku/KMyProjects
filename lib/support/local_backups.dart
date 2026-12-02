import 'dart:io';

import 'repo_status.dart';
import 'server.dart';

/// One PostgreSQL dump in the workstation's local backups:
/// `<folder>/<host>/db/<date>/pg-<name>.dump`, as pulled by `pull-server-backup.sh`.
class LocalDbDump {
  /// The server the backup was pulled from (the folder under the backup folder).
  final String host;
  final String date;
  final String file;

  /// Absolute local path.
  final String path;

  const LocalDbDump({
    required this.host,
    required this.date,
    required this.file,
    required this.path,
  });

  String get label => '$date · $file ($host)';

  /// Where the desktop app uploads it on a KMyServer; `site-db-import` accepts this
  /// folder and deletes the upload after a successful import.
  String get uploadPath => '${LocalDbBackups.uploadBase}/$date/$file';

  @override
  bool operator ==(Object other) =>
      other is LocalDbDump && other.path == path;

  @override
  int get hashCode => path.hashCode;
}

/// Finds a project's dumps in the local backup folder (an app-wide setting).
class LocalDbBackups {
  static const defaultFolder = '~/Backups';
  static const uploadBase = '/var/backups/site-import';

  static final RegExp _date = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  static final RegExp _name = RegExp(r'^[A-Za-z0-9_.-]{1,63}$');

  /// The dumps of database [name] only (`pg-<name>.dump`), newest first. Another
  /// database's dump is never returned. Symlinks are skipped.
  static Future<List<LocalDbDump>> find(String folder, String name) async {
    name = name.trim();
    if (!_name.hasMatch(name) || folder.trim().isEmpty) return const [];
    final root = Directory(RepoStatus.expandHome(folder.trim()));
    if (!await root.exists()) return const [];

    final file = 'pg-$name.dump';
    final found = <LocalDbDump>[];
    await for (final host in root.list(followLinks: false)) {
      if (host is! Directory) continue;
      final db = Directory('${host.path}/db');
      if (!await db.exists()) continue;
      await for (final day in db.list(followLinks: false)) {
        final date = day.uri.pathSegments.where((s) => s.isNotEmpty).last;
        if (day is! Directory || !_date.hasMatch(date)) continue;
        final dump = File('${day.path}/$file');
        if (await FileSystemEntity.type(dump.path, followLinks: false) !=
            FileSystemEntityType.file) {
          continue;
        }
        found.add(LocalDbDump(
          host: host.uri.pathSegments.where((s) => s.isNotEmpty).last,
          date: date,
          file: file,
          path: dump.path,
        ));
      }
    }
    found.sort((a, b) {
      final byDate = b.date.compareTo(a.date);
      return byDate != 0 ? byDate : a.host.compareTo(b.host);
    });
    return found;
  }

  /// `rsync` arguments that upload [dump] to [server] as root, into
  /// [LocalDbDump.uploadPath] (folders are created, readable by root only).
  static List<String> uploadArgs(Server server, LocalDbDump dump) => [
        '-e',
        server.sshPort == null ? 'ssh' : 'ssh -p ${server.sshPort}',
        '--mkpath',
        '--chmod=D700,F600',
        dump.path,
        'root@${server.sshHost}:${dump.uploadPath}',
      ];
}
