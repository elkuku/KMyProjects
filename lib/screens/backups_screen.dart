import 'package:flutter/material.dart';

import '../support/backup_overview.dart';
import '../support/plural.dart';
import '../support/server.dart';
import '../support/server_metrics.dart' show formatBytes;

/// The fourth main view: the backups of every project, on this computer (pulled copies),
/// on the selected KMyServer and in Backblaze B2. Read-only.
class BackupsPanel extends StatefulWidget {
  final List<BackupProject> projects;
  final String folder;

  /// The selected KMyServer; null lists the local copies only.
  final Server? server;

  final Future<List<BackupEntry>> Function(String folder) scanLocal;
  final Future<List<BackupEntry>> Function(Server server) fetchServer;

  /// The server's last upload to the cloud; null while it is not set up.
  final Future<CloudBackups?> Function(Server server) fetchCloud;

  /// Site names per project title that take a read (the git remotes), merged with
  /// [BackupProject.names].
  final Future<Map<String, Set<String>>> Function() siteNames;

  final DateTime Function() now;

  const BackupsPanel({
    super.key,
    required this.projects,
    required this.folder,
    required this.server,
    required this.scanLocal,
    required this.fetchServer,
    required this.fetchCloud,
    required this.siteNames,
    this.now = DateTime.now,
  });

  @override
  State<BackupsPanel> createState() => _BackupsPanelState();
}

class _BackupsPanelState extends State<BackupsPanel> {
  List<BackupEntry>? local;
  List<BackupEntry>? remote;
  CloudBackups? cloud;
  Map<String, Set<String>>? names;
  Object? localError;
  Object? remoteError;
  Object? cloudError;

  /// Results of an older load (before a server switch or refresh) are dropped.
  int _run = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(BackupsPanel old) {
    super.didUpdateWidget(old);
    if (old.server != widget.server ||
        old.folder != widget.folder ||
        old.projects.length != widget.projects.length) {
      _load();
    }
  }

  void _load() {
    final run = ++_run;
    local = remote = null;
    names = null;
    cloud = null;
    localError = remoteError = cloudError = null;

    void read<T>(Future<T> Function() source, void Function(T) done,
        void Function(Object) failed) {
      Future.sync(source).then((value) {
        if (mounted && run == _run) setState(() => done(value));
      }, onError: (Object error) {
        if (mounted && run == _run) setState(() => failed(error));
      });
    }

    read(() => widget.scanLocal(widget.folder), (v) => local = v,
        (e) => localError = e);
    read(widget.siteNames, (v) => names = v, (_) => names = const {});
    if (widget.server case final server?) {
      read(() => widget.fetchServer(server), (v) => remote = v,
          (e) => remoteError = e);
      read(() => widget.fetchCloud(server), (v) => cloud = v,
          (e) => cloudError = e);
    }
  }

