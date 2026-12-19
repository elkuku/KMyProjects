import 'package:flutter/material.dart';

import '../support/deployer.dart' show RunFunction;
import '../support/panel_log.dart';
import '../support/plural.dart';
import '../support/repo_status.dart';
import '../support/server.dart';
import '../support/server_actions.dart';
import '../support/server_api.dart';
import '../support/server_health.dart';
import '../support/server_metrics.dart' show formatBytes;
import '../widgets/site_card.dart' show siteStorageLines;
import '../widgets/collapsible_status.dart';
import '../widgets/ip_address.dart';
import '../widgets/security_dialog.dart';
import '../widgets/server_action_dialog.dart';
import '../widgets/vm_start_dialog.dart';
import 'changes_screen.dart' show monoTextStyle;

typedef RunServerAction = Future<bool> Function(ServerAction action);

/// One server: a read-only report plus, on a KMyServer, the allowlisted actions in
/// [ServerAction]. A Plesk server receives an empty [actions] list.
///
/// The [report] and its [onReload] are owned by the parent so the main screen can share the
/// site statuses with the site list. The standalone screen uses [_ServerStatusLoader] below.
class ServerStatusPanel extends StatelessWidget {
  final Server server;
  final Future<ServerHealth> report;
  final VoidCallback onReload;
  final RunFunction run;

  /// Plesk has a read-only report only; callers pass an empty list for it.
  final List<ServerAction> actions;

  /// Called after a local VM starts successfully; falls back to [onReload].
  final Future<void> Function()? onVmStarted;

  /// The main window's PHP / apt security-update lines, in the Updates card.
  final Widget? updateDetails;

  /// Whether the version check lists PHP updates: only then the Updates card offers
  /// [ServerAction.phpUpdate].
  final bool phpUpdateAvailable;

  /// Called after a server action finished with exit 0, e.g. to check the versions again.
  final void Function(ServerAction action)? onActionDone;

  const ServerStatusPanel({
    super.key,
    required this.server,
    required this.report,
    required this.onReload,
    required this.run,
    this.actions = ServerAction.serverActions,
    this.onVmStarted,
    this.updateDetails,
    this.onActionDone,
    this.phpUpdateAvailable = false,
  });

  Future<bool> _runAction(BuildContext context, ServerAction action) async {
    final done = await showServerActionDialog(
      context,
      action: action,
      server: server,
      siteName: '',
      run: run,
    );
    // Reading a log does not change the report; don't run a second health check for it.
    if (done && action.risk != ServerActionRisk.read) onReload();
    if (done) onActionDone?.call(action);
    return done;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: Row(
            children: [
              Expanded(
                child: Text('Server: ${server.name}',
                    style: theme.textTheme.titleMedium),
              ),
              if (server.isVm)
                _VmControls(
                  server: server,
                  run: run,
                  onVmStarted: onVmStarted,
                  onReload: onReload,
                ),
            ],
          ),
        ),
        FutureBuilder<ServerHealth>(
          future: report,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.cloud_off_outlined,
                        size: 32, color: colors.error),
                    const SizedBox(height: 8),
                    const Text('Could not read the server'),
                    const SizedBox(height: 6),
                    Text('${snapshot.error}',
                        style: monoTextStyle.copyWith(fontSize: 12),
                        textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: onReload,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Try again'),
                    ),
                  ],
                ),
              );
            }
            if (!snapshot.hasData) {
              return const SizedBox(
                  height: 160,
                  child: Center(child: CircularProgressIndicator()));
            }
            return ServerStatusReport(
              report: snapshot.data!,
              onAction: (action) => _runAction(context, action),
              actions: actions,
              updateDetails: updateDetails,
              phpUpdateAvailable: phpUpdateAvailable,
            );
          },
        ),
      ],
    );
  }
}

class _VmControls extends StatefulWidget {
  final Server server;
  final RunFunction run;
  final Future<void> Function()? onVmStarted;
  final VoidCallback onReload;

  const _VmControls({
    required this.server,
    required this.run,
    required this.onVmStarted,
    required this.onReload,
  });

  @override
  State<_VmControls> createState() => _VmControlsState();
}

