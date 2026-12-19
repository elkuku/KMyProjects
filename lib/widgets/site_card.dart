import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:url_launcher/link.dart';
import 'package:url_launcher/url_launcher.dart' show launchUrl;

import '../support/project_id_check.dart';
import '../support/local_server.dart';
import '../support/local_versions.dart';
import '../support/plural.dart';
import '../support/repo_status.dart';
import '../support/server_health.dart' show CriticalEntry, SiteHealth, SiteStorage;
import '../support/server_metrics.dart' show formatBytes;
import '../support/site.dart' show Site;
import '../support/site_info.dart';
import '../support/version_check.dart'
    show
        OutdatedAsset,
        OutdatedPackage,
        OutdatedRecipe,
        ProjectVersion,
        ProjectVersionStatus,
        SecurityAdvisory;
import 'repo_status_text.dart';
import 'undeployed_commits.dart';
import 'site_row_action.dart'
    show SiteActionBar, SiteActionPlace, SiteRowAction;

/// A KMyServer report for one environment of a project.
class SiteServerHealth {
  final String server;
  final SiteHealth health;

  /// Opens the site's parsed log on this server, showing [levels] (null: all); null when
  /// the server can't provide one (e.g. Plesk).
  final void Function(Set<String>? levels)? openLog;

  const SiteServerHealth(
      {required this.server, required this.health, this.openLog});
}

/// One project row: name, server badges and the common buttons. Versions and
/// repository details are hidden until the row is expanded.
class SiteCard extends StatefulWidget {
  final SiteInfo site;

  /// Allowlisted actions; only [SiteActionPlace.header] ones are shown collapsed.
  final List<SiteRowAction> actions;

  /// Overflow menu, reserved for the Open in… actions.
  final Widget? openInMenu;

  /// Shown on the left, to drag the site to another place in the list.
  final Widget? dragHandle;

  /// Opens the changes of the local repository; null if there is none.
  final VoidCallback? onTap;

  /// Deploys the site; null if it has no local repository.
  final void Function(RepoStatus status)? onDeploy;

  /// What each KMyServer reports about this project's environments there.
  final List<SiteServerHealth> serverHealths;

  /// Reads the local dev server state; null without a local repository.
  final LocalServerStatusReader? localServerStatus;

  /// Runs the project's fixed `bin/start` or `bin/stop` script.
  final Future<void> Function(LocalServerAction action)? onLocalServerAction;

  /// The committed `project_id` check; null when there is no local repository.
  final ProjectIdStatus? projectId;

  const SiteCard({
    super.key,
    required this.site,
    this.actions = const [],
    this.openInMenu,
    this.dragHandle,
    this.onTap,
    this.onDeploy,
    this.serverHealths = const [],
    this.localServerStatus,
    this.onLocalServerAction,
    this.projectId,
  });

  @override
  State<SiteCard> createState() => _SiteCardState();
}

class _SiteCardState extends State<SiteCard> {
  bool expanded = false;

  /// The local dev server's state, shared by the Project group's badge and the
  /// Start/Stop/Open buttons in the action bar; read when the details open.
  Future<LocalServerStatus>? _localStatus;
  bool _localBusy = false;

  Future<LocalServerStatus>? get _local {
    final reader = widget.localServerStatus;
    if (reader == null) return null;
    return _localStatus ??= reader();
  }

  Future<void> _runLocal(LocalServerAction action) async {
    if (_localBusy) return;
    setState(() => _localBusy = true);
    try {
      await widget.onLocalServerAction?.call(action);
    } finally {
      if (mounted) {
        setState(() {
          _localStatus = widget.localServerStatus?.call();
          _localBusy = false;
        });
      }
    }
  }

  /// Start or Stop, and Open while it runs: the project's local dev server.
  List<SiteRowAction> _localActions(LocalServerStatus status) {
    final run = widget.onLocalServerAction;
    final url = status.url ?? widget.site.url;
    return [
      if (status.canStart && !status.running)
        SiteRowAction(
          Icons.play_arrow,
          _localBusy ? 'Starting local server…' : 'Start local server',
          _localBusy || run == null
              ? null
              : () => _runLocal(LocalServerAction.start),
          place: SiteActionPlace.details,
          filled: true,
        ),
      if (status.canStop && status.running)
        SiteRowAction(
          Icons.stop,
          _localBusy ? 'Stopping local server…' : 'Stop local server',
          _localBusy || run == null
              ? null
              : () => _runLocal(LocalServerAction.stop),
          place: SiteActionPlace.details,
          filled: true,
        ),
      if (status.running && url.isNotEmpty)
        SiteRowAction(
          Icons.open_in_new,
          'Open local site',
          () => launchUrl(Uri.parse(url)),
          place: SiteActionPlace.details,
          filled: true,
        ),
    ];
  }

