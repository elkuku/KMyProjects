import 'package:flutter/material.dart';

import '../screens/changes_screen.dart' show monoTextStyle;
import '../support/deployer.dart' show RunFunction;
import '../support/repo_status.dart';
import '../support/server.dart';
import 'push_log_view.dart';

enum VmAction { start, stop }

/// Asks before starting a local VM. Only fixed `<vmScript> start` is run.
Future<bool> showVmStartDialog(
  BuildContext context, {
  required Server server,
  required RunFunction run,
}) async {
  return _showVmDialog(context,
      server: server, run: run, action: VmAction.start);
}

/// Asks before stopping a local VM. Only fixed `<vmScript> stop` is run.
Future<bool> showVmStopDialog(
  BuildContext context, {
  required Server server,
  required RunFunction run,
}) async {
  return _showVmDialog(context,
      server: server, run: run, action: VmAction.stop);
}

Future<bool> _showVmDialog(
  BuildContext context, {
  required Server server,
  required RunFunction run,
  required VmAction action,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => VmStartDialog(server: server, run: run, action: action),
  );
  return result ?? false;
}

String _title(VmAction action) => switch (action) {
      VmAction.start => 'Start VM',
      VmAction.stop => 'Stop VM',
    };

enum _VmStage { confirm, running, done, failed }

class VmStartDialog extends StatefulWidget {
  final Server server;
  final RunFunction run;
  final VmAction action;

  const VmStartDialog({
    super.key,
    required this.server,
    required this.run,
    this.action = VmAction.start,
  });

  @override
  State<VmStartDialog> createState() => _VmStartDialogState();
}

class _VmStartDialogState extends State<VmStartDialog> {
  _VmStage stage = _VmStage.confirm;
  final List<String> output = [];
  int exitCode = 0;
  final scroll = ScrollController();

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  String get executable => RepoStatus.expandHome(widget.server.vmScript);

  Future<void> _start() async {
    setState(() {
      stage = _VmStage.running;
      output.clear();
    });

    int code;
    try {
      code = await widget.run(
        executable,
        widget.action == VmAction.start ? const ['start'] : const ['stop'],
        (line) {
          if (!mounted) return;
          setState(() => output.add(line));
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (scroll.hasClients) {
              scroll.jumpTo(scroll.position.maxScrollExtent);
            }
          });
        },
      );
    } catch (e) {
      output.add('$e');
      code = -1;
    }

    if (!mounted) return;
    setState(() {
      exitCode = code;
      output.add('== exit $code');
      stage = code == 0 ? _VmStage.done : _VmStage.failed;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AlertDialog(
      scrollable: true,
      icon: Icon(switch (stage) {
        _VmStage.done => Icons.check_circle,
        _VmStage.failed => Icons.error,
        _ => widget.action == VmAction.stop
            ? Icons.stop_circle_outlined
            : Icons.play_circle_outline,
      }),
      iconColor: switch (stage) {
        _VmStage.done => Colors.green,
        _VmStage.failed => theme.colorScheme.error,
        _ => null,
      },
      title: Text(switch (stage) {
        _VmStage.confirm => '${_title(widget.action)} ${widget.server.name}?',
        _VmStage.running => '${_title(widget.action)} …',
        _VmStage.done => '${_title(widget.action)} finished',
        _VmStage.failed => '${_title(widget.action)} failed',
      }),
      content: SizedBox(
        width: 600,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (stage == _VmStage.confirm) ...[
              Text(
                widget.action == VmAction.start
                    ? 'Start this local VM. This is not a remote shell command and not a server change.'
                    : 'Cleanly stop this local VM. This is not a remote shell command; nothing on the VM is deleted.',
              ),
              const SizedBox(height: 10),
              Text(
                '$executable ${widget.action.name}',
                style: monoTextStyle.copyWith(
                    fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 10),
              const Text(
                  'Only this fixed argument is run. `reset`, `ssh`, deploys and arbitrary commands are not exposed.'),
            ] else ...[
              if (stage == _VmStage.running) const LinearProgressIndicator(),
              const SizedBox(height: 8),
              PushLogView(
                output: output,
                raw: true,
                running: stage == _VmStage.running,
                controller: scroll,
              ),
              if (stage == _VmStage.done || stage == _VmStage.failed)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('Exit code: $exitCode',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: stage == _VmStage.running
              ? null
              : () => Navigator.of(context).pop(false),
          child: Text(stage == _VmStage.confirm ? 'Cancel' : 'Close'),
        ),
        if (stage == _VmStage.confirm)
          FilledButton.icon(
            onPressed: _start,
            icon: Icon(
                widget.action == VmAction.stop ? Icons.stop : Icons.play_arrow),
            label: Text(_title(widget.action)),
          ),
        if (stage == _VmStage.done || stage == _VmStage.failed)
          FilledButton(
            onPressed: () => Navigator.of(context).pop(stage == _VmStage.done),
            child: Text(stage == _VmStage.done ? 'Reload' : 'Close'),
          ),
      ],
    );
  }
}
