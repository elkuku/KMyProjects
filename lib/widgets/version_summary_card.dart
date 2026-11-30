import 'package:flutter/material.dart';

import '../screens/changes_screen.dart' show monoTextStyle;
import '../support/plural.dart';
import '../support/version_check.dart';

/// The server half of the read-only version/security check, shown in the left
/// pane beside the project list. The status panel there already reports the
/// Plesk version, OS and update count, so this card only adds what is missing:
/// PHP versions, security candidates and the overall count. Project details
/// live in the expanded rows of the list itself.
class VersionSummaryCard extends StatelessWidget {
  final VersionReport? report;
  final bool checking;

  const VersionSummaryCard({super.key, this.report, this.checking = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final report = this.report;

    return Card(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.dns_outlined,
                    size: 18, color: colors.onSurfaceVariant),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Version / security check',
                        style: theme.textTheme.titleSmall,
                      ),
                      if (report != null && report.generatedAt != null)
                        Text(
                          report.generatedAt!
                              .toLocal()
                              .toString()
                              .replaceFirst('T', ' ')
                              .substring(0, 16),
                          style: theme.textTheme.labelSmall
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
                if (checking) ...[
                  const SizedBox(width: 8),
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            if (report == null)
              _checkingOrWaiting()
            else ...[
              _Summary(
                urgent: report.hasUrgent,
                headline: report.hasUrgent
                    ? 'URGENT: ${countLabel(report.urgentTotal, 'issue')}'
                    : 'No security issues',
                detail: [
                  '${countLabel(report.projects.length, 'project')} checked',
                  '${advisoryCount(report.urgentAdvisories)} in '
                      '${countLabel(report.urgentProjects, 'project')}',
                  if (report.outdatedAssetCount > 0)
                    countLabel(report.outdatedAssetCount, 'outdated asset'),
                  if (report.outdatedRecipeCount > 0)
                    countLabel(report.outdatedRecipeCount, 'outdated recipe'),
                  if (report.server != null)
                    countLabel(report.urgentUpdates, 'server update'),
                ].join(' · '),
              ),
              if (report.serverError case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(error, style: TextStyle(color: colors.error)),
                ),
              if (report.server case final server?) ...[
                const SizedBox(height: 10),
                // Plesk version, OS and update count are in the status pane above;
                // repeating them here would show the same values twice on the left.
                if (server.phpVersion.isNotEmpty)
                  _Row(label: 'PHP CLI', value: server.phpVersion),
                if (server.phpFpm.isNotEmpty)
                  _Row(label: 'PHP FPM', value: server.phpFpm),
                const SizedBox(height: 8),
                _StatusLine(
                  ok: server.urgentUpdates == 0,
                  label: server.urgentUpdates == 0
                      ? 'No security updates in '
                          '${countLabel(server.pendingUpdates, 'apt candidate')}'
                      : 'URGENT: '
                          '${countLabel(server.urgentUpdates, 'security update')}',
                ),
                for (final update in server.updates)
                  _PackageRow(
                    name: update.name,
                    versions: update.version.isEmpty
                        ? update.origin
                        : '${update.version}  ${update.origin}',
                    warning: update.security,
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  // The header already has the spinner; don't repeat it in the body.
  Widget _checkingOrWaiting() => Text(
        checking
            ? 'Checking the server and saved projects…'
            : 'No check has run yet.',
        overflow: TextOverflow.ellipsis,
      );
}

class _Summary extends StatelessWidget {
  final bool urgent;
  final String headline;
  final String detail;

  const _Summary(
      {required this.urgent, required this.headline, required this.detail});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final foreground =
        urgent ? colors.onErrorContainer : colors.onPrimaryContainer;

    return Container(
      decoration: BoxDecoration(
        color: urgent ? colors.errorContainer : colors.primaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Icon(
            urgent ? Icons.warning_amber : Icons.verified_outlined,
            color: foreground,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(headline,
                    style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700, color: foreground)),
                Text(detail,
                    style:
                        theme.textTheme.bodySmall?.copyWith(color: foreground)),
              ],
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

  const _StatusLine({required this.ok, required this.label});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Icon(ok ? Icons.check_circle_outline : Icons.warning_amber,
              size: 16, color: ok ? null : colors.error),
          const SizedBox(width: 6),
          Expanded(
            child: Text(label,
                style: TextStyle(
                    color: ok ? null : colors.error,
                    fontWeight: ok ? null : FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String value;

  const _Row({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 100,
              child: Text(label,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            Expanded(child: Text(value, style: monoTextStyle)),
          ],
        ),
      );
}

class _PackageRow extends StatelessWidget {
  final String name;
  final String versions;
  final bool warning;

  const _PackageRow(
      {required this.name, required this.versions, this.warning = false});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (warning)
            Padding(
              padding: const EdgeInsets.only(top: 2, right: 4),
              child: Icon(Icons.warning_amber, size: 13, color: colors.error),
            ),
          SizedBox(
            width: 150,
            child: Text(name,
                style: TextStyle(
                    fontSize: 12,
                    color: warning ? colors.error : null,
                    fontWeight: warning ? FontWeight.w600 : null)),
          ),
          Expanded(
            child: Text(versions, style: monoTextStyle.copyWith(fontSize: 11)),
          ),
        ],
      ),
    );
  }
}
