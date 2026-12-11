import 'package:flutter/material.dart';

import '../screens/changes_screen.dart' show monoTextStyle;
import '../support/deployer.dart' show RunFunction, RunInputFunction;
import '../support/server.dart';
import 'env_text_controller.dart';
import 'push_log_view.dart';

/// Edits a KMyServer site's shared/.env.local through `site-env <site> show|save`.
/// The text exists only in this dialog: nothing is written on this computer, and it
/// reaches the server on stdin, never on a command line. Saving applies it inside the
/// project's maintenance mode (see KMyServer bin/site-env).
Future<void> showEnvEditorDialog(
  BuildContext context, {
  required Server server,
  required String siteName,
  required RunFunction run,
  required RunInputFunction runInput,
}) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => EnvEditorDialog(
        server: server,
        siteName: siteName,
        run: run,
        runInput: runInput,
      ),
    );

enum _Stage { loading, loadFailed, editing, saving, saved, saveFailed }

class EnvEditorDialog extends StatefulWidget {
  final Server server;
  final String siteName;
  final RunFunction run;
  final RunInputFunction runInput;

  const EnvEditorDialog({
    super.key,
    required this.server,
    required this.siteName,
    required this.run,
    required this.runInput,
  });

  @override
  State<EnvEditorDialog> createState() => _EnvEditorDialogState();
}

class _EnvEditorDialogState extends State<EnvEditorDialog> {
  final text = EnvTextController();
  final scroll = ScrollController();
  final sideways = ScrollController();
  final List<String> output = [];
  String original = '';
  _Stage stage = _Stage.loading;
  int exitCode = 0;

  List<String> _args(String action) => widget.server
      .sshArgs('root', ['/usr/local/sbin/site-env', widget.siteName, action]);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    text.dispose();
    scroll.dispose();
    sideways.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final lines = <String>[];
    int code;
    try {
      code = await widget.run('ssh', _args('show'), lines.add);
    } catch (e) {
      lines.add('$e');
      code = -1;
    }
    if (!mounted) return;
    setState(() {
      exitCode = code;
      if (code == 0) {
        original = lines.isEmpty ? '' : '${lines.join('\n')}\n';
        text.text = original;
        stage = _Stage.editing;
      } else {
        output
          ..clear()
          ..addAll(lines);
        stage = _Stage.loadFailed;
      }
    });
  }

  Future<void> _save() async {
    var content = text.text;
    if (!content.endsWith('\n')) content = '$content\n';
    setState(() {
      output.clear();
      stage = _Stage.saving;
    });
    int code;
    try {
      code = await widget.runInput('ssh', _args('save'), content, (line) {
        if (mounted) setState(() => output.add(line));
      });
    } catch (e) {
      output.add('$e');
      code = -1;
    }
    if (!mounted) return;
    setState(() {
      exitCode = code;
      stage = code == 0 ? _Stage.saved : _Stage.saveFailed;
      if (code == 0) original = content;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final changed = text.text != original;
    final problem = EnvTextController.problem(text.text);

    final Widget body = switch (stage) {
      _Stage.loading => const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: LinearProgressIndicator(),
        ),
      _Stage.editing => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'shared/.env.local on ${widget.server.name}. One KEY=value per line; '
              'saving keeps a backup and applies it in maintenance mode.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            // No wrapping: long values scroll sideways, so every line on
            // screen is one line of the file.
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(
                    color: problem == null ? colors.outline : colors.error),
                borderRadius: BorderRadius.circular(4),
              ),
              child: LayoutBuilder(
                builder: (context, box) => Scrollbar(
                  controller: sideways,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: sideways,
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minWidth: box.maxWidth),
                      child: IntrinsicWidth(
                        child: TextField(
                          controller: text,
                          maxLines: 22,
                          minLines: 8,
                          style: monoTextStyle.copyWith(fontSize: 12.5),
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.fromLTRB(12, 12, 12, 16),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (problem != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(problem,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: colors.error)),
              ),
            const SizedBox(height: 6),
            Text(
              'The values are shown in plain text and are not stored on this computer.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
        ),
      _ => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (stage == _Stage.saving) const LinearProgressIndicator(),
            if (stage == _Stage.loadFailed || stage == _Stage.saveFailed)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  stage == _Stage.loadFailed
                      ? exitCode == 127
                          ? 'site-env is not installed on ${widget.server.name}: '
                              'run bin/install-tools in KMyServer'
                          : 'Could not read .env.local (exit $exitCode)'
                      : 'Saving failed (exit $exitCode): check the output',
                  style: TextStyle(
                      color: colors.error, fontWeight: FontWeight.w600),
                ),
              ),
            if (stage == _Stage.saved)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text('Saved and applied.'),
              ),
            SizedBox(
              height: 220,
              child: PushLogView(
                output: output,
                raw: true,
                running: stage == _Stage.saving,
                controller: scroll,
              ),
            ),
          ],
        ),
    };

    return AlertDialog(
      icon: const Icon(Icons.key_outlined),
      title: Text('.env.local of ${widget.siteName}'),
      content: SizedBox(
          width: (MediaQuery.sizeOf(context).width * 0.85).clamp(480, 1100),
          child: SingleChildScrollView(child: body)),
      actions: switch (stage) {
        _Stage.editing => [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: changed && problem == null ? _save : null,
              icon: const Icon(Icons.save_outlined),
              label: const Text('Save and apply'),
            ),
          ],
        _Stage.saveFailed => [
            TextButton(
              onPressed: () => setState(() => stage = _Stage.editing),
              child: const Text('Back to the editor'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        _Stage.loading || _Stage.saving => const [],
        _ => [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
      },
    );
  }
}
