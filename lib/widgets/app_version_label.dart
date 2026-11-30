import 'package:flutter/material.dart';

import '../support/app_version.dart' show appVersionLabel;

/// Two-line app bar title: the app name and its version/build time.
class AppVersionTitle extends StatelessWidget {
  final String title;
  final String? buildStamp;

  const AppVersionTitle({super.key, required this.title, this.buildStamp});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          overflow: TextOverflow.ellipsis,
        ),
        Text(
          appVersionLabel(buildStamp),
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}
