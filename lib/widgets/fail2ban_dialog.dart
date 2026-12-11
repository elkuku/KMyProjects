import 'package:flutter/material.dart';

import '../screens/changes_screen.dart' show monoTextStyle;
import '../support/server_health.dart';

/// Shows fail2ban's jails, their settings and banned IPs, and the newest log events from a
/// server-health report. Read-only: nothing on the server changes.
Future<void> showFail2banDialog(
  BuildContext context, {
  required SecurityHealth security,
  String generatedAt = '',
}) =>
    showDialog<void>(
      context: context,
      builder: (_) =>
          Fail2banDialog(security: security, generatedAt: generatedAt),
    );

class Fail2banDialog extends StatefulWidget {
  final SecurityHealth security;
  final String generatedAt;

  const Fail2banDialog({
    super.key,
    required this.security,
    this.generatedAt = '',
  });

  @override
  State<Fail2banDialog> createState() => _Fail2banDialogState();
}

class _Fail2banDialogState extends State<Fail2banDialog> {
  bool bansOnly = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final details = widget.security.fail2ban;
    final subtitle = [
      if (details != null && details.version.isNotEmpty)
        'fail2ban ${details.version}',
      if (widget.generatedAt.isNotEmpty) 'report of ${widget.generatedAt}',
    ].join(' · ');

    return AlertDialog(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('fail2ban'),
          if (subtitle.isNotEmpty)
            Text(subtitle,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
      content: SizedBox(
        width: 640,
        child: details == null
            ? _tooOld(context)
            : SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (details.jails.isEmpty) const Text('No jails running.'),
                    for (final jail in details.jails) _JailCard(jail: jail),
                    const SizedBox(height: 12),
                    _eventsHeader(context, details),
                    const SizedBox(height: 4),
                    _events(context, details),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Widget _tooOld(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('sshd: ${widget.security.bannedNow} banned now, '
              '${widget.security.bannedTotal} total'),
          const SizedBox(height: 8),
          Text(
            'This server\'s server-health has no fail2ban details yet. '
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
        for (final event in events) _EventRow(event: event, showJail: showJail),
      ],
    );
  }
}

class _JailCard extends StatelessWidget {
  final Fail2banJail jail;

  const _JailCard({required this.jail});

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
              value: jail.banned.isEmpty ? 'none' : jail.banned.join('\n'),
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

  const _Line({required this.label, required this.value});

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
            Expanded(child: SelectableText(value, style: monoTextStyle)),
          ],
        ),
      );
}

class _EventRow extends StatelessWidget {
  final Fail2banEvent event;
  final bool showJail;

  const _EventRow({required this.event, required this.showJail});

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
          Expanded(child: SelectableText(event.ip, style: monoTextStyle)),
        ],
      ),
    );
  }
}