class _VmControlsState extends State<_VmControls> {
  late Future<bool> _running = _checkVmRunning();
  bool _busy = false;

  String get _executable => RepoStatus.expandHome(widget.server.vmScript);

  Future<bool> _checkVmRunning() async {
    final output = <String>[];
    int code;
    try {
      code = await widget.run(
        _executable,
        const ['status'],
        output.add,
      );
    } catch (_) {
      return false;
    }
    final text = output.join('\n').toLowerCase();
    return code == 0 &&
        !text.contains('not running') &&
        RegExp(r'(^|\n)\s*running').hasMatch(text);
  }

  Future<void> _reload() async {
    setState(() => _running = _checkVmRunning());
  }

  Future<void> _toggle(bool running) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final done = running
          ? await showVmStopDialog(context,
              server: widget.server, run: widget.run)
          : await showVmStartDialog(context,
              server: widget.server, run: widget.run);
      if (!done || !mounted) return;
      await _reload();
      if (!mounted) return;
      if (widget.onVmStarted != null) {
        await widget.onVmStarted!();
      } else {
        widget.onReload();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _running,
      builder: (context, snapshot) {
        final running = snapshot.data ?? false;
        final busy = _busy || !snapshot.hasData;
        return OutlinedButton.icon(
          onPressed: busy ? null : () => _toggle(running),
          icon: Icon(
            running ? Icons.stop_circle_outlined : Icons.play_circle_outline,
            size: 18,
          ),
          label: Text(running ? 'Stop VM' : 'Start VM'),
        );
      },
    );
  }
}

/// Owns the report for the standalone screen and reloads it after a write action.
class _ServerStatusLoader extends StatefulWidget {
  final Server server;
  final FetchServerHealth fetch;
  final RunFunction run;
  final List<ServerAction> actions;
  final Future<void> Function()? onVmStarted;
  final bool phpUpdateAvailable;

  const _ServerStatusLoader({
    required this.server,
    required this.fetch,
    required this.run,
    this.actions = ServerAction.serverActions,
    this.onVmStarted,
    this.phpUpdateAvailable = false,
  });

  @override
  State<_ServerStatusLoader> createState() => _ServerStatusLoaderState();
}

class _ServerStatusLoaderState extends State<_ServerStatusLoader> {
  late Future<ServerHealth> report = widget.fetch(widget.server);

  @override
  void didUpdateWidget(covariant _ServerStatusLoader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.server != widget.server) {
      final next = widget.fetch(widget.server);
      setState(() {
        report = next;
      });
    }
  }

  void _reload() {
    final next = widget.fetch(widget.server);
    setState(() {
      report = next;
    });
  }

  @override
  Widget build(BuildContext context) => ServerStatusPanel(
        server: widget.server,
        report: report,
        onReload: _reload,
        run: widget.run,
        actions: widget.actions,
        onVmStarted: widget.onVmStarted,
        phpUpdateAvailable: widget.phpUpdateAvailable,
      );
}

/// Standalone screen: the panel above, in a scrollable page.
class ServerStatusScreen extends StatelessWidget {
  final Server server;
  final FetchServerHealth fetch;
  final RunFunction run;
  final List<ServerAction> actions;
  final Future<void> Function()? onVmStarted;

  /// See [ServerStatusPanel.phpUpdateAvailable].
  final bool phpUpdateAvailable;

  const ServerStatusScreen({
    super.key,
    required this.server,
    required this.fetch,
    required this.run,
    this.actions = ServerAction.serverActions,
    this.onVmStarted,
    this.phpUpdateAvailable = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: colors.inversePrimary,
        title: const Text('Server status'),
      ),
      body: SingleChildScrollView(
        child: _ServerStatusLoader(
          server: server,
          fetch: fetch,
          run: run,
          actions: actions,
          onVmStarted: onVmStarted,
          phpUpdateAvailable: phpUpdateAvailable,
        ),
      ),
    );
  }
}

class ServerStatusReport extends StatelessWidget {
  final ServerHealth report;
  final RunServerAction onAction;
  final List<ServerAction> actions;