  /// The details' action bar: deploy/fix actions first, then the local
  /// server's, then the rest (destructive ones are placed apart by the bar).
  Widget _actionBar(List<SiteRowAction> actions, List<SiteRowAction> local) {
    final all = [
      ...actions.where((action) => action.prominent),
      ...local,
      ...actions.where((action) => !action.prominent),
    ];
    if (all.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SiteActionBar(actions: all),
        const Divider(height: 28),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final header = widget.actions
        .where((action) => action.place == SiteActionPlace.header)
        .toList();

    // A project without an environment on the selected server is still useful,
    // but visibly in the background. "Deploy to this server" stays fully opaque.
    return Opacity(
      opacity: widget.site.onSelectedServer == false ? 0.55 : 1,
      child: Card(
        margin: const EdgeInsets.fromLTRB(12, 2, 12, 2),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          // Clicking the row shows its details; changes and deploy stay buttons.
          onTap: () => setState(() => expanded = !expanded),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                    widget.dragHandle == null ? 10 : 2, 3, 4, 3),
                child: Row(
                  children: [
                    if (widget.dragHandle != null) ...[
                      widget.dragHandle!,
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            if (!expanded &&
                                widget.localServerStatus != null) ...[
                              _LocalServerBadge(
                                status: widget.localServerStatus!,
                                fallbackUrl: widget.site.url,
                              ),
                              const SizedBox(width: 4),
                            ],
                            ..._title(context),
                            const SizedBox(width: 6),
                            ..._headerBadges(context),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      fit: FlexFit.loose,
                      child: SiteActionBar(actions: header, compact: true),
                    ),
                    if (widget.site.repoStatus != null) ...[
                      const SizedBox(width: 4),
                      _Actions(
                        status: widget.site.repoStatus!,
                        onShowChanges: widget.onTap,
                        onDeploy: widget.onDeploy,
                        compact: true,
                      ),
                    ],
                    const SizedBox(width: 2),
                    IconButton(
                      tooltip: expanded ? 'Hide details' : 'Show details',
                      icon: Icon(
                          expanded ? Icons.expand_less : Icons.expand_more,
                          size: 18),
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                          minWidth: 28, minHeight: 28, maxHeight: 28),
                      onPressed: () => setState(() => expanded = !expanded),
                    ),
                    if (widget.openInMenu != null) widget.openInMenu!,
                  ],
                ),
              ),
              if (expanded) ...[
                const Divider(height: 1),
                _details(context),
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _title(BuildContext context) {
    final theme = Theme.of(context);

    return [
      Text(
        widget.site.name,
        style:
            theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        overflow: TextOverflow.ellipsis,
      ),
    ];
  }

  /// The icons shown beside the title in the collapsed row. They are kept in
  /// one line: the parent [Wrap] puts them beside the title, not under it.
  List<Widget> _headerBadges(BuildContext context) {
    if (expanded) return const [];

    final badges = <Widget>[];
    if (!widget.site.isComplete) {
      badges.add(_IncompleteBanner(
        fields: widget.site.site?.missingRequiredFields ??
            const ['required fields'],
        iconOnly: true,
      ));
    }
    final projectId = widget.projectId;
    if (projectId != null && !projectId.ok) {
      badges.add(_ProjectIdBadge(status: projectId, iconOnly: true));
    }
    for (final health in widget.serverHealths) {
      // With several servers the icons alone are ambiguous, so each group starts
      // with its server's name, as in the expanded details.
      if (widget.serverHealths.length > 1) {
        final theme = Theme.of(context);
        badges.add(Padding(
          padding: const EdgeInsets.only(left: 2, right: 1),
          child: Text(
            health.server,
            style: theme.textTheme.labelSmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ));
      }
      badges.addAll(serverStatusBadges(context, health.health,
          compact: true, openLog: health.openLog));
    }
    if (widget.site.versionChecking) {
      badges.add(const Tooltip(
        message: 'Checking versions and advisories…',
        child: _VersionSpinner(),
      ));
    } else if (widget.site.versionCheck case final check?) {
      badges.addAll(versionCheckBadges(context, check, iconOnly: true));
    }
    return badges;
  }

  Widget _status(BuildContext context) => DefaultTextStyle.merge(
        style: Theme.of(context).textTheme.bodyMedium,
        child: RepoStatusText(status: widget.site.repoStatus!),
      );

  /// The server name is a small label in front of its badges, so the same site
  /// on two servers can be told apart. Collapsed rows show icons here; expanded
  /// rows show the labelled badges in the details instead.
  Widget _serverStatuses(BuildContext context, {required bool iconOnly}) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final entry in widget.serverHealths) ...[
          if (widget.serverHealths.length > 1)
            Text(
              entry.server,
              style: theme.textTheme.labelSmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ServerSiteStatus(
              health: entry.health, compact: iconOnly, openLog: entry.openLog),
        ],
      ],
    );
  }

  Widget _details(BuildContext context) {
    final actions = widget.actions
        .where((action) => action.place == SiteActionPlace.details)
        .toList();
    final check = widget.site.versionCheck;
    final composer = check != null && check.hasComposer;

    final projectRows = <Widget>[
      if (widget.site.projectId.isNotEmpty)
        _DetailRow(label: 'Project ID', value: widget.site.projectId),
      if (widget.site.url.isNotEmpty)
        _LinkDetailRow(label: 'Address', url: widget.site.url),
      if (composer && check.repoPath.isNotEmpty)
        _DetailRow(label: 'Local repo', value: check.repoPath),
      if (composer && check.phpConstraint != null)
        _DetailRow(label: 'PHP constraint', value: check.phpConstraint!),
      if (widget.site.repoStatus != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: _status(context),
        ),
      if (_local case final local?) _LocalServerStatusBadge(status: local),
    ];
    final project = projectRows.isEmpty
        ? null
        : _DetailSection(title: 'Project', children: projectRows);
    final versions = _DetailSection(
      title: 'Versions & checks',
      children: [
        _Versions(site: widget.site),
        if (widget.site.versionChecking)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Tooltip(
              message: 'Checking versions and advisories…',
              child: _VersionSpinner(),
            ),
          )
        else if (check != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _VersionCheckDetails(check: check, lists: false),
          ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!widget.site.isComplete) ...[
            _IncompleteBanner(
              fields: widget.site.site?.missingRequiredFields ??
                  const ['required fields'],
            ),
            const SizedBox(height: 12),
          ],
          if (widget.projectId case final projectId? when !projectId.ok) ...[
            _ProjectIdBadge(status: projectId),
            const SizedBox(height: 12),
          ],
          // What can be done comes first; the information follows, grouped.
          if (_local case final local?)
            FutureBuilder<LocalServerStatus>(
              future: local,
              builder: (context, snapshot) => _actionBar(actions,
                  snapshot.hasData ? _localActions(snapshot.data!) : const []),
            )
          else
            _actionBar(actions, const []),
          LayoutBuilder(builder: (context, constraints) {
            if (project == null) return versions;
            if (constraints.maxWidth < 600) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [project, versions],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: project),
                const SizedBox(width: 28),
                Expanded(child: versions),
              ],
            );
          }),
          if (widget.serverHealths.isNotEmpty)
            _DetailSection(
              title: 'Server status',
              children: [
                _serverStatuses(context, iconOnly: false),
                _RemoteCodeComparison(
                  site: widget.site,
                  healths: widget.serverHealths,
                ),
              ],
            ),
          if (composer && check.hasUpdateLists)
            _DetailSection(
              title: 'Updates',
              children: [_VersionCheckDetails(check: check, summary: false)],
            ),
        ],
      ),
    );
  }
}

