import 'dart:io';

import 'deployer.dart' show runCommand;
import 'local_versions.dart';

/// Whether a local Symfony project's dev server is running, and whether its
/// `bin/` folder offers the matching start/stop scripts.
class LocalServerStatus {
  final bool running;

  /// The address `symfony server:status` reports, e.g. `https://127.0.0.1:8000`.
  final String? url;

  final bool canStart;
  final bool canStop;

  const LocalServerStatus({
    required this.running,
    this.url,
    this.canStart = false,
    this.canStop = false,
  });
}

enum LocalServerAction { start, stop }

typedef LocalServerStatusFunction = Future<LocalServerStatus> Function(
    String repoPath);

/// A bound reader for one project row; the repository path is already known.
typedef LocalServerStatusReader = Future<LocalServerStatus> Function();

typedef LocalServerActionFunction = Future<int> Function(String repoPath,
    LocalServerAction action, void Function(String line) onOutput);

/// Reads and controls a project's local dev server.
///
/// The only commands are the fixed `symfony server:status` and the project's
/// own `bin/start` / `bin/stop` scripts. No free-form command is built.
class LocalServer {
  static Future<LocalServerStatus> status(String repoPath) async {
    final start = await _script(repoPath, 'start');
    final stop = await _script(repoPath, 'stop');
    var running = false;
    String? url;

    try {
      final result = await Process.run(
        'symfony',
        ['server:status', '--no-ansi'],
        workingDirectory: await LocalVersions.projectFolder(repoPath),
      );
      final text = '${result.stdout}${result.stderr}';
      running = result.exitCode == 0 &&
          !RegExp('not running', caseSensitive: false).hasMatch(text);
      url = RegExp('Listening on (\\S+)').firstMatch(text)?.group(1);
    } on ProcessException {
      // The Symfony CLI is not installed; the scripts may still be offered.
      running = false;
    }

    return LocalServerStatus(
      running: running,
      url: url,
      canStart: start != null,
      canStop: stop != null,
    );
  }

  static Future<int> run(
    String repoPath,
    LocalServerAction action,
    void Function(String line) onOutput,
  ) async {
    final script = await _script(repoPath, action.name);
    if (script == null) {
      throw Exception('No bin/${action.name} script in this project.');
    }

    return runCommand(
      'bash',
      [script],
      onOutput,
      workingDirectory: await LocalVersions.projectFolder(repoPath),
    );
  }

  /// The first matching script in the repository or its Symfony project folder.
  static Future<String?> _script(String repoPath, String name) async {
    final project = await LocalVersions.projectFolder(repoPath);
    for (final folder in {repoPath, project}) {
      final file = File('$folder/bin/$name');
      if (await file.exists()) return file.path;
    }
    return null;
  }
}