  const ServerStatusReport({
    super.key,
    required this.report,
    required this.onAction,
    this.actions = ServerAction.serverActions,
    this.updateDetails,
    this.phpUpdateAvailable = false,
  });

  /// See [ServerStatusPanel.phpUpdateAvailable].
  final bool phpUpdateAvailable;

  /// Below the OS update lines in the Updates card (the main window's PHP and apt
  /// security updates).
  final Widget? updateDetails;

  /// From this width on, the sections sit in two columns.
  static const twoColumnWidth = 760.0;

  @override
  Widget build(BuildContext context) {
    final generated =
        report.generatedAt?.toLocal().toString().substring(0, 19) ?? '-';
    final warnings = report.warnings;

    final left = <Widget>[
      _system(),
      _updates(),
      if (report.security.supported) _security(context, generated),
    ];
    final right = <Widget>[
      _services(),
      if (report.backup.supported) _backup(),
      if (report.mail.supported) _mail(),
      if (report.sites.any((site) => site.storage != null)) _siteStorage(),
    ];

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Section(
            title: report.host.isEmpty ? 'Server' : report.host,
            subtitle:
                'Checked $generated · ${countLabel(report.problems, 'problem')}',
            children: [
              if (warnings.isEmpty)
                const _StatusLine(
                    ok: true, label: 'Everything looks OK', value: ''),
              if (warnings.isNotEmpty)
                CollapsibleStatus(
                  ok: false,
                  label: countLabel(warnings.length, 'problem'),
                  detail: warnings.join(' · '),
                  children: [
                    for (final warning in warnings)
                      _StatusLine(ok: false, label: warning, value: ''),
                  ],
                ),
            ],
          ),
          if (report.isPlesk)
            _Section(
              title: 'Plesk',
              children: [
                _Row(label: 'Version', value: report.pleskVersion),
              ],
            ),
          if (report.panelErrors.isNotEmpty)
            _PanelErrors(lines: report.panelErrors),
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < twoColumnWidth) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [...left, ...right],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: left,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: right,
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _system() {
    final system = report.system;
    final os = osWithoutKernel(system.os);
    final uptime = parseUptime(system.uptime);
    return _Section(
      title: 'System',
      children: [
        _Row(label: 'OS', value: os),
        if (system.kernel.isNotEmpty)
          _Row(label: 'Kernel', value: system.kernel),
        if (uptime == null)
          _Row(label: 'Uptime', value: system.uptime.trim())
        else ...[
          _Row(label: 'Up', value: uptime.up),
          _Row(label: 'Load', value: uptime.load),
        ],
        _StatusLine(
          ok: !system.rebootRequired,
          label: system.rebootRequired
              ? 'Reboot required by ${system.rebootPackages.join(', ')}'
              : 'No reboot required',
          value: '',
        ),
        const SizedBox(height: 6),
        for (final entry in report.disk)
          _UsageBar(
            label: 'Disk ${entry.mount}',
            value: '${entry.used} of ${entry.size} · ${entry.available} free',
            percent: entry.percent,
          ),
        _UsageBar(
          label: 'Memory',
          value: '${report.memory.used} of ${report.memory.total}',
          percent: report.memory.percent,
          warnAt: 80,
          problemAt: 90,
        ),
      ],
    );
  }

  /// Every site's disk use and database size, largest first, with the sum.
  Widget _siteStorage() {
    final sites = [
      for (final site in report.sites)
        if (site.storage case final storage?) (site: site, storage: storage),
    ]..sort((a, b) => b.storage.totalBytes.compareTo(a.storage.totalBytes));
    final disk = sites.fold<int>(0, (sum, e) => sum + e.storage.totalBytes);
    final db =
        sites.fold<int>(0, (sum, e) => sum + (e.storage.databaseBytes ?? 0));
    return _Section(
      title: 'Sites storage',
      subtitle: 'Disk ${formatBytes(disk)} · databases ${formatBytes(db)}',
      children: [
        for (final e in sites)
          _Row(
            label: e.site.name,
            value: '${formatBytes(e.storage.totalBytes)} · '
                '${e.storage.releaseCount}'
                '${e.storage.keepReleases > 0 ? '/${e.storage.keepReleases}' : ''} '
                '${e.storage.releaseCount == 1 ? 'release' : 'releases'} · '
                '${e.storage.databaseBytes == null ? 'no DB' : 'DB ${formatBytes(e.storage.databaseBytes!)}'}',
            tooltip: siteStorageLines(e.storage).join('\n'),
          ),
      ],
    );
  }

