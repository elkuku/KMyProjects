import 'package:flutter/material.dart';

import '../screens/changes_screen.dart' show monoTextStyle;
import '../support/repo_status.dart';

/// The undeployed commits as text lines, "abc1234 Subject", for a tooltip; says how many
/// more there are when [RepoStatus.undeployedCommits] does not list them all.
String undeployedCommitLines(RepoStatus status) {
  final commits = status.undeployedCommits;
  if (commits.isEmpty) return '';

  final lines = [
    for (final commit in commits) '${commit.shortHash}  ${commit.subject}'
  ];
  final more = (status.undeployed ?? 0) - commits.length;
  if (more > 0) lines.add('… and $more more');

  return lines.join('\n');
}

/// The commits that are not deployed yet, newest first: short hash and message.
class UndeployedCommitList extends StatelessWidget {
  final RepoStatus status;

  const UndeployedCommitList({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final commits = status.undeployedCommits;
    if (commits.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final hashStyle = monoTextStyle.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        fontSize: theme.textTheme.bodySmall?.fontSize);
    final more = (status.undeployed ?? 0) - commits.length;

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      constraints: const BoxConstraints(maxHeight: 220),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final commit in commits)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    SelectableText(commit.shortHash, style: hashStyle),
                    const SizedBox(width: 8),
                    Expanded(child: SelectableText(commit.subject)),
                  ],
                ),
              ),
            if (more > 0)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text('… and $more more',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ),
          ],
        ),
      ),
    );
  }
}