  bool get _loading =>
      names == null ||
      (local == null && localError == null) ||
      (widget.server != null && remote == null && remoteError == null);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final (projects, others) = groupBackups([
      for (final project in widget.projects)
        BackupProject(
          title: project.title,
          names: {...project.names, ...?names?[project.title]},
        ),
    ], [
      ...?local,
      ...?remote,
      ...?cloud?.entries,
    ]);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(4),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Backups', style: theme.textTheme.titleLarge),
                          Text(
                            'This computer (${widget.folder})'
                            '${widget.server == null ? ' · select a KMyServer to see its own backups' : ' · ${widget.server!.name}'}',
                            style: muted,
                          ),
                        ],
                      ),
                    ),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    else
                      IconButton(
                        onPressed: () => setState(_load),
                        tooltip: 'Reload backups',
                        icon: const Icon(Icons.refresh),
                      ),
                  ],
                ),
              ),
              if (localError != null)
                _error(theme, 'Could not read the local backups: $localError'),
              if (remoteError != null)
                _error(theme,
                    'Could not read the backups on ${widget.server!.name}: $remoteError'),
              if (cloudError != null)
                _error(theme,
                    'Could not read the Backblaze B2 status: $cloudError'),
              if (cloud case final cloud?) _cloud(theme, cloud),
              // Without the site names a backup could show up as unlinked for a moment.
              if (names != null && (local != null || remote != null)) ...[
                for (final project in projects) _project(theme, project),
                if (others.isNotEmpty) _others(theme, others),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _error(ThemeData theme, String message) => Padding(
        padding: const EdgeInsets.all(8),
        child: SelectableText(message,
            style: TextStyle(color: theme.colorScheme.error)),
      );

  Widget _project(ThemeData theme, ProjectBackups backups) {
    final colors = theme.colorScheme;
    if (backups.entries.isEmpty) {
      return Card(
        child: ListTile(
          leading: Icon(Icons.cloud_off_outlined, color: colors.outline),
          title: Text(backups.project.title),
          subtitle: Text(_loading || localError != null || remoteError != null
              ? 'No backups found so far'
              : 'No backups'),
        ),
      );
    }
    final here = backups.at(BackupPlace.local);
    final newest = ProjectBackups.newest(here);
    // A failed or unfinished local read says nothing about the copies here.
    final bad = local != null &&
        (newest.isEmpty
            ? ProjectBackups.newest(backups.entries).isNotEmpty
            : backupIsStale(newest, widget.now()));
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: PageStorageKey('backups-${backups.project.title}'),
        shape: const Border(),
        leading: Icon(
          bad ? Icons.warning_amber : Icons.check_circle_outline,
          color: bad ? colors.error : Colors.green,
        ),
        title: Text(backups.project.title),
        subtitle: Text([
          if (local != null) _summary('This computer', here),
          if (remote != null)
            _summary(widget.server!.name, backups.at(BackupPlace.server)),
          if (cloud != null)
            _summary(CloudBackups.name, backups.at(BackupPlace.cloud)),
        ].join('\n')),
        children: [for (final entry in backups.entries) _entry(entry)],
      ),
    );
  }

  /// The state of the whole upload; what it holds per project is on the cards.
  Widget _cloud(ThemeData theme, CloudBackups cloud) {
    final stale = cloud.isStale(widget.now());
    final full = cloud.freeBytes > 0 && cloud.bytes > cloud.freeBytes * 0.8;
    final bad = stale || full;
    String two(int n) => '$n'.padLeft(2, '0');
    final at = cloud.lastOk.toLocal();
    return Card(
      child: ListTile(
        leading: Icon(bad ? Icons.warning_amber : Icons.cloud_done_outlined,
            color: bad ? theme.colorScheme.error : Colors.green),
        title: const Text(CloudBackups.name),
        subtitle: Text([
          '${stale ? 'No upload since' : 'Last upload'} '
              '${at.year}-${two(at.month)}-${two(at.day)} ${two(at.hour)}:${two(at.minute)}',
          countLabel(cloud.snapshots, 'snapshot'),
          '${formatBytes(cloud.bytes)} stored'
              '${cloud.freeBytes > 0 ? ' of ${formatBytes(cloud.freeBytes)} free' : ''}',
          'encrypted',
        ].join(' · ')),
      ),
    );
  }

  Widget _others(ThemeData theme, List<BackupEntry> entries) => Card(
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          key: const PageStorageKey('backups-others'),
          shape: const Border(),
          leading: const Icon(Icons.help_outline),
          title: const Text('Not linked to a project'),
          subtitle: Text(
            (entries.map((e) => e.name).toSet().toList()..sort()).join(', '),
          ),
          children: [for (final entry in entries) _entry(entry)],
        ),
      );

  String _summary(String place, Iterable<BackupEntry> entries) {
    final dumps = entries.where((e) => e.kind == BackupKind.database).length;
    final newest = ProjectBackups.newest(entries);
    final age = newest.isEmpty ? null : backupAgeDays(newest, widget.now());
    final bytes = entries.fold(0, (sum, e) => sum + (e.bytes ?? 0));
    return '$place: ${[
      dumps == 0
          ? 'no database backup'
          : '${countLabel(dumps, 'database backup')}, newest $newest'
              '${age == null ? '' : ' (${age <= 0 ? 'today' : '${countLabel(age, 'day')} ago'})'}',
      if (entries.any((e) => e.kind == BackupKind.files)) 'shared files',
      if (entries.any((e) => e.kind == BackupKind.removedSite))
        'removed-site archive',
      if (bytes > 0) formatBytes(bytes),
    ].join(' · ')}';
  }

  Widget _entry(BackupEntry entry) => ListTile(
        dense: true,
        leading: Icon(
            switch (entry.kind) {
              BackupKind.database => Icons.storage_outlined,
              BackupKind.removedSite => Icons.inventory_2_outlined,
              BackupKind.files => Icons.folder_outlined,
            },
            size: 20),
        title: Text(
            '${entry.date.isEmpty ? 'Latest copy' : entry.date} · ${entry.file}'),
        subtitle: Text(switch (entry.place) {
          BackupPlace.local => 'This computer · ${entry.source}',
          BackupPlace.server => 'On ${entry.source}',
          BackupPlace.cloud => '${CloudBackups.name} · ${entry.source}',
        }),
        trailing: entry.bytes == null ? null : Text(formatBytes(entry.bytes!)),
      );
}