/// The badges a server report contributes. Shared by the expanded status block and
/// the collapsed header, where they join the version icons on one line.
List<InfoBadge> serverStatusBadges(BuildContext context, SiteHealth health,
    {required bool compact, void Function(Set<String>? levels)? openLog}) {
  final colors = Theme.of(context).colorScheme;
  final error = (colors.errorContainer, colors.onErrorContainer);
  final warning = _warningColors(context);

  final httpOk = health.http >= 200 && health.http < 400;
  final deploy = health.deploy;
  final deployColors = switch (deploy.state) {
    'ok' => null,
    'failed' => error,
    'running' => warning,
    _ => warning,
  };

  return [
    InfoBadge(
      icon: Icons.public,
      text: health.http == 0 ? 'offline' : 'HTTP ${health.http}',
      tooltip: [
        '${health.domain}: ${httpOk ? 'HTTP ${health.http}' : 'not reachable (HTTP ${health.http})'}',
        if (health.certificateDays != null)
          'Certificate: ${health.certificateDays}d (${health.issuer})',
        if (health.problems.isNotEmpty)
          'Problems: ${health.problems.join('; ')}',
      ].join('\n'),
      background: httpOk ? null : error.$1,
      foreground: httpOk ? null : error.$2,
      dense: compact,
      iconOnly: compact,
    ),
    InfoBadge(
      icon: Icons.rocket_launch_outlined,
      text: compact ? deploy.state : 'deploy ${deploy.state}',
      tooltip: [
        'Last deploy on the server: ${deploy.state}',
        if (deploy.when.isNotEmpty) 'When: ${deploy.when}',
        if (health.release.isNotEmpty)
          'Release ${health.release}${health.revision.isEmpty ? '' : ' (${health.revision})'}',
      ].join('\n'),
      background: deployColors?.$1,
      foreground: deployColors?.$2,
      dense: compact,
      iconOnly: compact,
    ),
    if (health.storage case final storage? when !compact)
      InfoBadge(
        icon: Icons.storage_outlined,
        text: 'Disk ${formatBytes(storage.totalBytes)}'
            '${storage.databaseBytes == null ? '' : ' · DB ${formatBytes(storage.databaseBytes!)}'}',
        tooltip: siteStorageLines(storage).join('\n'),
        background: storage.extraReleases ? warning.$1 : null,
        foreground: storage.extraReleases ? warning.$2 : null,
      ),
    if (health.critical24h > 0)
      InfoBadge(
        icon: Icons.error_outline,
        text: '${health.critical24h} CRITICAL',
        tooltip: [
          '${health.critical24h} CRITICAL errors in the last 24 h',
          if (health.lastCritical != null) 'Last: ${health.lastCritical}',
          openLog == null
              ? 'Click for the full messages'
              : 'Click for the log entries',
        ].join('\n'),
        onTap: openLog == null
            ? () => showCriticalDialog(context, health)
            : () => openLog(const {'EMERGENCY', 'ALERT', 'CRITICAL'}),
        background: error.$1,
        foreground: error.$2,
        dense: compact,
        iconOnly: compact,
      ),
  ];
}

/// A site's disk use, one part per line, for tooltips.
List<String> siteStorageLines(SiteStorage storage) => [
      'Disk on the server: ${formatBytes(storage.totalBytes)}',
      'Releases: ${formatBytes(storage.releasesBytes)} '
          '(${storage.releaseCount} kept'
          '${storage.keepReleases > 0 ? ' of ${storage.keepReleases}' : ''}, '
          'current ${formatBytes(storage.currentReleaseBytes)})',
      'Shared files: ${formatBytes(storage.sharedBytes)}',
      'Git repository: ${formatBytes(storage.repoBytes)}',
      storage.databaseBytes == null
          ? 'No database'
          : 'Database: ${formatBytes(storage.databaseBytes!)}',
      if (storage.extraReleases)
        'The next deploy removes ${storage.releaseCount - storage.keepReleases} old '
            '${storage.releaseCount - storage.keepReleases == 1 ? 'release' : 'releases'}',
    ];