  Widget _updates() => _Section(
        title: 'Updates',
        children: [
          if (phpUpdateAvailable && actions.contains(ServerAction.phpUpdate))
            _ActionButton(
                action: ServerAction.phpUpdate,
                onAction: onAction,
                highlight: true),
          _Row(label: 'OS updates', value: '${report.updates.pending} pending'),
          if (report.updates.lastUnattended.isNotEmpty)
            _Row(
                label: 'Last unattended upgrade',
                value: report.updates.lastUnattended),
          if (updateDetails case final Widget details?) ...[
            const SizedBox(height: 6),
            details,
          ],
        ],
      );

  Widget _services() => _Section(
        title: 'Services',
        children: [
          for (final service in report.services)
            _StatusLine(
                ok: service.ok, label: service.name, value: service.state),
          if (report.failedUnits.isNotEmpty)
            _StatusLine(
              ok: false,
              label: 'Failed units',
              value: report.failedUnits.join(', '),
            ),
        ],
      );

  Widget _backup() => _Section(
        title: 'Backup',
        children: [
          if (actions.contains(ServerAction.backup))
            _ActionButton(action: ServerAction.backup, onAction: onAction),
          _StatusLine(
            ok: report.backup.ok,
            label: report.backup.lastOk.isEmpty
                ? 'No backup yet'
                : 'Last ok ${report.backup.lastOk} '
                    '(${report.backup.ageHours} h ago, ${report.backup.sets} sets)',
            value: '',
          ),
        ],
      );

  Widget _mail() => _Section(
        title: 'Mail',
        children: [
          if (actions.contains(ServerAction.mailTest))
            _ActionButton(action: ServerAction.mailTest, onAction: onAction),
          _StatusLine(
            ok: report.mail.configured && report.mail.ok,
            label: report.mail.configured
                ? 'Send-only mail'
                : 'Mail is not set up',
            value: report.mail.last.isEmpty
                ? 'nothing sent yet'
                : report.mail.last,
          ),
        ],
      );

  Widget _security(BuildContext context, String generated) {
    final security = report.security;
    return _Section(
      title: 'Security',
      children: [
        if (security.attacks case final attacks?) ...[
          _Row(
            label: 'Attacks (24 h)',
            value: '${attacks.sshFailed} SSH failures, '
                '${attacks.webProbes} web probes, ${attacks.bans} bans',
            tooltip: 'Attack summary and logins of the last 24 h',
            onTap: () => showSecurityDialog(
              context,
              security: security,
              generatedAt: generated,
            ),
          ),
          // New IPs other than this app's own address (that one is you).
          if (security.warnedLogins case final logins when logins.isNotEmpty)
            CollapsibleStatus(
              ok: false,
              label: 'SSH logins from ${countLabel(logins.length, 'new IP')}',
              detail: logins
                  .map((login) =>
                      '${countryFlag(security.countries[login.ip] ?? '')} '
                          '${login.ip}'
                      .trim())
                  .join(', '),
              children: [
                for (final login in logins) _NewIpLogin(login, security),
              ],
            ),
        ],
        _Row(
          label: 'fail2ban sshd',
          value:
              '${security.bannedNow} banned now, ${security.bannedTotal} total',
          tooltip: 'fail2ban details',
          onTap: () => showSecurityDialog(
            context,
            security: security,
            generatedAt: generated,
            initialTab: SecurityTab.fail2ban,
          ),
        ),
        _Row(label: 'Listening ports', value: security.listening.join(', ')),
        _Row(label: 'Firewall', value: security.firewall.join(', ')),
      ],
    );
  }
}

/// server-health's OS line is "Debian GNU/Linux 13 (trixie), kernel 6.12.48+deb13-amd64"; the
/// kernel has its own row.
String osWithoutKernel(String os) =>
    os.replaceFirst(RegExp(r',\s*kernel\s+\S+\s*$'), '');

