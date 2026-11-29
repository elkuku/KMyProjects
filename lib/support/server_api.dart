import 'dart:convert';
import 'dart:io';

import 'deployer.dart';
import 'server.dart';
import 'server_health.dart';

/// Reads a server's status over SSH. Commands are fixed: no free-form input is sent.
typedef FetchServerHealth = Future<ServerHealth> Function(Server server);

class ServerApi {
  final RunFunction run;

  /// The workstation-side script from KMyServer's `bin/plesk-health`. Install it in
  /// `~/.local/bin`; no script or secret is stored in the app.
  final String pleskHealth;

  ServerApi({RunFunction? run, String? pleskHealth})
      : run = run ?? runCommand,
        pleskHealth = pleskHealth ?? _defaultPleskHealth;

  static String get _defaultPleskHealth {
    final home = Platform.environment['HOME'];
    return home == null ? 'plesk-health' : '$home/.local/bin/plesk-health';
  }

  /// Runs the read-only report for [server]: `server-health --json` on a KMyServer,
  /// `plesk-health --json <target>` on an explicitly marked Plesk server.
  Future<ServerHealth> health(Server server) =>
      server.isPlesk ? pleskHealthReport(server) : kmyHealthReport(server);

  /// Runs the installed `server-health --json` as root on [server].
  Future<ServerHealth> kmyHealthReport(Server server) async {
    if (!server.isKMyServer) {
      throw ArgumentError.value(server.name, 'server', 'No SSH host is set');
    }

    final output = <String>[];
    final exitCode = await run(
      'ssh',
      server.sshArgs('root', const [
        '/usr/local/sbin/server-health',
        '--json',
      ]),
      output.add,
    );
    if (exitCode != 0) {
      throw Exception(
          'server-health failed (exit $exitCode)\n${output.join('\n')}');
    }

    return ServerHealth.fromJson(_json(output));
  }

  /// Runs the fixed, read-only Plesk script with the server's SSH target as its only argument.
  Future<ServerHealth> pleskHealthReport(Server server) async {
    if (!server.isPlesk || server.healthSshHost.isEmpty) {
      throw ArgumentError.value(
          server.name, 'server', 'No Plesk SSH target is set');
    }

    final output = <String>[];
    final exitCode = await run(
      pleskHealth,
      ['--json', server.healthSshHost],
      output.add,
    );
    if (exitCode != 0) {
      throw Exception(
          'plesk-health failed (exit $exitCode)\n${output.join('\n')}');
    }

    return ServerHealth.fromJson(_json(output));
  }

  /// ssh can write connection notices to stderr; [runCommand] merges both streams. Use the
  /// JSON object in the middle instead of requiring the first line to be `{`.
  Map<String, dynamic> _json(List<String> output) {
    final text = output.join('\n');
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end <= start) {
      throw FormatException('No JSON in server-health output', text);
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(text.substring(start, end + 1));
    } on FormatException {
      throw FormatException('Invalid server-health JSON', text);
    }
    if (decoded is! Map<String, dynamic>) {
      throw FormatException('server-health did not return an object', text);
    }
    return decoded;
  }
}