/// The CRITICAL errors of [health] in full, newest first, selectable and copyable: the
/// badge's tooltip only shows the last one on hover and can't be copied. An older
/// server-health only sends the last message, which then is the whole list.
Future<void> showCriticalDialog(BuildContext context, SiteHealth health) =>
    showDialog<void>(
      context: context,
      builder: (context) {
        final last = health.lastCritical;
        final entries = health.criticals.isNotEmpty
            ? health.criticals
            : [if (last != null) CriticalEntry(time: '', text: last)];
        final theme = Theme.of(context);
        final count = health.critical24h;
        return AlertDialog(
          title: Text('${health.domain}: $count CRITICAL '
              '${count == 1 ? 'error' : 'errors'} in 24 h'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (entries.isEmpty)
                    const Text('The server reported no message. '
                        "Open the site's app or PHP log for details."),
                  if (entries.length < count)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                          'The newest ${entries.length} of $count, newest first.',
                          style: theme.textTheme.bodySmall),
                    ),
                  for (final (i, entry) in entries.indexed) ...[
                    if (i > 0) const Divider(height: 20),
                    if (entry.time.isNotEmpty)
                      Text(entry.time.replaceFirst('T', ' '),
                          style: theme.textTheme.labelMedium
                              ?.copyWith(fontWeight: FontWeight.w600)),
                    SelectableText(entry.text,
                        style: const TextStyle(
                            fontFamily: 'monospace', fontSize: 12.5)),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            if (entries.isNotEmpty)
              TextButton.icon(
                icon: const Icon(Icons.copy, size: 18),
                label: Text(entries.length == 1 ? 'Copy' : 'Copy all'),
                onPressed: () => Clipboard.setData(
                    ClipboardData(text: entries.map((e) => e.text).join('\n'))),
              ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );

/// What the selected KMyServer reports about a site: HTTP, last deploy and recent CRITICALs.
/// The site's own /system/info/ stays in [_Versions]; this is the server-side view of it.
class ServerSiteStatus extends StatelessWidget {
  final SiteHealth health;

  /// Less padding, for the row layout.
  final bool compact;

  /// Opens the site's parsed log; see [SiteServerHealth.openLog].
  final void Function(Set<String>? levels)? openLog;

  const ServerSiteStatus(
      {super.key, required this.health, this.compact = false, this.openLog});

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: compact ? 4 : 6,
        runSpacing: compact ? 4 : 6,
        children: serverStatusBadges(context, health,
            compact: compact, openLog: openLog),
      );
}

/// Buttons for what is pending in the repository: its changes, and a deploy.
class _Actions extends StatelessWidget {
  final Future<RepoStatus> status;
  final VoidCallback? onShowChanges;
  final void Function(RepoStatus status)? onDeploy;

  /// Smaller buttons, in one row with the rest (wide layout).
  final bool compact;

  const _Actions({
    required this.status,
    this.onShowChanges,
    this.onDeploy,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<RepoStatus>(
      future: status,
      builder: (context, snapshot) {
        final status = snapshot.data;
        if (status == null) return const SizedBox.shrink();

        // Both buttons are always there, so they stay in place; they are off when
        // there is nothing to do.
        final changes = status.uncommitted > 0 && onShowChanges != null;
        final deploy = status.deployRemote != null &&
            (status.undeployed ?? 1) > 0 &&
            onDeploy != null;

        final changesTooltip = switch (status.uncommitted) {
          0 => 'No uncommitted files',
          1 => 'Show the uncommitted file',
          final n => 'Show the $n uncommitted files',
        };
        final commitLines = undeployedCommitLines(status);
        final deployTooltip = status.deployRemote == null
            ? 'No deploy remote: add a git remote other than origin, e.g. a Plesk repository'
            : switch (status.undeployed) {
                  null => 'Deploy to ${status.deployRemote}',
                  0 => 'Nothing to deploy',
                  1 => 'Deploy 1 commit to ${status.deployRemote}',
                  final n => 'Deploy $n commits to ${status.deployRemote}',
                } +
                (commitLines.isEmpty ? '' : ':\n$commitLines');
        final onChanges = changes ? onShowChanges : null;
        final onDeployPressed = deploy ? () => onDeploy!(status) : null;

        if (compact) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _CountButton(
                icon: Icons.difference_outlined,
                count: status.uncommitted == 0 ? null : status.uncommitted,
                tooltip: changesTooltip,
                onPressed: onChanges,
              ),
              const SizedBox(width: 4),
              _CountButton(
                icon: Icons.rocket_launch,
                count: status.undeployed == 0 ? null : status.undeployed,
                tooltip: deployTooltip,
                filled: true,
                onPressed: onDeployPressed,
              ),
            ],
          );
        }

        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Tooltip(
                message: changesTooltip,
                child: OutlinedButton.icon(
                  onPressed: onChanges,
                  icon: const Icon(Icons.difference_outlined, size: 18),
                  label: Text(status.uncommitted == 0
                      ? 'Changes'
                      : 'Changes (${status.uncommitted})'),
                ),
              ),
              Tooltip(
                message: deployTooltip,
                child: FilledButton.tonalIcon(
                  onPressed: onDeployPressed,
                  icon: const Icon(Icons.rocket_launch, size: 18),
                  label: Text(switch (status.undeployed) {
                    null || 0 => 'Deploy',
                    final n => 'Deploy ($n)',
                  }),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A small button with an icon and a number; [tooltip] says what it does.
class _CountButton extends StatelessWidget {
  final IconData icon;
  final int? count;
  final String tooltip;
  final bool filled;
  final VoidCallback? onPressed;

  const _CountButton({
    required this.icon,
    required this.count,
    required this.tooltip,
    required this.onPressed,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    const style = ButtonStyle(
      visualDensity: VisualDensity.compact,
      padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8)),
      minimumSize: WidgetStatePropertyAll(Size(0, 28)),
    );
    final icon = Icon(this.icon, size: 17);

    return Tooltip(
      message: tooltip,
      // Without a number, only the icon.
      child: switch ((filled, count)) {
        (true, null) =>
          FilledButton.tonal(style: style, onPressed: onPressed, child: icon),
        (true, final n?) => FilledButton.tonalIcon(
            style: style, onPressed: onPressed, icon: icon, label: Text('$n')),
        (false, null) =>
          OutlinedButton(style: style, onPressed: onPressed, child: icon),
        (false, final n?) => OutlinedButton.icon(
            style: style, onPressed: onPressed, icon: icon, label: Text('$n')),
      },
    );
  }
}

/// A small play badge for a project that is running locally.
///
/// Clicking it opens the local server in the default browser.
class _LocalServerBadge extends StatelessWidget {
  final LocalServerStatusReader status;
  final String fallbackUrl;

  const _LocalServerBadge({required this.status, required this.fallbackUrl});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<LocalServerStatus>(
      future: status(),
      builder: (context, snapshot) {
        final info = snapshot.data;
        if (info == null || !info.running) return const SizedBox.shrink();

        final url = info.url ?? fallbackUrl;
        final uri = Uri.tryParse(url);
        if (uri == null) return const SizedBox.shrink();

        return Link(
          uri: uri,
          builder: (context, followLink) => InkWell(
            onTap: followLink,
            child: InfoBadge(
              icon: Icons.play_circle_fill,
              text: 'Running',
              tooltip: 'Running locally\nOpen $url',
              background: Colors.blue,
              foreground: Colors.white,
              dense: true,
              iconOnly: true,
            ),
          ),
        );
      },
    );
  }
}

/// The committed `project_id` is missing, invalid, uncommitted, a duplicate or
/// different from the GitHub repository; the tooltip explains and names the fix.
class _ProjectIdBadge extends StatelessWidget {
  final ProjectIdStatus status;
  final bool iconOnly;

  const _ProjectIdBadge({required this.status, this.iconOnly = false});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return InfoBadge(
      icon: Icons.fingerprint,
      text: status.label,
      tooltip: status.message,
      background: colors.errorContainer,
      foreground: colors.onErrorContainer,
      dense: true,
      iconOnly: iconOnly,
    );
  }
}

/// An old record that lacks one of the now required project fields. The banner
/// names them so the user knows what the Edit dialog will mark and suggest.
class _IncompleteBanner extends StatelessWidget {
  final List<String> fields;
  final bool iconOnly;

  const _IncompleteBanner({required this.fields, this.iconOnly = false});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final missing = fields.join(', ');
    return InfoBadge(
      icon: Icons.error_outline,
      text: 'Incomplete: $missing',
      tooltip: 'Edit the project to add $missing',
      background: colors.errorContainer,
      foreground: colors.onErrorContainer,
      dense: true,
      iconOnly: iconOnly,
    );
  }
}

/// Everything the read-only check found for one project, in the expanded row.
/// Nothing is truncated here: this replaces the separate version check screen.
class _VersionCheckDetails extends StatelessWidget {
  final ProjectVersion check;

  /// The check's badges, error and Symfony version.
  final bool summary;

  /// The collapsible advisory and outdated lists.
  final bool lists;

  const _VersionCheckDetails(
      {required this.check, this.summary = true, this.lists = true});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final latest = check.symfonyLatest;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (summary) ...[
          Text(
            'Version / security check',
            style: theme.textTheme.labelSmall
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 4),
          // The collapsed header only shows icons; the labelled badges belong here.
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children:
                versionCheckBadges(context, check, withUpdateLists: false),
          ),
          if (check.error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(check.error!,
                  style:
                      theme.textTheme.bodySmall?.copyWith(color: colors.error)),
            ),
          // An outdated Symfony is already in the full "current → latest"
          // badge above; show this row only when no upgrade was reported.
          if (check.hasComposer &&
              check.symfony != null &&
              (latest == null || latest == check.symfony))
            _DetailRow(label: 'Symfony', value: check.symfony!),
          if (check.hasComposer &&
              check.directOutdated.isEmpty &&
              check.advisories.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('All direct dependencies are current.'),
            ),
        ],
        if (lists && check.hasComposer) ...[
          if (check.advisories.isNotEmpty) ...[
            // Collapsed by default: the badge above already carries the count,
            // so the title only names the section.
            _CollapsibleSection(
              title: updateListBadge(context, check, UpdateList.advisories,
                  withTooltip: false)!,
              children: [
                for (final advisory in check.advisories)
                  _AdvisoryLine(advisory: advisory),
              ],
            ),
          ],
          if (check.directOutdated.isNotEmpty) ...[
            _CollapsibleSection(
              title: updateListBadge(context, check, UpdateList.packages,
                  withTooltip: false)!,
              children: [
                for (final package in check.directOutdated)
                  _PackageLine(package: package),
              ],
            ),
          ],
          if (check.outdatedAssets.isNotEmpty) ...[
            _CollapsibleSection(
              title: updateListBadge(context, check, UpdateList.assets,
                  withTooltip: false)!,
              children: [
                for (final asset in check.outdatedAssets)
                  _AssetLine(asset: asset),
              ],
            ),
          ],
          if (check.outdatedRecipes.isNotEmpty) ...[
            _CollapsibleSection(
              title: updateListBadge(context, check, UpdateList.recipes,
                  withTooltip: false)!,
              children: [
                for (final recipe in check.outdatedRecipes)
                  _RecipeLine(recipe: recipe),
              ],
            ),
          ],
        ],
      ],
    );
  }
}

