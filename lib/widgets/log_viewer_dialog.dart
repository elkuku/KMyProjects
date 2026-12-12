import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../support/log_entries.dart';

/// Shows a site's parsed app log: every entry newest first, filterable by level and text,
/// each one expandable to its full message, exception and context. [load] reads the log (again
/// on refresh); [levels] preselects the shown levels, null shows all.
Future<void> showLogViewerDialog(
  BuildContext context, {
  required String title,
  required Future<LogEntries> Function() load,
  Set<String>? levels,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) =>
          LogViewerDialog(title: title, load: load, initialLevels: levels),
    );

class LogViewerDialog extends StatefulWidget {
  final String title;
  final Future<LogEntries> Function() load;
  final Set<String>? initialLevels;

  const LogViewerDialog(
      {super.key, required this.title, required this.load, this.initialLevels});

  @override
  State<LogViewerDialog> createState() => _LogViewerDialogState();
}

class _LogViewerDialogState extends State<LogViewerDialog> {
  late Future<LogEntries> _future;
  Set<String>? _levels;
  String _query = '';
  final _expanded = <int>{};

  @override
  void initState() {
    super.initState();
    _levels = widget.initialLevels;
    _future = widget.load();
  }

  void _refresh() => setState(() {
        _expanded.clear();
        _future = widget.load();
      });

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxWidth: 1100, maxHeight: size.height * 0.85, minHeight: 300),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
          child: FutureBuilder<LogEntries>(
            future: _future,
            builder: (context, snapshot) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(context, snapshot),
                const SizedBox(height: 8),
                Expanded(child: _body(context, snapshot)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, AsyncSnapshot<LogEntries> snapshot) =>
      Row(
        children: [
          Expanded(
            child: Text(widget.title,
                style: Theme.of(context).textTheme.titleLarge,
                overflow: TextOverflow.ellipsis),
          ),
          IconButton(
            tooltip: 'Reload',
            icon: const Icon(Icons.refresh),
            onPressed: snapshot.connectionState == ConnectionState.done
                ? _refresh
                : null,
          ),
          IconButton(
            tooltip: 'Close',
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      );

  Widget _body(BuildContext context, AsyncSnapshot<LogEntries> snapshot) {
    if (snapshot.connectionState != ConnectionState.done) {
      return const Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: SelectableText('Could not read the log:\n${snapshot.error}',
            textAlign: TextAlign.center),
      );
    }
    final log = snapshot.requireData;
    final theme = Theme.of(context);
    final counts = <String, int>{};
    for (final entry in log.entries) {
      counts[entry.level] = (counts[entry.level] ?? 0) + 1;
    }
    final present = counts.keys.toList()
      ..sort((a, b) {
        final ia = logLevels.indexOf(a), ib = logLevels.indexOf(b);
        return (ia < 0 ? 99 : ia).compareTo(ib < 0 ? 99 : ib);
      });
    final query = _query.toLowerCase();
    final shown = [
      for (final (i, entry) in log.entries.indexed)
        if ((_levels == null || _levels!.contains(entry.level)) &&
            (query.isEmpty || entry.plainText.toLowerCase().contains(query)))
          (i, entry),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilterChip(
              label: Text('All ${log.entries.length}'),
              selected: _levels == null,
              onSelected: (_) => setState(() => _levels = null),
            ),
            for (final level in present)
              FilterChip(
                avatar: CircleAvatar(
                    backgroundColor: levelColors(context, level).$1, radius: 6),
                label: Text('$level ${counts[level]}'),
                selected: _levels?.contains(level) ?? false,
                onSelected: (selected) => setState(() {
                  final next = {...?_levels};
                  selected ? next.add(level) : next.remove(level);
                  _levels = next.isEmpty ? null : next;
                }),
              ),
            SizedBox(
              width: 260,
              child: TextField(
                decoration: const InputDecoration(
                  isDense: true,
                  prefixIcon: Icon(Icons.search, size: 18),
                  hintText: 'Search messages',
                  border: OutlineInputBorder(),
                ),
                onChanged: (value) => setState(() => _query = value),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: shown.isEmpty
              ? Center(
                  child: Text(log.entries.isEmpty
                      ? 'No log entries.'
                      : 'No entries match the filter.'))
              : ListView.separated(
                  itemCount: shown.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final (key, entry) = shown[index];
                    return LogEntryTile(
                      entry: entry,
                      expanded: _expanded.contains(key),
                      onToggle: () => setState(() => _expanded.contains(key)
                          ? _expanded.remove(key)
                          : _expanded.add(key)),
                    );
                  },
                ),
        ),
        const SizedBox(height: 6),
        Text(
          '${shown.length} of ${log.entries.length} entries, newest first · '
          'read from ${log.sources.map(_fileName).join(', ')}',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }

  static String _fileName(String source) {
    final slash = source.lastIndexOf('/');
    return slash < 0 ? source : source.substring(slash + 1);
  }
}

/// Background and foreground of a level's pill: red shades for CRITICAL and worse and for
/// ERROR, orange for WARNING, neutral for the rest.
(Color, Color) levelColors(BuildContext context, String level) {
  final colors = Theme.of(context).colorScheme;
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (level) {
    'EMERGENCY' || 'ALERT' || 'CRITICAL' => (colors.error, colors.onError),
    'ERROR' => (colors.errorContainer, colors.onErrorContainer),
    'WARNING' => dark
        ? (Colors.orange.shade900, Colors.orange.shade50)
        : (Colors.orange.shade100, Colors.orange.shade900),
    'DEBUG' => (colors.surfaceContainerHighest, colors.onSurfaceVariant),
    _ => (colors.secondaryContainer, colors.onSecondaryContainer),
  };
}

/// One log entry: a single line (time, level, channel, message) that expands to the full
/// message, the exception and the context, all selectable.
class LogEntryTile extends StatelessWidget {
  final LogEntry entry;
  final bool expanded;
  final VoidCallback onToggle;

  const LogEntryTile(
      {super.key,
      required this.entry,
      required this.expanded,
      required this.onToggle});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant, fontFamily: 'monospace');
    final (bg, fg) = levelColors(context, entry.level);
    return InkWell(
      onTap: onToggle,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(expanded ? Icons.expand_more : Icons.chevron_right,
                    size: 18),
                const SizedBox(width: 4),
                SizedBox(
                  width: 150,
                  child: Text(entry.time.replaceFirst('T', ' '), style: muted),
                ),
                Container(
                  width: 78,
                  padding: const EdgeInsets.symmetric(vertical: 1),
                  decoration: BoxDecoration(
                      color: bg, borderRadius: BorderRadius.circular(4)),
                  child: Text(entry.level,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall
                          ?.copyWith(color: fg, fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 90,
                  child: Text(entry.channel,
                      style: muted, overflow: TextOverflow.ellipsis),
                ),
                Expanded(
                  child: Text(
                    entry.message,
                    maxLines: expanded ? null : 1,
                    overflow: expanded ? null : TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            if (expanded) _details(context),
          ],
        ),
      ),
    );
  }

  Widget _details(BuildContext context) {
    final theme = Theme.of(context);
    const mono = TextStyle(fontFamily: 'monospace', fontSize: 12.5);
    final label =
        theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600);
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 8, 4, 4),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Message', style: label),
            SelectableText(entry.message, style: mono),
            if (entry.exception case final e?) ...[
              const SizedBox(height: 10),
              Text('Exception', style: label),
              SelectableText.rich(
                TextSpan(style: mono, children: [
                  TextSpan(
                      text: e.className,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  if (e.code != null) TextSpan(text: ' (code ${e.code})'),
                  if (e.message.isNotEmpty) TextSpan(text: '\n${e.message}'),
                  if (e.file.isNotEmpty)
                    TextSpan(
                        text: '\nat ${e.file}',
                        style: TextStyle(color: theme.colorScheme.primary)),
                ]),
              ),
            ],
            if (entry.context case final c?) ...[
              const SizedBox(height: 10),
              Text('Context', style: label),
              SelectableText(_pretty(c), style: mono),
            ],
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                icon: const Icon(Icons.copy, size: 16),
                label: const Text('Copy'),
                onPressed: () =>
                    Clipboard.setData(ClipboardData(text: entry.plainText)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _pretty(String json) {
    try {
      return const JsonEncoder.withIndent('  ').convert(jsonDecode(json));
    } on FormatException {
      return json;
    }
  }
}
