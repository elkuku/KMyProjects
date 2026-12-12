import 'package:flutter/material.dart';

import '../screens/changes_screen.dart' show monoTextStyle;
import 'package:url_launcher/url_launcher.dart';

import '../support/server_health.dart';
import 'ip_address.dart';

enum SecurityTab { attacks, fail2ban }

/// The server's security details from a server-health report, read-only:
/// "Last 24 h" (failed SSH logins, logins, bans, web probes) and "fail2ban" (jails, banned IPs,
/// newest log events). Nothing on the server changes.
Future<void> showSecurityDialog(
  BuildContext context, {
  required SecurityHealth security,
  String generatedAt = '',
  SecurityTab initialTab = SecurityTab.attacks,
  OpenLink openLink = launchUrl,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => SecurityDialog(
          security: security,
          generatedAt: generatedAt,
          initialTab: initialTab,
          openLink: openLink),
    );

class SecurityDialog extends StatefulWidget {
  final SecurityHealth security;
  final String generatedAt;
  final SecurityTab initialTab;
  final OpenLink openLink;

  const SecurityDialog({
    super.key,
    required this.security,
    this.generatedAt = '',
    this.initialTab = SecurityTab.attacks,
    this.openLink = launchUrl,
  });

  @override
  State<SecurityDialog> createState() => _SecurityDialogState();
}

class _SecurityDialogState extends State<SecurityDialog> {
  bool bansOnly = false;

  Widget _ip(String ip, {TextStyle? style}) => IpAddress(
      ip: ip,
      security: widget.security,
      style: style,
      openLink: widget.openLink);

  /// "  42  🇳🇱 93.123.109.105 ↗" per source, the count right-aligned.
  Widget _sources(List<CountedItem> items) => items.isEmpty
      ? const SelectableText('none', style: monoTextStyle)
      : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final item in items)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                      width: 50,
                      child: Text('${item.count}',
                          textAlign: TextAlign.right, style: monoTextStyle)),
                  const SizedBox(width: 8),
                  _ip(item.value),
                ],
              ),
          ],
        );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final details = widget.security.fail2ban;
    final subtitle = [
      if (details != null && details.version.isNotEmpty)
        'fail2ban ${details.version}',
      if (widget.generatedAt.isNotEmpty) 'report of ${widget.generatedAt}',
    ].join(' · ');

    return DefaultTabController(
      length: SecurityTab.values.length,
      initialIndex: widget.initialTab.index,
      child: AlertDialog(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Security'),
            if (subtitle.isNotEmpty)
              Text(subtitle,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        ),
        content: SizedBox(
          width: 700,
          height: 560,
          child: Column(
            children: [
              const TabBar(
                  tabs: [Tab(text: 'Last 24 h'), Tab(text: 'fail2ban')]),
              const SizedBox(height: 8),
              Expanded(
                child: TabBarView(
                  children: [
                    _attacksTab(context),
                    _fail2banTab(context),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _attacksTab(BuildContext context) {
    final attacks = widget.security.attacks;
    if (attacks == null) {
      return _tooOld(context, 'no attack summary');
    }
    final theme = Theme.of(context);
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (attacks.since.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                  'Since ${attacks.since.replaceAll('T', ' ')} '
                  '(UTC). Attempts are normal on a public server; '
                  'logins are what matter.',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ),
          _Box(
            title: 'SSH logins',
            children: [
              if (attacks.logins.isEmpty) const Text('No logins.'),
              for (final login in attacks.logins)
                _LoginRow(
                  login: login,
                  viewer: widget.security.isViewer(login.ip),
                  ip: (style) => _ip(login.ip, style: style),
                ),
            ],
          ),
          _Box(
            title: 'SSH attacks',
            children: [
              _Line(
                  label: 'Failed',
                  value:
                      '${attacks.sshFailed} from ${attacks.sshFailedIps} IPs'),
              _Line(label: 'Bans', value: '${attacks.bans}'),
              _Line(
                  label: 'Top sources', child: _sources(attacks.sshTopSources)),
            ],
          ),
          _Box(
            title: 'Web probes',
            children: [
              _Line(
                label: 'Probes',
                value:
                    '${attacks.webProbes} of ${attacks.webErrors} 4xx answers',
              ),
              _Line(
                label: 'Per site',
                value: attacks.sites.isEmpty
                    ? 'none'
                    : attacks.sites
                        .map((s) =>
                            '${s.site.padRight(16)} ${'${s.probes}'.padLeft(5)} probes '
                            '${'${s.errors}'.padLeft(5)} 4xx')
                        .join('\n'),
              ),
              _Line(label: 'Top paths', value: _counted(attacks.topPaths)),
              _Line(
                  label: 'Top sources', child: _sources(attacks.webTopSources)),
            ],
          ),
          _attribution(context),
        ],
      ),
    );
  }

  /// DB-IP Lite is CC BY 4.0: the flags name their source.
  Widget _attribution(BuildContext context) {
    final month = widget.security.geoipMonth;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              month.isEmpty
                  ? 'No country database on the server yet (bin/geoip-update).'
                  : 'Countries: IP Geolocation by DB-IP (Lite, $month), '
                      'looked up on the server.',
              style:
                  Theme.of(context).textTheme.bodySmall?.copyWith(color: muted),
            ),
          ),
          if (month.isNotEmpty)
            TextButton(
              onPressed: () => widget.openLink(Uri.https('db-ip.com', '/')),
              child: const Text('db-ip.com'),
            ),
        ],
      ),
    );
  }

  static String _counted(List<CountedItem> items) => items.isEmpty
      ? 'none'
      : items.map((i) => '${'${i.count}'.padLeft(5)}  ${i.value}').join('\n');

  Widget _fail2banTab(BuildContext context) {
    final details = widget.security.fail2ban;
    if (details == null) return _tooOld(context, 'no fail2ban details');
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (details.jails.isEmpty) const Text('No jails running.'),
          for (final jail in details.jails)
            _JailCard(jail: jail, ip: (ip) => _ip(ip)),
          const SizedBox(height: 12),
          _eventsHeader(context, details),
          const SizedBox(height: 4),
          _events(context, details),
        ],
      ),
    );
  }

  Widget _tooOld(BuildContext context, String what) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('sshd: ${widget.security.bannedNow} banned now, '
              '${widget.security.bannedTotal} total'),
          const SizedBox(height: 8),
          Text(
            'This server\'s server-health has $what yet. '
            'Update it with bin/install-tools.',
            style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      );

  Widget _eventsHeader(BuildContext context, Fail2banHealth details) => Row(
        children: [
          Expanded(
            child: Text('Recent events (server time, newest first)',
                style: Theme.of(context).textTheme.titleSmall),
          ),
          FilterChip(
            label: const Text('Bans only'),
            selected: bansOnly,
            onSelected: (value) => setState(() => bansOnly = value),
          ),
        ],
      );

  Widget _events(BuildContext context, Fail2banHealth details) {
    final events = details.events.reversed
        .where((e) => !bansOnly || e.action != 'Found')
        .toList();
    if (events.isEmpty) {
      return Text(bansOnly ? 'No bans in the log.' : 'No events in the log.');
    }
    final showJail = details.jails.length > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final event in events)
          _EventRow(event: event, showJail: showJail, ip: _ip(event.ip)),
      ],
    );
  }
}