/// A security detail whose lines can be opened on demand. Collapsed by default
/// so a row with many advisories or packages stays short.
class _CollapsibleSection extends StatelessWidget {
  /// The header: the badge that counts the items in the list.
  final Widget title;
  final List<Widget> children;

  const _CollapsibleSection({
    required this.title,
    required this.children,
  });

  @override
  Widget build(BuildContext context) => ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(left: 4, bottom: 2),
        dense: true,
        visualDensity: VisualDensity.compact,
        minTileHeight: 34,
        title: Align(alignment: Alignment.centerLeft, child: title),
        children: children,
      );
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;

  const _DetailRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 110,
              child: Text(label,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            Expanded(child: Text(value)),
          ],
        ),
      );
}

/// One titled block in the expanded details, so the information stays readable.
class _DetailSection extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _DetailSection({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title.toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w700,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }
}

/// One detail row whose value is a real link.
class _LinkDetailRow extends StatelessWidget {
  final String label;
  final String url;

  const _LinkDetailRow({required this.label, required this.url});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.primary,
      decoration: TextDecoration.underline,
    );

    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(label,
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          Expanded(
            child: Link(
              uri: Uri.parse(url),
              builder: (context, followLink) => InkWell(
                onTap: followLink,
                child: Text(
                  url,
                  style: style,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The local dev server of one Symfony project, with its start/stop scripts.
/// That the project's local dev server runs, and where; nothing when it doesn't. Its Start, Stop and
/// Open buttons are in the details' action bar.
class _LocalServerStatusBadge extends StatelessWidget {
  final Future<LocalServerStatus> status;

  const _LocalServerStatusBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: FutureBuilder<LocalServerStatus>(
        future: status,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return InfoBadge(
              icon: Icons.dns_outlined,
              text: 'Local status unavailable',
              tooltip: '${snapshot.error}',
              background: colors.errorContainer,
              foreground: colors.onErrorContainer,
            );
          }
          // Only a running server is worth a line; a stopped one shows
          // nothing here (Start local server is in the action bar).
          final status = snapshot.data;
          if (status == null || !status.running) return const SizedBox.shrink();
          return InfoBadge(
            icon: Icons.play_circle_outline,
            text:
                'Running locally${status.url == null ? '' : ' · ${status.url}'}',
            tooltip: !status.canStart && !status.canStop
                ? 'No bin/start or bin/stop script in this project.'
                : null,
          );
        },
      ),
    );
  }
}

/// Compares the commit each server reports with the checked-out local commit.
class _RemoteCodeComparison extends StatelessWidget {
  final SiteInfo site;
  final List<SiteServerHealth> healths;

  const _RemoteCodeComparison({required this.site, required this.healths});

  @override
  Widget build(BuildContext context) {
    final repoStatus = site.repoStatus;
    if (repoStatus == null || healths.isEmpty) return const SizedBox.shrink();

    return FutureBuilder<RepoStatus>(
      future: repoStatus,
      builder: (context, snapshot) {
        final local = snapshot.data?.shortCommit;
        if (local == null) return const SizedBox.shrink();

        return Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final entry in healths)
                if (entry.health.revision.isNotEmpty)
                  InfoBadge(
                    icon: entry.health.revision == local
                        ? Icons.check_circle_outline
                        : Icons.compare_arrows,
                    text: entry.health.revision == local
                        ? 'Same code on ${entry.server}'
                        : 'Different code on ${entry.server}',
                    tooltip: [
                      'Local commit: $local',
                      'Remote revision: ${entry.health.revision}',
                    ].join('\n'),
                    background: entry.health.revision == local
                        ? null
                        : _warningColors(context).$1,
                    foreground: entry.health.revision == local
                        ? null
                        : _warningColors(context).$2,
                  ),
            ],
          ),
        );
      },
    );
  }
}

class _AdvisoryLine extends StatelessWidget {
  final SecurityAdvisory advisory;

