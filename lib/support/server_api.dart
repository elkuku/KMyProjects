import 'dart:convert';
import 'dart:io';

import 'deployer.dart';
import 'log_entries.dart';
import 'server.dart';
import 'server_health.dart';
import 'server_metrics.dart';

/// Reads a server's status over SSH. Commands are fixed: no free-form input is sent.
typedef FetchServerHealth = Future<ServerHealth> Function(Server server);

/// Reads a KMyServer's monitoring history over SSH (`server-metrics --json <range>`).
typedef FetchServerMetrics = Future<ServerMetrics> Function(
    Server server, MetricsRange range);

/// Reads one site's parsed app log over SSH (`server-log <site> --entries`).
typedef FetchLogEntries = Future<LogEntries> Function(
    Server server, String site);

class ServerApi {
  final RunFunction run;

  /// The workstation-side script from KMyServer's `bin/plesk-health`. Install it in
  /// `~/.local/bin`; no script or secret is stored in the app.
  final String pleskHealth;

  ServerApi({RunFunction? run, String? pleskHealth})
      : run = run ?? runCheckCommand,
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

  /// Runs the installed, read-only `server-metrics --json <range>` as root on [server]. The
  /// range is one of the fixed [MetricsRange] values.
  Future<ServerMetrics> metrics(Server server, MetricsRange range) async {
    if (!server.isKMyServer) {
      throw ArgumentError.value(server.name, 'server', 'No SSH host is set');
    }

    final output = <String>[];
    final exitCode = await run(
      'ssh',
      server.sshArgs('root', [
        '/usr/local/sbin/server-metrics',
        '--json',
        range.arg,
      ]),
      output.add,
    );
    if (exitCode != 0) {
      throw Exception(
          'server-metrics failed (exit $exitCode)\n${output.join('\n')}');
    }

    return ServerMetrics.fromJson(_json(output));
  }

  /// Runs the installed, read-only `server-log <site> --entries` as root on [server]. The site
  /// name is checked here and again by the script, which only reads that site's logs.
  Future<LogEntries> logEntries(Server server, String site) async {
    if (!server.isKMyServer) {
      throw ArgumentError.value(server.name, 'server', 'No SSH host is set');
    }
    if (!RegExp(r'^[a-z][a-z0-9-]*$').hasMatch(site)) {
      throw ArgumentError.value(site, 'site', 'Not a site name');
    }

    final output = <String>[];
    final exitCode = await run(
      'ssh',
      server.sshArgs('root', [
        '/usr/local/sbin/server-log',
        site,
        '--entries',
      ]),
      output.add,
    );
    if (exitCode != 0) {
      throw Exception(
          'server-log failed (exit $exitCode)\n${output.join('\n')}');
    }

    return LogEntries.fromJson(_json(output));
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
