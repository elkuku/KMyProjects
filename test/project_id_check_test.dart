import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kmy_projects/support/project_id_check.dart';
import 'package:kmy_projects/support/site.dart';

/// Real git repositories in a temp directory: the check reads git state.
void main() {
  late Directory tmp;
  const check = ProjectIdCheck();

  Future<String> git(String dir, List<String> args) async {
    final result = await Process.run('git', ['-C', dir, ...args]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return '${result.stdout}'.trim();
  }

  Future<String> repo(String name) async {
    final dir = '${tmp.path}/$name';
    await Directory(dir).create();
    await git(dir, ['init', '-q', '-b', 'master']);
    await git(dir, ['config', 'user.email', 'test@example.com']);
    await git(dir, ['config', 'user.name', 'Test']);
    await git(dir, ['config', 'commit.gpgsign', 'false']);
    await File('$dir/README').writeAsString('x\n');
    await git(dir, ['add', 'README']);
    await git(dir, ['commit', '-q', '-m', 'init']);
    return dir;
  }

  Site site(String dir, {String github = 'https://github.com/elkuku/shop'}) =>
      Site(repoPath: dir, name: 'Shop', githubRepo: github, targets: const []);

  Future<void> commitId(String dir, String id) async {
    await File('$dir/project_id').writeAsString('$id\n');
    await git(dir, ['add', 'project_id']);
    await git(dir, ['commit', '-q', '-m', 'id']);
  }

  setUp(() async => tmp = await Directory.systemTemp.createTemp('pid-'));
  tearDown(() async => tmp.delete(recursive: true));

  test('no local repository: nothing to check', () async {
    expect(await check.check(site('${tmp.path}/missing')), isNull);
    expect(await check.check(site('')), isNull);
  });

  test('missing file is fixable with the GitHub owner/repo', () async {
    final status = await check.check(site(await repo('a')));
    expect(status!.problem, ProjectIdProblem.missing);
    expect(status.expected, 'elkuku/shop');
    expect(status.fixable, isTrue);
  });

  test('without a GitHub repository nothing is guessed or fixable', () async {
    final status = await check.check(site(await repo('a'), github: ''));
    expect(status!.problem, ProjectIdProblem.missing);
    expect(status.expected, isNull);
    expect(status.fixable, isFalse);
    expect(status.message, contains('Add the GitHub repository'));
  });

  test('invalid content', () async {
    final dir = await repo('a');
    await commitId(dir, 'not an id');
    final status = await check.check(site(dir));
    expect(status!.problem, ProjectIdProblem.invalid);
    expect(status.fixable, isTrue);
  });

  test('id different from the GitHub repository', () async {
    final dir = await repo('a');
    await commitId(dir, 'elkuku/other');
    final status = await check.check(site(dir));
    expect(status!.problem, ProjectIdProblem.mismatch);
    expect(status.current, 'elkuku/other');
  });

  test('untracked or changed file is not committed', () async {
    final dir = await repo('a');
    await File('$dir/project_id').writeAsString('elkuku/shop\n');
    expect(
        (await check.check(site(dir)))!.problem, ProjectIdProblem.uncommitted);

    await commitId(dir, 'elkuku/shop');
    await File('$dir/project_id').writeAsString('Elkuku/Shop\n');
    expect(
        (await check.check(site(dir)))!.problem, ProjectIdProblem.uncommitted);
  });

  test('committed matching id is ok (case-insensitive)', () async {
    final dir = await repo('a');
    await commitId(dir, 'Elkuku/Shop');
    final status = await check.check(site(dir));
    expect(status!.ok, isTrue);
    expect(status.fixable, isFalse);
  });

  test('duplicates are marked; only a project with its own id can fix', () {
    const shop = ProjectIdStatus(ProjectIdProblem.none,
        current: 'elkuku/shop', expected: 'elkuku/shop');
    const copy = ProjectIdStatus(ProjectIdProblem.none,
        current: 'Elkuku/Shop', expected: 'elkuku/copy');
    const other = ProjectIdStatus(ProjectIdProblem.none,
        current: 'elkuku/other', expected: 'elkuku/other');
    final marked =
        ProjectIdCheck.markDuplicates({'a': shop, 'b': copy, 'c': other});
    expect(marked['a']!.problem, ProjectIdProblem.duplicate);
    expect(marked['a']!.fixable, isFalse);
    expect(marked['b']!.problem, ProjectIdProblem.duplicate);
    expect(marked['b']!.fixable, isTrue);
    expect(marked['c']!.ok, isTrue);
  });

  test('fix writes and commits only project_id', () async {
    final dir = await repo('a');
    // Unrelated staged and unstaged work must stay as it is.
    await File('$dir/staged').writeAsString('s\n');
    await git(dir, ['add', 'staged']);
    await File('$dir/README').writeAsString('changed\n');

    expect(await check.fix(site(dir), 'elkuku/shop'), isNull);

    expect(await File('$dir/project_id').readAsString(), 'elkuku/shop\n');
    expect(await git(dir, ['log', '-1', '--format=%s']),
        'Add project_id elkuku/shop');
    expect(await git(dir, ['show', '--name-only', '--format=', 'HEAD']),
        'project_id');
    final status = await git(dir, ['status', '--porcelain']);
    expect(status, contains('A  staged'));
    expect(status, contains('M README'));
    expect(status, isNot(contains('MM README')));
    expect((await check.check(site(dir)))!.ok, isTrue);
  });

  test('fix rejects a malformed id without touching the repository', () async {
    final dir = await repo('a');
    expect(await check.fix(site(dir), 'bad'), isNotNull);
    expect(File('$dir/project_id').existsSync(), isFalse);
  });
}
