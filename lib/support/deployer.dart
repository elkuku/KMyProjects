import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'kmyserver.dart';
import 'repo_status.dart';

/// Pushes a branch to a remote; reports each output line, returns the exit code.
typedef PushFunction = Future<int> Function(String repoPath, String remote,
    String branch, void Function(String line) onOutput);

/// Runs a command; reports each output line, returns the exit code.
typedef RunFunction = Future<int> Function(String executable,
    List<String> arguments, void Function(String line) onOutput,
    {String? workingDirectory});

/// How long a read-only check (health report, metrics, logs, version check, Composer) may
/// run before it is stopped. Normal runs take seconds; this only ends a stuck one.
const checkTimeout = Duration(minutes: 2);

/// After a command exits, its output is read for at most this long. A background process it
/// left behind can keep the output pipe open forever.
const _outputGrace = Duration(seconds: 5);

/// Runs [executable] and passes every line it prints (stdout and stderr) to [onOutput];
/// returns its exit code. git and ssh get a graphical askpass program for passphrases.
///
/// Nothing is ever typed into these commands, so their input is closed at once: a prompt
/// (an unknown host key, a Composer question) gets end-of-input and fails instead of
/// waiting forever. With [timeout], a command still running after it is killed and a
/// [TimeoutException] is thrown.
Future<int> runCommand(String executable, List<String> arguments,
    void Function(String line) onOutput,
    {String? workingDirectory, Duration? timeout}) async {
  final process = await Process.start(executable, arguments,
      workingDirectory: workingDirectory,
      environment: Deployer.gitEnvironment(Platform.environment));
  // A command that exits at once may already have closed its end of the pipe.
  process.stdin.close().then((_) {}, onError: (_) {});

  // git and ssh report progress and the server's messages on stderr.
  final done = Future.wait([
    for (final stream in [process.stdout, process.stderr])
      stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .forEach(onOutput),
  ]);
  done.then((_) {}, onError: (_) {});

  final int exitCode;
  if (timeout == null) {
    exitCode = await process.exitCode;
  } else {
    exitCode = await process.exitCode.timeout(timeout, onTimeout: () {
      process.kill();
      throw TimeoutException(
          '$executable did not finish within ${_duration(timeout)} and was stopped',
          timeout);
    });
  }
  await done.timeout(_outputGrace, onTimeout: () => const []);

  return exitCode;
}

/// [runCommand] for the read-only checks: stopped after [checkTimeout].
Future<int> runCheckCommand(String executable, List<String> arguments,
        void Function(String line) onOutput, {String? workingDirectory}) =>
    runCommand(executable, arguments, onOutput,
        workingDirectory: workingDirectory, timeout: checkTimeout);

String _duration(Duration duration) => duration.inSeconds % 60 == 0
    ? '${duration.inMinutes} min'
    : '${duration.inSeconds} s';

/// Runs a command with [input] on its stdin (e.g. a secrets file, which must not
/// appear on a command line); reports each output line, returns the exit code.
typedef RunInputFunction = Future<int> Function(String executable,
    List<String> arguments, String input, void Function(String line) onOutput);

Future<int> runCommandWithInput(String executable, List<String> arguments,
    String input, void Function(String line) onOutput) async {
  final process = await Process.start(executable, arguments,
      environment: Deployer.gitEnvironment(Platform.environment));
  final done = Future.wait([
    for (final stream in [process.stdout, process.stderr])
      stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .forEach(onOutput),
  ]);
  process.stdin.write(input);
  await process.stdin.close();
  final exitCode = await process.exitCode;
  await done;
  return exitCode;
}

/// Rolls a KMyServer site back to its previous release; reports each output line,
/// returns the exit code.
typedef RollbackFunction = Future<int> Function(
    KMyServerSite site, void Function(String line) onOutput);

/// Deploys a project by pushing its branch to the deploy remote; the server (e.g. Plesk)
/// deploys on push.
class Deployer {
  /// Pushes [branch] to [remote] in [repoPath]. Each line of git's output goes to
  /// [onOutput]; returns git's exit code.
  Future<int> push(String repoPath, String remote, String branch,
          void Function(String line) onOutput) =>
      runCommand(
          'git',
          ['-C', RepoStatus.expandHome(repoPath), 'push', remote, branch],
          onOutput);

  /// Switches a KMyServer site back to its previous release: runs
  /// `site-deploy <site> --rollback` over ssh as the site user. Only the code goes back,
  /// not the database.
  Future<int> rollback(
          KMyServerSite site, void Function(String line) onOutput) =>
      runCommand('ssh', site.siteDeployArgs(['--rollback']), onOutput);

  /// git and ssh can't ask for a passphrase on a terminal here, so a graphical askpass
  /// program asks instead, if one is installed (ksshaskpass on KDE).
  static Map<String, String> gitEnvironment(Map<String, String> environment,
      {bool Function(String path)? exists}) {
    final check = exists ?? (path) => File(path).existsSync();
    final askpass = environment['SSH_ASKPASS'] ??
        [
          '/usr/bin/ksshaskpass',
          '/usr/lib/ssh/ssh-askpass',
          '/usr/libexec/openssh/ssh-askpass',
          '/usr/bin/ssh-askpass',
        ].where(check).firstOrNull;

    return {
      // Never wait for input on a terminal nobody sees.
      'GIT_TERMINAL_PROMPT': '0',
      if (askpass != null) ...{
        'SSH_ASKPASS': askpass,
        'SSH_ASKPASS_REQUIRE': 'force',
      },
    };
  }
}