/// Splits `uptime` output (" 14:49:51 up 1 day,  1:09,  2 users,  load average: 0.00, 0.01, 0.00")
/// into "1 day, 1:09" and "0.00, 0.01, 0.00"; null when it does not look like that.
({String up, String load})? parseUptime(String uptime) {
  final match =
      RegExp(r'\bup\s+(.*?),\s+\d+\s+users?,\s+load averages?:\s*(.+)$')
          .firstMatch(uptime.trim());
  if (match == null) return null;
  return (
    up: formatUptime(match.group(1)!),
    load: match.group(2)!.trim(),
  );
}

/// uptime's "1 day, 3:42", "7:12" or "45 min" written out: "1 day 3 h 42 min", "7 h 12 min",
/// "45 min". Anything else is returned as it came, with spaces tidied.
String formatUptime(String up) {
  final text = up.trim().replaceAll(RegExp(r'\s+'), ' ');
  final match = RegExp(
          r'^(?:(\d+) days?,? ?)?(?:(\d+):(\d{2})|(\d+) min|(\d+) hrs?)?$')
      .firstMatch(text);
  if (text.isEmpty || match == null) return text;
  final days = int.tryParse(match.group(1) ?? '') ?? 0;
  final hours = int.tryParse(match.group(2) ?? match.group(5) ?? '') ?? 0;
  final minutes = int.tryParse(match.group(3) ?? match.group(4) ?? '') ?? 0;
  final parts = [
    if (days > 0) '$days ${days == 1 ? 'day' : 'days'}',
    if (hours > 0) '$hours h',
    if (minutes > 0) '$minutes min',
  ];
  return parts.isEmpty ? '0 min' : parts.join(' ');
}

IconData _icon(ServerAction action) => switch (action.id) {
      'backup' => Icons.backup,
      'mailTest' => Icons.mail_outline,
      'releases' => Icons.list_alt,
      'rollback' => Icons.history,
      'remove' => Icons.delete_outline,
      'phpUpdate' => Icons.system_update_alt,
      _ => Icons.article_outlined,
    };

/// One allowlisted action as a button, the first item of the card it belongs to. [highlight]
/// draws it filled in orange, for something that waits to be done (pending PHP updates).
class _ActionButton extends StatelessWidget {
  final ServerAction action;
  final RunServerAction onAction;
  final bool highlight;

  const _ActionButton({
    required this.action,
    required this.onAction,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final icon = Icon(_icon(action), size: 17);
    final label = Text(action.label);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: highlight
            ? FilledButton.icon(
                onPressed: () => onAction(action),
                icon: icon,
                label: label,
                style: FilledButton.styleFrom(
                  backgroundColor:
                      dark ? Colors.orange.shade300 : Colors.orange.shade800,
                  foregroundColor: dark ? Colors.black : Colors.white,
                ),
              )
            : OutlinedButton.icon(
                onPressed: () => onAction(action),
                icon: icon,
                label: label,
              ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> children;

  const _Section({required this.title, this.subtitle, required this.children});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: theme.textTheme.titleMedium),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 6),
                child: Text(subtitle!,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ),
            const SizedBox(height: 6),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String value;

  /// Makes the row clickable (with an info icon), e.g. to open a details dialog.
  final VoidCallback? onTap;
  final String? tooltip;

  const _Row(
      {required this.label, required this.value, this.onTap, this.tooltip});

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 150,
            child: Text(label,
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          Expanded(child: Text(value, style: monoTextStyle)),
          if (onTap != null)
            Icon(Icons.info_outline,
                size: 17, color: Theme.of(context).colorScheme.primary),
        ],
      ),
    );
    if (onTap == null) {
      return tooltip == null ? row : Tooltip(message: tooltip!, child: row);
    }
    return Tooltip(
      message: tooltip ?? '',
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: onTap,
        child: row,
      ),
    );
  }
}

/// A label, a value and the percentage, over a bar that turns from green to amber
/// ([warnAt]) to red ([problemAt]). Disk uses server-health's 85 % warning threshold.
/// Without a [percent] only the text is shown.
class _UsageBar extends StatelessWidget {
  final String label;
  final String value;
  final int? percent;
  final int warnAt;
  final int problemAt;