  const _AdvisoryLine({required this.advisory});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2, right: 6),
            child: Icon(Icons.warning_amber, size: 14, color: colors.error),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${advisory.package} · ${advisory.id}',
                    style: TextStyle(color: colors.error, fontSize: 12)),
                if (advisory.title.isNotEmpty)
                  Text(advisory.title, style: const TextStyle(fontSize: 12)),
                if (advisory.affectedVersions.isNotEmpty)
                  Text('Affected: ${advisory.affectedVersions}',
                      style: const TextStyle(fontSize: 11)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PackageLine extends StatelessWidget {
  final OutdatedPackage package;

  const _PackageLine({required this.package});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 180,
              child: Text(package.name, style: const TextStyle(fontSize: 12)),
            ),
            Expanded(
              child: Text(
                '${package.version} → ${package.latest}',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
      );
}

class _AssetLine extends StatelessWidget {
  final OutdatedAsset asset;

  const _AssetLine({required this.asset});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 180,
              child: Text(asset.name, style: const TextStyle(fontSize: 12)),
            ),
            Expanded(
              child: Text(
                asset.changeLine,
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
      );
}

class _RecipeLine extends StatelessWidget {
  final OutdatedRecipe recipe;

  const _RecipeLine({required this.recipe});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 180,
              child: Text(recipe.package, style: const TextStyle(fontSize: 12)),
            ),
            Expanded(
              child: Text(
                recipe.status,
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
      );
}

/// Badges shared by the collapsed row and the expanded details. [iconOnly]
/// keeps the header to a single symbol; the expanded row shows the full text.
/// The badge that names one kind of update list, with its count: the
/// advisories, outdated packages, outdated assets or outdated recipes. Null when
/// that list is empty. In the expanded details it is the list's header.
InfoBadge? updateListBadge(
    BuildContext context, ProjectVersion check, UpdateList list,
    {bool iconOnly = false, bool withTooltip = true}) {
  final colors = Theme.of(context).colorScheme;
  final error = (colors.errorContainer, colors.onErrorContainer);
  final warning = _warningColors(context);
  String? tip(String text) => withTooltip ? text : null;

  return switch (list) {
    UpdateList.advisories when check.advisories.isNotEmpty => InfoBadge(
        icon: Icons.warning_amber,
        text: 'URGENT: ${advisoryCount(check.advisories.length)}',
        tooltip: tip(check.advisories
            .map((advisory) => '${advisory.package}: ${advisory.id}')
            .join('\n')),
        background: error.$1,
        foreground: error.$2,
        dense: true,
        iconOnly: iconOnly,
      ),
    UpdateList.packages
        when check.hasComposer && check.directOutdated.isNotEmpty =>
      InfoBadge(
        icon: Icons.update,
        text: countLabel(check.directOutdated.length, 'outdated package'),
        tooltip: tip(check.directOutdated
            .map((package) =>
                '${package.name} ${package.version} → ${package.latest}')
            .join('\n')),
        background: warning.$1,
        foreground: warning.$2,
        dense: true,
        iconOnly: iconOnly,
      ),
    UpdateList.assets when check.outdatedAssets.isNotEmpty => InfoBadge(
        icon: Icons.image_outlined,
        text: countLabel(check.outdatedAssets.length, 'outdated asset'),
        tooltip: tip(check.outdatedAssets
            .map((asset) => '${asset.name} ${asset.changeLine}')
            .join('\n')),
        background: warning.$1,
        foreground: warning.$2,
        dense: true,
        iconOnly: iconOnly,
      ),
    UpdateList.recipes when check.outdatedRecipes.isNotEmpty => InfoBadge(
        icon: Icons.extension_outlined,
        text: countLabel(check.outdatedRecipes.length, 'outdated recipe'),
        tooltip: tip(check.outdatedRecipes
            .map((recipe) => '${recipe.package} (${recipe.status})')
            .join('\n')),
        background: warning.$1,
        foreground: warning.$2,
        dense: true,
        iconOnly: iconOnly,
      ),
    _ => null,
  };
}

/// The four update lists, in the order the badges and the details show them.
enum UpdateList { advisories, packages, assets, recipes }

/// The check's badges. With [withUpdateLists] false the four list badges are
/// left out: the expanded details show them as the headers of their lists.
List<Widget> versionCheckBadges(BuildContext context, ProjectVersion check,
    {bool iconOnly = false, bool withUpdateLists = true}) {
  final colors = Theme.of(context).colorScheme;
  final error = (colors.errorContainer, colors.onErrorContainer);
  final warning = _warningColors(context);
  InfoBadge? list(UpdateList kind) => withUpdateLists
      ? updateListBadge(context, check, kind, iconOnly: iconOnly)
      : null;

  final badges = <Widget>[
    if (list(UpdateList.advisories) case final badge?) badge,
    if (check.symfonyLatest case final latest?)
      if (check.symfony != null && latest != check.symfony)
        InfoBadge(
          icon: Icons.layers_outlined,
          text: 'Symfony ${check.symfony} → $latest',
          background: warning.$1,
          foreground: warning.$2,
          dense: true,
          iconOnly: iconOnly,
        ),
    if (list(UpdateList.packages) case final badge?) badge,
    if (list(UpdateList.assets) case final badge?) badge,
    if (list(UpdateList.recipes) case final badge?) badge,
    if (check.status == ProjectVersionStatus.noComposer)
      InfoBadge(
        icon: Icons.folder_off_outlined,
        text: 'No composer.lock',
        dense: true,
        iconOnly: iconOnly,
      ),
    if (check.status == ProjectVersionStatus.error)
      InfoBadge(
        icon: Icons.error_outline,
        text: 'Check failed',
        background: error.$1,
        foreground: error.$2,
        dense: true,
        iconOnly: iconOnly,
      ),
  ];

  // A successful check with nothing to report is a single quiet badge.
  if (badges.isEmpty && (withUpdateLists || !check.hasUpdateLists)) {
    return [
      InfoBadge(
        icon: Icons.verified_outlined,
        text: 'Up to date',
        dense: true,
        iconOnly: iconOnly,
      ),
    ];
  }
  return badges;
}

class _VersionSpinner extends StatelessWidget {
  const _VersionSpinner();

  @override
  Widget build(BuildContext context) => const SizedBox(
        height: 22,
        width: 22,
        child: Padding(
          padding: EdgeInsets.all(3),
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
}

/// Local versions in the mode without a selected server. There is no remote site
/// to compare with, so the badges only say what the local repository uses.
/// The display name of a database platform, shared by live and local badges.
String dbPlatformName(String? platform) => switch (platform) {
      'mariadb' => 'MariaDB',
      'mysql' => 'MySQL',
      'postgresql' => 'PostgreSQL',
      'sqlite' => 'SQLite',
      final other => other ?? 'DB',
    };

class _LocalVersions extends StatelessWidget {
  final SiteInfo site;

  const _LocalVersions({required this.site});

  @override
  Widget build(BuildContext context) {
    final future = site.localVersions;
    if (future == null) {
      return const InfoBadge(
        icon: Icons.folder_off_outlined,
        text: 'No local repository',
      );
    }

    return FutureBuilder<LocalVersions>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const InfoBadge(
            icon: Icons.error_outline,
            text: 'Local versions unavailable',
          );
        }
        if (!snapshot.hasData) return const _VersionSpinner();

        final local = snapshot.data!;
        final badges = <Widget>[
          if (local.php != null)
            InfoBadge(
              icon: Icons.code,
              text: 'PHP ${local.php}',
              tooltip: 'PHP ${local.php} locally',
            ),
          if (local.symfony != null)
            InfoBadge(
              icon: Icons.layers_outlined,
              text: 'Symfony ${local.symfony}',
              tooltip: 'Symfony ${local.symfony} locally',
            ),
          if (local.dbVersion != null)
            InfoBadge(
              icon: Icons.storage,
              text: '${dbPlatformName(local.dbPlatform)} ${local.dbVersion}',
              tooltip: 'Database ${local.dbVersion} locally',
            ),
        ];
        if (badges.isEmpty) {
          return const InfoBadge(
            icon: Icons.info_outline,
            text: 'No local versions found',
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Local versions',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: badges),
          ],
        );
      },
    );
  }
}