class _Box extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _Box({required this.title, required this.children});

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 6),
              ...children,
            ],
          ),
        ),
      );
}

/// One user@IP. A new IP (first seen in these 24 h) or a password login is shown as a warning.
class _LoginRow extends StatelessWidget {
  final SshLogin login;

  /// The login came from this app's own address: a new IP there is no warning.
  final bool viewer;
  final Widget Function(TextStyle style) ip;

  const _LoginRow({required this.login, required this.ip, this.viewer = false});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final newIp = login.newIp && !viewer;
    final warn = newIp || login.methods.contains('password');
    final notes = [
      if (login.newIp) 'NEW IP',
      if (login.methods.contains('password')) 'password',
    ];
    final style = monoTextStyle.copyWith(
      color: warn ? colors.error : null,
      fontWeight: warn ? FontWeight.w600 : null,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 4, right: 8),
            child: Icon(warn ? Icons.warning_amber : Icons.login,
                size: 17, color: warn ? colors.error : colors.onSurfaceVariant),
          ),
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              children: [
                Text(login.user, style: style),
                ip(style),
                Text(
                  '×${login.count}  last ${login.last.replaceAll('T', ' ')}'
                  '${notes.isEmpty ? '' : '  ${notes.join(', ')}'}',
                  style: style,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _JailCard extends StatelessWidget {
  final Fail2banJail jail;
  final Widget Function(String ip) ip;

  const _JailCard({required this.jail, required this.ip});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Jail ${jail.name}', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            _Line(
                label: 'Failed logins',
                value:
                    '${jail.currentlyFailed} now, ${jail.totalFailed} total'),
            _Line(
                label: 'Banned',
                value: '${jail.bannedNow} now, ${jail.bannedTotal} total'),
            _Line(label: 'Rule', value: rule(jail)),
            _Line(
              label: 'Banned IPs',
              child: jail.banned.isEmpty
                  ? const SelectableText('none', style: monoTextStyle)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [for (final banned in jail.banned) ip(banned)],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// "ban for 1 h after 5 failures within 10 min".
  static String rule(Fail2banJail jail) {
    final parts = <String>[];
    if (jail.bantime != null) {
      parts.add(jail.bantime! < 0
          ? 'ban forever'
          : 'ban for ${duration(jail.bantime!)}');
    }
    if (jail.maxretry != null) {
      parts.add('after ${jail.maxretry} '
          '${jail.maxretry == 1 ? 'failure' : 'failures'}');
    }
    if (jail.findtime != null) parts.add('within ${duration(jail.findtime!)}');
    return parts.isEmpty ? 'unknown' : parts.join(' ');
  }
}

/// fail2ban times are seconds: "1 h", "10 min", "90 s".
String duration(int seconds) {
  if (seconds % 86400 == 0 && seconds >= 86400) return '${seconds ~/ 86400} d';
  if (seconds % 3600 == 0 && seconds >= 3600) return '${seconds ~/ 3600} h';
  if (seconds % 60 == 0 && seconds >= 60) return '${seconds ~/ 60} min';
  return '$seconds s';
}

class _Line extends StatelessWidget {
  final String label;
  final String value;

  /// Shown instead of [value], for rows of IP addresses.
  final Widget? child;

  const _Line({required this.label, this.value = '', this.child});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 130,
              child: Text(label,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            Expanded(
                child: child ?? SelectableText(value, style: monoTextStyle)),
          ],
        ),
      );
}

class _EventRow extends StatelessWidget {
  final Fail2banEvent event;
  final bool showJail;
  final Widget ip;

  const _EventRow(
      {required this.event, required this.showJail, required this.ip});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = event.isBan
        ? colors.error
        : event.action == 'Unban'
            ? (dark ? Colors.green.shade300 : Colors.green.shade800)
            : colors.onSurfaceVariant;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        children: [
          SizedBox(width: 165, child: Text(event.time, style: monoTextStyle)),
          if (showJail)
            SizedBox(width: 90, child: Text(event.jail, style: monoTextStyle)),
          SizedBox(
            width: 100,
            child: Text(
              event.action,
              style: monoTextStyle.copyWith(
                color: color,
                fontWeight: event.action == 'Found' ? null : FontWeight.w600,
              ),
            ),
          ),
          Expanded(child: Align(alignment: Alignment.centerLeft, child: ip)),
        ],
      ),
    );
  }
}