  const _UsageBar({
    required this.label,
    required this.value,
    required this.percent,
    this.warnAt = 70,
    this.problemAt = 85,
  });

  /// The bar color for [percent]: green, amber from [warnAt], red from [problemAt].
  static Color colorFor(BuildContext context, int percent,
      {int warnAt = 70, int problemAt = 85}) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (percent >= problemAt) return Theme.of(context).colorScheme.error;
    if (percent >= warnAt) {
      return dark ? Colors.amber.shade300 : Colors.amber.shade800;
    }
    return dark ? Colors.green.shade300 : Colors.green.shade700;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final percent = this.percent;
    final color = percent == null
        ? colors.onSurfaceVariant
        : colorFor(context, percent, warnAt: warnAt, problemAt: problemAt);
    final problem = percent != null && percent >= problemAt;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 150,
                child: Text(label,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              Expanded(child: Text(value, style: monoTextStyle)),
              if (percent != null)
                Text('$percent%',
                    style: monoTextStyle.copyWith(
                        color: problem ? color : null,
                        fontWeight: FontWeight.w600)),
            ],
          ),
          if (percent != null)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Semantics(
                label: '$label $percent percent used',
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: percent / 100,
                    minHeight: 6,
                    color: color,
                    backgroundColor: colors.surfaceContainerHighest,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _StatusLine extends StatelessWidget {
  final bool ok;
  final String label;
  final String value;

  const _StatusLine({required this.ok, required this.label, this.value = ''});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = ok
        ? (dark ? Colors.green.shade300 : Colors.green.shade800)
        : colors.error;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2, right: 8),
            child: Icon(
              ok ? Icons.check_circle_outline : Icons.error_outline,
              size: 17,
              color: color,
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? label : '$label  $value',
              style: TextStyle(
                color: ok ? null : color,
                fontWeight: ok ? null : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One login from a new IP: flag, address with its lookup links, user and time.
class _NewIpLogin extends StatelessWidget {
  final SshLogin login;
  final SecurityHealth security;

  const _NewIpLogin(this.login, this.security);

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        children: [
          IpAddress(
              ip: login.ip,
              security: security,
              style: monoTextStyle.copyWith(
                  color: error, fontWeight: FontWeight.w600)),
          Text('${login.user}, ${login.count}×, '
              'last ${login.last.replaceAll('T', ' ')} UTC'),
        ],
      ),
    );
  }
}

/// Panel errors are diagnostic detail, so the list stays collapsed until asked for.
class _PanelErrors extends StatelessWidget {
  final List<String> lines;

  const _PanelErrors({required this.lines});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final entries = lines.map(parsePanelError).toList();

    return Card(
      child: ExpansionTile(
        leading: Icon(Icons.error_outline, color: colors.error),
        title: const Text('Panel log errors · last 20'),
        subtitle:
            Text('${countLabel(entries.length, 'entry', 'entries')} found'),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        children: [
          for (final entry in entries) _PanelErrorRow(entry: entry),
        ],
      ),
    );
  }
}

class _PanelErrorRow extends StatelessWidget {
  final PanelLogEntry entry;

  const _PanelErrorRow({required this.entry});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = entry.isError ? colors.error : colors.onSurfaceVariant;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Tooltip(
        message: entry.raw,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (entry.timestamp.isNotEmpty)
                  Text(entry.timestamp,
                      style: monoTextStyle.copyWith(fontSize: 11)),
                if (entry.level.isNotEmpty)
                  Container(
                    decoration: BoxDecoration(
                      color: entry.isError
                          ? colors.errorContainer
                          : colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    child: Text(entry.level,
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: color)),
                  ),
                if (entry.source.isNotEmpty)
                  Text('[${entry.source}]',
                      style: monoTextStyle.copyWith(fontSize: 11)),
              ],
            ),
            const SizedBox(height: 3),
            Text(entry.message,
                style: TextStyle(
                    fontSize: 12,
                    color: color,
                    fontWeight: entry.isError ? FontWeight.w600 : null)),
          ],
        ),
      ),
    );
  }
}