/// The versions of a site as badges: PHP, Symfony and, if the site exposes them, its
/// database and last deploy. A version that differs from the local repository is orange.
class _Versions extends StatelessWidget {
  final SiteInfo site;

  const _Versions({required this.site});

  @override
  Widget build(BuildContext context) {
    final remote = site.systemInfo;
    // Without a selected server there is nothing to compare with: show only what
    // the local repository says.
    if (remote == null) return _LocalVersions(site: site);

    final colors = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (site.compareServer != null)
          Text(
            'Compared with ${site.compareServer}',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
          ),
        const SizedBox(height: 6),
        FutureBuilder<SystemInfo>(
          future: remote,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return InfoBadge(
                icon: Icons.cloud_off,
                text: 'Not reachable',
                background: colors.errorContainer,
                foreground: colors.onErrorContainer,
              );
            }
            if (!snapshot.hasData) return const _VersionSpinner();

            final info = snapshot.data!;

            // The local versions come later or not at all; the badges show without them.
            return FutureBuilder<LocalVersions>(
              future: site.localVersions,
              builder: (context, local) => Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _badges(context, info, local.data),
              ),
            );
          },
        ),
      ],
    );
  }

  List<Widget> _badges(
      BuildContext context, SystemInfo info, LocalVersions? local) {
    final dbName = dbPlatformName(info.dbPlatform);

    return [
      _VersionBadge(
        icon: Icons.code,
        label: 'PHP',
        live: info.phpVersion,
        local: local?.php,
        // Patch releases differ all the time between machines.
        maxParts: 2,
      ),
      _VersionBadge(
        icon: Icons.layers_outlined,
        label: 'Symfony',
        live: info.sfVersion,
        local: local?.symfony,
      ),
      if (info.projectId != null)
        Builder(builder: (context) {
          final warning = _warningColors(context);
          final matches = Site.sameProjectId(info.projectId, site.projectId);
          return InfoBadge(
            icon: Icons.tag,
            text: 'ID ${info.projectId}',
            tooltip: [
              'Project ID ${info.projectId} on the site',
              site.projectId.isEmpty
                  ? 'No committed project_id locally'
                  : 'Project ID ${site.projectId} locally',
              if (!matches && site.projectId.isNotEmpty)
                'The site runs a different project than your local copy.',
            ].join('\n'),
            background: matches ? null : warning.$1,
            foreground: matches ? null : warning.$2,
          );
        }),
      if (info.dbVersion != null)
        _VersionBadge(
          icon: Icons.storage,
          label: dbName,
          live: info.dbVersion!,
          local: local?.dbVersion == null
              ? null
              : local!.dbPlatform == info.dbPlatform
                  ? local.dbVersion
                  : '${dbPlatformName(local.dbPlatform)} ${local.dbVersion}',
          // A different database (e.g. MySQL locally, MariaDB live) never matches.
          matches: local?.dbVersion == null
              ? null
              : local!.dbPlatform == info.dbPlatform &&
                  LocalVersions.matches(local.dbVersion!, info.dbVersion!),
        ),
      if (info.lastDeploy != null) _DeployBadge(deploy: info.lastDeploy!),
      if (site.devInfo != null)
        DevBadge(
          url: site.devUrl!,
          info: site.devInfo!,
          upstreamTime: site.upstreamTime,
        ),
    ];
  }
}

/// The dev site of a site: whether its last deploy (from the upstream branch, e.g. by a
/// webhook) went well and includes the newest upstream commit.
class DevBadge extends StatelessWidget {
  final String url;
  final Future<SystemInfo> info;

  /// The time of the newest upstream commit; null without a local repository.
  final Future<DateTime?>? upstreamTime;

