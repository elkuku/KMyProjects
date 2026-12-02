import 'dart:io';

import 'site.dart';

/// What is wrong with a project's committed `project_id`, if anything.
enum ProjectIdProblem {
  /// Committed, valid `owner/repo`, matching the GitHub repository (if any).
  none,

  /// No `project_id` file in the repository root.
  missing,

  /// The file exists but is not exactly `owner/repo`.
  invalid,

  /// Valid, but different from the project's GitHub `owner/repo`.
  mismatch,

  /// Valid, but untracked, ignored or changed since the last commit: a deploy
  /// would not carry it, so the server could not report it.
  uncommitted,

  /// Another local project has the same id.
  duplicate,
}

/// The result of checking one project's `project_id`.
class ProjectIdStatus {
  final ProjectIdProblem problem;

  /// The valid id found in the file, if any.
  final String? current;

  /// The id the project should have: its GitHub `owner/repo`; null when unknown.
  final String? expected;

  const ProjectIdStatus(this.problem, {this.current, this.expected});

  bool get ok => problem == ProjectIdProblem.none;

  /// Whether the Fix action can write and commit [expected]. A duplicate is only
  /// fixable when this project's own GitHub id differs from the duplicated one.
  bool get fixable {
    final target = expected;
    if (target == null) return false;
    return switch (problem) {
      ProjectIdProblem.none => false,
      ProjectIdProblem.duplicate => !Site.sameProjectId(current, target),
      _ => true,
    };
  }

  ProjectIdStatus asDuplicate() => ProjectIdStatus(ProjectIdProblem.duplicate,
      current: current, expected: expected);

  /// Short text for the badge.
  String get label => switch (problem) {
        ProjectIdProblem.none => 'Project id ok',
        ProjectIdProblem.missing => 'No project id',
        ProjectIdProblem.invalid => 'Invalid project id',
        ProjectIdProblem.mismatch => 'Wrong project id',
        ProjectIdProblem.uncommitted => 'Project id not committed',
        ProjectIdProblem.duplicate => 'Duplicate project id',
      };

  /// The full explanation for the tooltip.
  String get message {
    final file = Site.projectIdFileName;
    final fix = fixable
        ? '\nFix writes "$expected" to $file and commits it.'
        : expected == null
            ? '\nAdd the GitHub repository to the project to fix it here.'
            : '';
    final what = switch (problem) {
      ProjectIdProblem.none => '$file: $current',
      ProjectIdProblem.missing =>
        'The repository has no committed $file (owner/repo), so servers cannot '
            'identify the project.',
      ProjectIdProblem.invalid => '$file does not contain exactly owner/repo.',
      ProjectIdProblem.mismatch =>
        '$file says "$current", but the GitHub repository is "$expected".',
      ProjectIdProblem.uncommitted =>
        '$file ("$current") is not committed, so a deploy does not carry it.',
      ProjectIdProblem.duplicate =>
        'Another project uses the same id "$current"; ids must be unique.',
    };
    return '$what$fix';
  }
}

/// Runs `git` in a repository: exit code and combined output.
typedef GitRunner = Future<(int, String)> Function(
    String repoPath, List<String> arguments);

Future<(int, String)> _git(String repoPath, List<String> arguments) async {
  final result = await Process.run('git', ['-C', repoPath, ...arguments]);
  return (result.exitCode, '${result.stdout}${result.stderr}'.trim());
}

/// Checks and fixes the committed `project_id` file of local projects.
///
/// Read-only except for [fix], which only ever writes `project_id` and commits
/// that one path. Nothing is pushed.
class ProjectIdCheck {
  final GitRunner git;

  const ProjectIdCheck({this.git = _git});

  /// The status of [site]'s `project_id`; null when it has no local repository
  /// on this machine (nothing to check or fix here).
  Future<ProjectIdStatus?> check(Site site) async {
    final root = site.repoPath.trim();
    if (root.isEmpty) return null;
    final path = RepoPaths.expandHome(root);
    if (!await Directory(path).exists()) return null;
    final (top, _) = await git(path, ['rev-parse', '--show-toplevel']);
    if (top != 0) return null;

    final owner = site.githubOwnerRepo;
    final expected = owner == null ? null : '${owner.$1}/${owner.$2}';
    final file = File('$path/${Site.projectIdFileName}');
    if (!await file.exists()) {
      return ProjectIdStatus(ProjectIdProblem.missing, expected: expected);
    }
    final current = Site.normalizeProjectId(await file.readAsString());
    if (current == null) {
      return ProjectIdStatus(ProjectIdProblem.invalid, expected: expected);
    }
    if (expected != null && !Site.sameProjectId(current, expected)) {
      return ProjectIdStatus(ProjectIdProblem.mismatch,
          current: current, expected: expected);
    }
    final (tracked, _) = await git(
        path, ['ls-files', '--error-unmatch', '--', Site.projectIdFileName]);
    final (_, changes) = await git(path, [
      'status',
      '--porcelain',
      '--untracked-files=all',
      '--',
      Site.projectIdFileName,
    ]);
    if (tracked != 0 || changes.isNotEmpty) {
      return ProjectIdStatus(ProjectIdProblem.uncommitted,
          current: current, expected: expected);
    }
    return ProjectIdStatus(ProjectIdProblem.none,
        current: current, expected: expected);
  }

  /// Marks every id that occurs on more than one project as a duplicate.
  static Map<K, ProjectIdStatus> markDuplicates<K>(
      Map<K, ProjectIdStatus> statuses) {
    final counts = <String, int>{};
    for (final status in statuses.values) {
      final id = status.current?.toLowerCase();
      if (id != null) counts[id] = (counts[id] ?? 0) + 1;
    }
    return {
      for (final entry in statuses.entries)
        entry.key: (counts[entry.value.current?.toLowerCase()] ?? 0) > 1
            ? entry.value.asDuplicate()
            : entry.value,
    };
  }

  /// Writes [id] to `project_id` in [site]'s repository and commits only that
  /// file. Returns null on success, otherwise the error.
  Future<String?> fix(Site site, String id) async {
    final valid = Site.normalizeProjectId(id);
    if (valid == null) return 'Not an owner/repo id: $id';
    final path = RepoPaths.expandHome(site.repoPath.trim());
    try {
      await File('$path/${Site.projectIdFileName}').writeAsString('$valid\n');
    } catch (e) {
      return 'Writing ${Site.projectIdFileName} failed: $e';
    }
    final (added, addOut) =
        await git(path, ['add', '--', Site.projectIdFileName]);
    if (added != 0) return 'git add failed: $addOut';
    // `commit -- <path>` commits only this file, whatever else is staged.
    final (committed, commitOut) = await git(path, [
      'commit',
      '-m',
      'Add project_id $valid',
      '--',
      Site.projectIdFileName,
    ]);
    if (committed != 0) return 'git commit failed: $commitOut';
    return null;
  }
}

/// `~` expansion for repository paths.
class RepoPaths {
  static String expandHome(String path) {
    final home = Platform.environment['HOME'];
    if (home == null) return path;
    if (path == '~') return home;
    if (path.startsWith('~/')) return '$home${path.substring(1)}';
    return path;
  }
}
