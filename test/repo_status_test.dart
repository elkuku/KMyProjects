import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kmy_projects/support/repo_status.dart';
import 'package:kmy_projects/support/site.dart';
import 'package:kmy_projects/widgets/repo_status_text.dart';

import 'helpers.dart';

Future<void> git(String dir, List<String> args) async {
  final result = await Process.run('git', [
    '-C',
    dir,
    '-c',
    'user.name=Test',
    '-c',
    'user.email=test@example.com',
    '-c',
    'commit.gpgsign=false',
    ...args,
  ]);
  if (result.exitCode != 0) {
    throw Exception('git ${args.join(' ')} failed: ${result.stderr}');
  }
}

Future<void> commit(String dir, String file) async {
  await File('$dir/$file').writeAsString(file);
  await git(dir, ['add', file]);
  await git(dir, ['commit', '-q', '-m', file]);
}

void main() {
  late Directory tmp;
  late String repo;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('repo_status_test');
    repo = '${tmp.path}/repo';

    // A repository with a GitHub-like "origin" and a Plesk-like deploy remote, both bare.
    for (final remote in ['origin', 'deploy']) {
      await Directory('${tmp.path}/$remote.git').create();
      await git(
          '${tmp.path}/$remote.git', ['init', '-q', '--bare', '-b', 'master']);
    }
    await Directory(repo).create();
    await git(repo, ['init', '-q', '-b', 'master']);
    await git(repo, ['remote', 'add', 'origin', '${tmp.path}/origin.git']);
    await git(repo, ['remote', 'add', 'elkuku.dev', '${tmp.path}/deploy.git']);
    await git(repo,
        ['remote', 'add', 'elkuku.dev-https', 'https://example.com/repo.git']);
    await commit(repo, 'one');
    await git(repo, ['push', '-q', '-u', 'origin', 'master']);
    await git(repo, ['push', '-q', 'elkuku.dev', 'master']);
  });

  tearDown(() => tmp.delete(recursive: true));

  test('a pushed and deployed repository is clean', () async {
    final status = await RepoStatus.check(repo);

    expect(status.branch, 'master');
    expect(status.uncommitted, 0);
    expect(status.unpushed, 0);
    expect(status.deployRemote, 'elkuku.dev');
    expect(status.undeployed, 0);
    expect(status.undeployedCommits, isEmpty);
    expect(status.isClean, isTrue);
    expect(describeRepoStatus(status), 'master · clean, deployed');
  });

  test('counts uncommitted files, unpushed and undeployed commits', () async {
    await commit(repo, 'two');
    await git(repo, ['push', '-q', 'origin', 'master']);
    await commit(repo, 'three');
    await File('$repo/one').writeAsString('changed');
    await File('$repo/new').writeAsString('untracked');

    final status = await RepoStatus.check(repo);

    expect(status.uncommitted, 2);
    expect(status.unpushed, 1);
    expect(status.undeployed, 2);
    expect([for (final c in status.undeployedCommits) c.subject],
        ['three', 'two']);
    expect(status.isClean, isFalse);
    expect(describeRepoStatus(status),
        'master · 2 uncommitted files · 1 unpushed commit · '
        '2 commits not deployed (elkuku.dev)');
  });

  test('a branch without upstream or deploy remote', () async {
    await git(repo, ['checkout', '-q', '-b', 'feature']);

    final status = await RepoStatus.check(repo);

    expect(status.unpushed, isNull);
    expect(status.undeployed, isNull);
    expect(describeRepoStatus(status),
        'feature · no upstream · not on elkuku.dev');
  });

  test('skips remotes on code hosts', () async {
    // Like web-atacames, whose code remote is called "github" and uses an SSH URL:
    // every remote that sorts before "production" must be skipped.
    await git(repo, ['remote', 'rename', 'elkuku.dev', 'production']);
    await git(
        repo, ['remote', 'add', 'github', 'git@github.com:someone/repo.git']);
    await git(repo,
        ['remote', 'add', 'codeberg', 'git@codeberg.org:someone/repo.git']);
    await git(repo, [
      'remote',
      'add',
      'backup',
      'ssh://git@github.com/someone/repo-backup.git'
    ]);

    final status = await RepoStatus.check(repo);

    expect(status.deployRemote, 'production');
    expect(status.undeployed, 0);
  });

  test('the upstream can be the deploy remote', () async {
    // Like web-atacames, whose main branch tracks the deploy remote.
    await git(repo, ['branch', '-u', 'elkuku.dev/master']);

    final status = await RepoStatus.check(repo);

    expect(status.deployRemote, 'elkuku.dev');
    expect(status.unpushed, 0);
  });

  test('the site chooses the deploy remote, or no deploys', () async {
    await git(repo, ['remote', 'add', 'staging', '${tmp.path}/deploy.git']);

    final chosen = await RepoStatus.check(repo, deployRemote: 'staging');
    expect(chosen.deployRemote, 'staging');
    // Never fetched from staging, so its branch is unknown.
    expect(chosen.undeployed, isNull);

    // Even a remote the automatic choice skips can be chosen.
    expect((await RepoStatus.check(repo, deployRemote: 'origin')).deployRemote,
        'origin');

    final none =
        await RepoStatus.check(repo, deployRemote: SiteTarget.noDeploy);
    expect(none.deployRemote, isNull);
    expect(none.isClean, isTrue);
    expect(describeRepoStatus(none), 'master · clean');

    // A chosen remote that no longer exists means no deploys.
    expect((await RepoStatus.check(repo, deployRemote: 'gone')).deployRemote,
        isNull);
  });

  test('lists the remotes and picks one automatically', () async {
    final remotes = await RepoStatus.remotes(repo);

    expect([for (final (name, _) in remotes) name],
        ['elkuku.dev', 'elkuku.dev-https', 'origin']);
    expect(RepoStatus.pickDeployRemote(remotes), 'elkuku.dev');
    expect(await RepoStatus.remotes('${tmp.path}/missing'), isEmpty);
    expect(
        RepoStatus.pickDeployRemote(const [
          ('origin', 'git@example.com:a.git'),
          ('github', 'git@github.com:a/b.git'),
          ('web', 'https://example.com/a.git'),
        ]),
        isNull);
  });

  test('reads the host of a git URL', () {
    expect(RepoStatus.hostOf('git@github.com:elkuku/x.git'), 'github.com');
    expect(RepoStatus.hostOf('user@minicc.elkuku.dev:~/git/minicc.git'),
        'minicc.elkuku.dev');
    expect(RepoStatus.hostOf('ssh://git@GitLab.com:22/a/b.git'), 'gitlab.com');
    expect(RepoStatus.hostOf('server:repo.git'), 'server');
    expect(RepoStatus.hostOf('/srv/git/repo.git'), isNull);
    expect(RepoStatus.hostOf('../deploy.git'), isNull);
  });

  test('reports a missing folder and a folder that is not a repository',
      () async {
    await expectLater(RepoStatus.check('${tmp.path}/missing'),
        throwsA(isA<RepoStatusException>()));
    await expectLater(
        RepoStatus.check(tmp.path), throwsA(isA<RepoStatusException>()));
  });

  test('expands ~ to the home folder', () {
    final home = Platform.environment['HOME'];

    expect(RepoStatus.expandHome('~/repos/x'), '$home/repos/x');
    expect(RepoStatus.expandHome('/abs/path'), '/abs/path');
  });

  test('a complete site is called by its name, an old one by its host', () {
    final named = Site.fromJson({
      'name': 'Shop',
      'url': 'https://shop.example.com',
      'repoPath': '/repo',
      'githubRepo': 'https://github.com/elkuku/shop',
    });

    expect(named.displayName, 'Shop');
    expect(named.toJson()['name'], 'Shop');
    expect(named.isComplete, isTrue);

    final old = legacySite(url: 'https://shop.example.com/', incomplete: true);
    expect(old.displayName, 'shop.example.com');
    expect(old.isComplete, isFalse);
  });

  test('requires the identity fields before a site is complete', () {
    expect(Site.nameError('  '), 'Enter a display name');
    expect(Site.nameError(' Shop '), isNull);
    expect(Site.repoPathError(''), 'Enter the local repository folder');
    expect(Site.repoPathError('~/repos/shop'), isNull);
    expect(Site.githubRepoError(''), 'Enter the GitHub repository URL');
    expect(Site.githubRepoError('https://github.com/elkuku'),
        'Use https://github.com/owner/repo');
    expect(Site.githubRepoError('https://github.com/elkuku/shop'), isNull);

    expect(SiteTarget.subdomainError(''), 'Enter the subdomain');
    expect(SiteTarget.subdomainError('Shop'),
        'Use lowercase letters, digits and dashes');
    expect(SiteTarget.subdomainError('shop-1'), isNull);

    expect(legacySite(url: 'https://shop.example.com').isComplete, isTrue);
    expect(Site(
      name: 'Shop',
      repoPath: '/repo',
      githubRepo: '',
      targets: [SiteTarget(name: 'shop', url: 'https://shop.example.com')],
    ).isComplete, isFalse);
    expect(Site(
      name: 'Shop',
      repoPath: '/repo',
      githubRepo: 'https://github.com/elkuku/shop',
      targets: const [],
    ).isComplete, isFalse);
  });

  test('names missing fields and derives labels for the suggestions', () {
    final old = legacySite(url: 'https://shop.example.com/', incomplete: true);

    expect(old.missingRequiredFields,
        ['display name', 'local repository', 'GitHub repository']);
    expect(old.suggestedName, 'Shop');
    expect(old.suggestedRepoPath, '~/repos/shop');
    expect(old.suggestedGitHubLabel, 'shop');

    final withRepo = Site(
      repoPath: '/srv/blog',
      targets: const [
        SiteTarget(name: 'blog.example.com', url: 'https://blog.example.com')
      ],
    );
    expect(withRepo.missingRequiredFields,
        ['display name', 'GitHub repository']);
    expect(withRepo.suggestedGitHubLabel, 'blog');
  });

  test('reads the old and the new settings format', () {
    final old = Site.fromJson('https://a.example');
    final current = Site.fromJson({
      'name': 'Blog',
      'repoPath': '~/repos/b',
      'githubRepo': 'https://github.com/elkuku/b',
      'targets': [
        {'name': 'b.example', 'url': 'https://b.example'}
      ],
    });

    expect(old.mainTarget.url, 'https://a.example');
    expect(old.repoPath, '');
    expect(old.isComplete, isFalse);
    expect(current.repoPath, '~/repos/b');
    expect(current.isComplete, isTrue);
    expect(current.toJson(), {
      'name': 'Blog',
      'repoPath': '~/repos/b',
      'githubRepo': 'https://github.com/elkuku/b',
      'targets': [
        {'name': 'b.example', 'server': '', 'url': 'https://b.example'}
      ]
    });
    expect(current.mainTarget.deployRemote, SiteTarget.autoDeploy);
  });

  test('saves a chosen deploy remote in the environment', () {
    final site = Site.fromJson({
      'url': 'https://b.example',
      'repoPath': '~/repos/b',
      'deployRemote': 'production',
    });

    expect(site.mainTarget.deployRemote, 'production');
    expect(site.isComplete, isFalse, reason: 'The old record has no identity');
    expect(site.toJson(), isNot(contains('deployRemote')));
    expect(Site.fromJson(site.toJson()).mainTarget.deployRemote, 'production');
    expect(
        legacySite(url: 'https://b.example', deployRemote: SiteTarget.noDeploy)
            .mainTarget
            .toJson()['deployRemote'],
        '-');
  });
}