  const DevBadge({
    super.key,
    required this.url,
    required this.info,
    this.upstreamTime,
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<SystemInfo>(
      future: info,
      builder: (context, snapshot) {
        final colors = Theme.of(context).colorScheme;
        final error = (colors.errorContainer, colors.onErrorContainer);

        if (snapshot.hasError) {
          return InfoBadge(
            icon: Icons.science_outlined,
            text: 'dev offline',
            tooltip: 'Dev site $url\nNot reachable',
            background: error.$1,
            foreground: error.$2,
          );
        }
        if (!snapshot.hasData) return const SizedBox.shrink();

        final dev = snapshot.data!;
        return FutureBuilder<DateTime?>(
          future: upstreamTime,
          builder: (context, upstream) {
            final deploy = dev.lastDeploy;
            final at = deploy?.at?.toLocal();
            final state = DevState.of(deploy, upstream.data);
            final ago =
                at == null ? null : _DeployBadge.ago(at, DateTime.now());

            final (text, colorsOf, meaning) = switch (state) {
              DevState.upToDate => (
                  'dev ${ago?.replaceFirst(' ago', '') ?? ''}'.trim(),
                  null,
                  'Up to date with the upstream branch'
                ),
              DevState.behind => (
                  'dev behind',
                  _warningColors(context),
                  'The upstream branch has newer commits than the last deploy: '
                      'the deploy didn\'t run or is still running'
                ),
              DevState.errors => (
                  'dev errors',
                  _warningColors(context),
                  'The last deploy finished with errors'
                ),
              DevState.unfinished => (
                  'dev unfinished',
                  error,
                  'The last deploy did not finish'
                ),
              DevState.unknown => (
                  'dev',
                  null,
                  'The dev site doesn\'t report its deploys'
                ),
            };

            return InfoBadge(
              icon: Icons.science_outlined,
              text: text,
              tooltip: [
                'Dev site $url',
                meaning,
                'Symfony ${dev.sfVersion} · PHP ${dev.phpVersion}'
                    '${dev.dbVersion == null ? '' : ' · ${dev.dbPlatform ?? 'DB'} ${dev.dbVersion}'}',
                if (at != null) 'Last deploy: ${_DeployBadge._dateTime(at)}',
                if (upstream.data != null)
                  'Newest upstream commit: ${_DeployBadge._dateTime(upstream.data!.toLocal())}',
              ].join('\n'),
              background: colorsOf?.$1,
              foreground: colorsOf?.$2,
            );
          },
        );
      },
    );
  }
}

/// A version badge; orange when the [local] version differs from the [live] one.
class _VersionBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  final String live;
  final String? local;

  /// Compare at most this many parts of the version (major, minor, patch).
  final int maxParts;

  /// Overrides the comparison of [local] and [live].
  final bool? matches;

  const _VersionBadge({
    required this.icon,
    required this.label,
    required this.live,
    this.local,
    this.maxParts = 3,
    this.matches,
  });

  @override
  Widget build(BuildContext context) {
    // The numbers only, e.g. "12.3.4" for "12.3.4-MariaDB-deb12".
    final short = RegExp(r'^\d+(\.\d+)*').stringMatch(live) ?? live;
    final hidden = live == 'N/A';
    final same = hidden || local == null
        ? true
        : matches ?? LocalVersions.matches(local!, live, maxParts: maxParts);
    final tooltip = [
      '$label $live on the site',
      // A local value with its own name (another database) needs no label.
      if (local != null)
        RegExp('^[A-Za-z]').hasMatch(local!)
            ? '$local locally'
            : '$label $local locally',
      if (!same) 'The site runs a different version than your local project.',
    ].join('\n');

    final warning = _warningColors(context);

    return InfoBadge(
      icon: same ? icon : Icons.compare_arrows,
      text: '$label $short',
      tooltip: tooltip,
      background: same ? null : warning.$1,
      foreground: same ? null : warning.$2,
    );
  }
}

/// When the site was last deployed, from its deploy log: orange if the run had errors,
/// red if it didn't finish.
class _DeployBadge extends StatelessWidget {
  final LastDeploy deploy;

  const _DeployBadge({required this.deploy});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final at = deploy.at?.toLocal();
    final ago = at == null ? 'unknown' : _DeployBadge.ago(at, DateTime.now());

    final (background, foreground, state) = switch (deploy.status) {
      'ok' => (null, null, 'deployed'),
      'errors' => (
          _warningColors(context).$1,
          _warningColors(context).$2,
          'finished with errors'
        ),
      _ => (colors.errorContainer, colors.onErrorContainer, 'did not finish'),
    };

    return InfoBadge(
      icon: Icons.rocket_launch_outlined,
      text: ago,
      tooltip: [
        'Last deploy: $state',
        if (at != null) _dateTime(at),
      ].join('\n'),
      background: background,
      foreground: foreground,
    );
  }

  static String _dateTime(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  /// "just now", "5m ago", "3h ago", "2d ago", "4mo ago" or "1y ago".
  static String ago(DateTime at, DateTime now) {
    final d = now.difference(at);
    return switch (d) {
      _ when d.inMinutes < 1 => 'just now',
      _ when d.inHours < 1 => '${d.inMinutes}m ago',
      _ when d.inDays < 1 => '${d.inHours}h ago',
      _ when d.inDays < 30 => '${d.inDays}d ago',
      _ when d.inDays < 365 => '${d.inDays ~/ 30}mo ago',
      _ => '${d.inDays ~/ 365}y ago',
    };
  }
}

/// Orange background and text for a badge, readable in light and dark mode.
(Color, Color) _warningColors(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? (const Color(0xFF5C3B00), const Color(0xFFFFDDB3))
        : (const Color(0xFFFFE0B2), const Color(0xFF6B3A00));

/// A small rounded label with an icon, and an optional [tooltip].
class InfoBadge extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color? background;
  final Color? foreground;
  final String? tooltip;

  /// Less padding, for the row layout.
  final bool dense;

  /// Shows only the icon in a collapsed row. The text becomes the tooltip when
  /// there is no more specific one, so the icon still has an accessible label.
  final bool iconOnly;

  /// Makes the badge clickable, e.g. to show what the tooltip can only hint at.
  final VoidCallback? onTap;

  const InfoBadge({
    super.key,
    required this.icon,
    required this.text,
    this.background,
    this.foreground,
    this.tooltip,
    this.dense = false,
    this.iconOnly = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final plain = _badge(context);
    final badge = onTap == null
        ? plain
        : MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(onTap: onTap, child: plain),
          );
    final message = iconOnly ? (tooltip ?? text) : tooltip;
    return message == null ? badge : Tooltip(message: message, child: badge);
  }

  Widget _badge(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fg = foreground ?? colors.onSecondaryContainer;
    final decoration = BoxDecoration(
      color: background ?? colors.secondaryContainer,
      borderRadius: BorderRadius.circular(6),
    );

    if (iconOnly) {
      return Container(
        width: 24,
        height: 22,
        decoration: decoration,
        child: Center(child: Icon(icon, size: 15, color: fg)),
      );
    }

    return Container(
      padding: EdgeInsets.symmetric(horizontal: dense ? 6 : 8, vertical: 3),
      decoration: decoration,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          SizedBox(width: dense ? 3 : 4),
          Flexible(
            child: Text(
              text,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context)
                  .textTheme
                  .labelMedium
                  ?.copyWith(color: fg, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
