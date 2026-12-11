import 'package:flutter/material.dart';

import '../screens/changes_screen.dart' show monoTextStyle;
import '../support/server.dart';

/// The edited servers, and which existing servers got a new name (old → new), so
/// the projects' environments on them can follow the rename.
typedef ServersEdit = ({List<Server> servers, Map<String, String> renames});

/// Lets the user add, edit and remove servers. Returns the new list and the renames,
/// or null if cancelled.
Future<ServersEdit?> showServersDialog(
        BuildContext context, List<Server> servers) =>
    showDialog<ServersEdit>(
      context: context,
      builder: (_) => _ServersDialog(servers: servers),
    );

class _ServersDialog extends StatefulWidget {
  final List<Server> servers;

  const _ServersDialog({required this.servers});

  @override
  State<_ServersDialog> createState() => _ServersDialogState();
}

class _ServersDialogState extends State<_ServersDialog> {
  late final List<Server> servers = [...widget.servers];

  /// The name each entry had when the dialog opened; null for added servers.
  late final List<String?> original = [
    for (final server in widget.servers) server.name
  ];

  Map<String, String> get renames => {
        for (final (i, server) in servers.indexed)
          if (original[i] case final old? when old != server.name)
            old: server.name,
      };

  Future<void> _edit([int? index]) async {
    final server = await showDialog<Server>(
      context: context,
      builder: (_) => _ServerForm(
        server: index == null ? null : servers[index],
        takenNames: {
          for (final (i, s) in servers.indexed)
            if (i != index) s.name
        },
      ),
    );
    if (server == null) return;

    setState(() {
      if (index == null) {
        servers.add(server);
        original.add(null);
      } else {
        servers[index] = server;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      icon: const Icon(Icons.dns_outlined),
      title: const Text('Servers'),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
                'Each server is reached through a git remote of the same name in the sites\' '
                'repositories. The active server (in the app bar) is where all sites deploy.'),
            const SizedBox(height: 12),
            if (servers.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('No servers yet.'),
              ),
            for (final (index, server) in servers.indexed)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(server.isKMyServer
                    ? Icons.rocket_launch
                    : Icons.dns_outlined),
                title: Text(server.name),
                subtitle: Text(
                  'remote ${server.remote}'
                  '${server.isKMyServer ? ' · KMyServer ${server.sshHost}${server.sshPort == null ? '' : ':${server.sshPort}'}' : ''}'
                  '${server.isPlesk ? ' · Plesk health ${server.healthSshHost}' : ''}'
                  '${server.hasUrl ? ' · ${server.effectiveBaseUrl}' : ' · base URL missing'}',
                  style: monoTextStyle.copyWith(fontSize: 12),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Edit ${server.name}',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => _edit(index),
                    ),
                    IconButton(
                      tooltip: 'Remove ${server.name}',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => setState(() {
                        servers.removeAt(index);
                        original.removeAt(index);
                      }),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            TextButton.icon(
              onPressed: () => _edit(),
              icon: const Icon(Icons.add),
              label: const Text('Add server'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).pop((servers: servers, renames: renames)),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _ServerForm extends StatefulWidget {
  final Server? server;
  final Set<String> takenNames;

  const _ServerForm({this.server, required this.takenNames});

  @override
  State<_ServerForm> createState() => _ServerFormState();
}

String? _portError(String? text) {
  text = (text ?? '').trim();
  final n = int.tryParse(text);
  return text.isEmpty || (n != null && n > 0 && n < 65536) ? null : 'Port?';
}

class _ServerFormState extends State<_ServerForm> {
  final form = GlobalKey<FormState>();
  late final name = TextEditingController(text: widget.server?.name);
  late final remote = TextEditingController(text: widget.server?.remote);
  late final host = TextEditingController(text: widget.server?.sshHost);
  late final port =
      TextEditingController(text: widget.server?.sshPort?.toString() ?? '');
  late ServerHealthKind healthKind =
      widget.server?.healthKind ?? ServerHealthKind.none;
  late final healthHost =
      TextEditingController(text: widget.server?.healthSshHost);
  // Editing an old server converts its domain suffix and port into one base URL.
  late final baseUrl =
      TextEditingController(text: widget.server?.effectiveBaseUrl ?? '');
  late bool isVm = widget.server?.isVm ?? false;
  late final vmScript = TextEditingController(
      text: widget.server?.vmScript ?? Server.defaultVmScript);

  @override
  void dispose() {
    for (final c in [name, remote, host, port, baseUrl, healthHost, vmScript]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (!form.currentState!.validate()) return;
    final plesk = healthKind == ServerHealthKind.plesk;
    Navigator.of(context).pop(Server(
      name: name.text.trim(),
      remote: remote.text.trim(),
      // The two SSH targets are mutually exclusive: Plesk never gets KMyServer actions.
      sshHost: plesk ? '' : host.text.trim(),
      sshPort: plesk ? null : int.tryParse(port.text.trim()),
      baseUrl: baseUrl.text.trim(),
      healthKind: healthKind,
      healthSshHost: plesk ? healthHost.text.trim() : '',
      isVm: !plesk && isVm,
      vmScript: vmScript.text.trim().isEmpty
          ? Server.defaultVmScript
          : vmScript.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text(widget.server == null ? 'Add server' : 'Edit server'),
      content: SizedBox(
        width: 440,
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: name,
                autofocus: true,
                decoration: const InputDecoration(
                    labelText: 'Name', hintText: 'New server'),
                validator: (text) => (text ?? '').trim().isEmpty
                    ? 'Enter a name'
                    : widget.takenNames.contains(text!.trim())
                        ? 'There is a server with this name'
                        : null,
              ),
              TextFormField(
                controller: remote,
                decoration: const InputDecoration(
                    labelText: 'Git remote', hintText: 'kmyserver'),
                validator: (text) => Server.remoteError(text ?? ''),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: baseUrl,
                decoration: const InputDecoration(
                  labelText: 'Server base URL',
                  hintText: 'https://vm.localhost:8443',
                  helperText: 'Projects add only a subdomain to this address',
                ),
                keyboardType: TextInputType.url,
                validator: (text) => Server.urlError(text ?? ''),
              ),
              const SizedBox(height: 16),
              const Align(
                alignment: Alignment.centerLeft,
                child:
                    Text('KMyServer only (to create sites from a template):'),
              ),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: host,
                      decoration: const InputDecoration(
                          labelText: 'SSH host', hintText: 'new.example.com'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 90,
                    child: TextFormField(
                      controller: port,
                      decoration: const InputDecoration(
                          labelText: 'Port', hintText: '22'),
                      validator: _portError,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: isVm,
                title: const Text('Local VM'),
                subtitle: const Text(
                    'Show Start VM; runs only <vm script> start, no stop/reset/ssh'),
                onChanged: healthKind == ServerHealthKind.plesk
                    ? null
                    : (value) => setState(() => isVm = value ?? false),
              ),
              if (isVm) ...[
                const SizedBox(height: 8),
                TextFormField(
                  controller: vmScript,
                  decoration: const InputDecoration(
                    labelText: 'VM script',
                    hintText: Server.defaultVmScript,
                    helperText: 'Local executable; fixed "start" argument only',
                  ),
                  validator: (text) => (text ?? '').trim().isEmpty
                      ? 'Enter the VM script'
                      : null,
                ),
              ],
              const SizedBox(height: 16),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text('Health check (read-only):'),
              ),
              DropdownButtonFormField<ServerHealthKind>(
                initialValue: healthKind,
                decoration: const InputDecoration(
                  labelText: 'Health type',
                  helperText:
                      'Plesk uses its own SSH target and has no write actions',
                ),
                items: const [
                  DropdownMenuItem(
                      value: ServerHealthKind.none, child: Text('None')),
                  DropdownMenuItem(
                      value: ServerHealthKind.plesk, child: Text('Plesk')),
                ],
                onChanged: (value) => setState(() {
                  healthKind = value ?? ServerHealthKind.none;
                  if (healthKind == ServerHealthKind.plesk) {
                    host.clear();
                    isVm = false;
                  }
                }),
              ),
              if (healthKind == ServerHealthKind.plesk) ...[
                const SizedBox(height: 8),
                TextFormField(
                  controller: healthHost,
                  decoration: const InputDecoration(
                    labelText: 'Plesk SSH target',
                    hintText: 'root@example.com',
                    helperText: 'No password or port; read-only script only',
                  ),
                  validator: (text) => Server.healthHostError(text ?? ''),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('OK')),
      ],
    );
  }
}
