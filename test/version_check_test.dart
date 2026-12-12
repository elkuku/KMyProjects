import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kmy_projects/support/server.dart';
import 'package:kmy_projects/support/site.dart';
import 'package:kmy_projects/support/version_check.dart';

const plesk = Server(
  name: 'Plesk elkuku.dev',
  remote: 'elkuku.dev',
  baseUrl: 'https://elkuku.dev',
  healthKind: ServerHealthKind.plesk,
  healthSshHost: 'root@server.elkuku.dev',
);

const vm = Server(
  name: 'Test VM',
  remote: 'kmyserver',
  sshHost: 'localhost',
  sshPort: 2222,
);

final serverJson = {
  'schema': 1,
  'generatedAt': '2026-11-29T15:00:00Z',
  'host': 'server.elkuku.dev',
  'os': 'PRETTY_NAME="Debian GNU/Linux 13 (trixie)"',
  'plesk': 'Product version: Plesk Obsidian 18.0.82.5',
  'php': {
    'cli': 'PHP 8.5.13 (cli)',
    'fpm': 'php85-fpm',
    'details':
        'PHP 8.5.13 (cli) (built: Nov 20 2026) (NTS)\nZend Engine v4.5.13',
    'packages': [
      {'name': 'php8.5-fpm', 'version': '8.5.13-3+debsuryorg13.1+1'},
    ],
  },
  'updates': {
    'pending': 2,
    'urgent': 1,
    'candidates': [
      {
        'name': 'php85-cli',
        'version': '8.5.14-1',
        'origin': 'o=Debian,a=stable-security',
        'security': true,
      },
      {
        'name': 'imunify-release',
        'version': '1.1.0-1',
        'origin': 'o=Imunify360',
        'security': false,
      },
    ],
  },
};

final outdatedJson = {
  'locked': [
    {
      'name': 'symfony/http-kernel',
      'version': 'v8.1.11',
      'latest': 'v8.2.0',
      'latest-status': 'semver-safe-update',
      'direct-dependency': true,
    },
    {
      'name': 'twig/twig',
      'version': 'v3.30.0',
      'latest': 'v3.31.1',
      'latest-status': 'semver-safe-update',
      'direct-dependency': false,
    },
  ],
};

final auditJson = {
  'advisories': {
    'twig/twig': [
      {
        'advisoryId': 'PKSA-tfq6-ydd8-dhbf',
        'packageName': 'twig/twig',
        'cve': 'CVE-2026-133764',
        'title': 'Sandbox policy bypass',
        'affectedVersions': '>=3.0.0,<3.31.1',
        'link': 'https://symfony.com/cve-2026-133764',
        'severity': null,
      },
    ],
  },
};

Site siteAt(String path) => Site(
      name: '4E Ecuador',
      repoPath: path,
      githubRepo: 'https://github.com/elkuku/4e-website',
      targets: const [
        SiteTarget(
            name: 'prod', url: 'https://4e.example.com', deployRemote: 'prod'),
      ],
    );

Future<Directory> composerProject() async {
  final dir = await Directory.systemTemp.createTemp('version-check-');
  await File('${dir.path}/composer.json').writeAsString(jsonEncode({
    'require': {'php': '>=8.4', 'symfony/framework-bundle': '^8.1'},
  }));
  await File('${dir.path}/composer.lock').writeAsString(jsonEncode({
    'packages': [
      {'name': 'symfony/http-kernel', 'version': 'v8.1.11'},
    ],
  }));
  return dir;
}

void main() {
  group('VersionCheckApi server', () {
    test('runs the fixed script with the Plesk SSH target', () async {
      final calls = <String>[];
      final api = VersionCheckApi(
        versionCheck: '/opt/bin/version-check',
        run: (executable, arguments, onOutput, {workingDirectory}) async {
          calls.add('$executable ${arguments.join(' ')}');
          onOutput('Warning: no PTY');
          onOutput(jsonEncode(serverJson));
          return 0;
        },
      );

      final server = await api.checkServer(plesk);

      expect(calls, ['/opt/bin/version-check --json root@server.elkuku.dev']);
      expect(server.host, 'server.elkuku.dev');
      expect(server.phpVersion, '8.5.13');
      expect(server.phpTooltip, '''
PHP 8.5.13 (cli) (built: Nov 20 2026) (NTS)
Zend Engine v4.5.13

Installed:
php8.5-fpm  8.5.13-3+debsuryorg13.1+1''');
      expect(
          const ServerVersion(host: 'h', phpCli: 'PHP 8.5.13 (cli)').phpTooltip,
          'PHP 8.5.13 (cli)');
      expect(
          const ServerVersion(host: 'h', phpPackages: [
            PackageUpdate(name: 'php8.5-cli', version: '1'),
            PackageUpdate(name: 'php8.5-common', version: '2'),
          ]).phpTooltip,
          'Installed:\nphp8.5-cli     1\nphp8.5-common  2'
              .replaceFirst('Installed', '\nInstalled'));
      expect(server.pleskVersion, contains('18.0.82.5'));
      expect(server.pendingUpdates, 2);
      expect(server.urgentUpdates, 1);
      expect(server.phpUpdatesAvailable, isTrue); // php85-cli
      expect(
          const ServerVersion(host: 'h', updates: [
            PackageUpdate(name: 'php8.5-fpm', version: '8.5.13-4'),
          ]).phpUpdatesAvailable,
          isTrue);
    });

    test('passes the SSH port for a KMyServer VM', () async {
      final calls = <List<String>>[];
      final api = VersionCheckApi(
        run: (_, arguments, onOutput, {workingDirectory}) async {
          calls.add(arguments);
          onOutput(jsonEncode(serverJson));
          return 0;
        },
      );

      await api.checkServer(vm);

      expect(calls, [
        ['--json', '--port', '2222', 'root@localhost']
      ]);
    });

    test('surfaces a failed script and a wrong schema', () async {
      final failing = VersionCheckApi(
        run: (_, __, onOutput, {workingDirectory}) async {
          onOutput('Permission denied');
          return 255;
        },
      );
      expect(
        () => failing.checkServer(plesk),
        throwsA(isA<Exception>()
            .having((e) => e.toString(), 'message', contains('exit 255'))),
      );

      final wrongSchema = VersionCheckApi(
        run: (_, __, onOutput, {workingDirectory}) async {
          onOutput(jsonEncode({'schema': 2}));
          return 0;
        },
      );
      expect(() => wrongSchema.checkServer(plesk), throwsFormatException);
    });
  });

  group('VersionCheckApi projects', () {
    test('runs Composer outdated and audit in the project folder', () async {
      final dir = await composerProject();
      addTearDown(() => dir.delete(recursive: true));
      final calls = <String>[];
      final api = VersionCheckApi(
        run: (executable, arguments, onOutput, {workingDirectory}) async {
          calls.add('$executable ${arguments.join(' ')} @ $workingDirectory');
          if (arguments.contains('outdated')) {
            onOutput(jsonEncode(outdatedJson));
          } else {
            onOutput(jsonEncode(auditJson));
          }
          return 0;
        },
      );

      final project = await api.checkProject(siteAt(dir.path));

      expect(calls, [
        'composer --no-interaction outdated --locked --format=json @ ${dir.path}',
        'composer --no-interaction audit --locked --format=json --ignore-unreachable @ ${dir.path}',
      ]);
      expect(project.hasComposer, isTrue);
      expect(project.phpConstraint, '>=8.4');
      expect(project.symfony, '8.1.11');
      expect(project.symfonyLatest, '8.2.0');
      // Composer's whole result is kept for the Symfony hint, but the warning
      // only reports what the project declares directly.
      expect(project.outdated.length, 2);
      expect(project.directOutdated.length, 1);
      expect(project.directOutdated.single.name, 'symfony/http-kernel');
      expect(project.directOutdated.single.direct, isTrue);
      expect(project.advisories.single.id, 'CVE-2026-133764');
      expect(project.advisories.single.package, 'twig/twig');
    });

    test('keeps indirect updates out of the outdated warning', () async {
      final dir = await composerProject();
      addTearDown(() => dir.delete(recursive: true));
      final api = VersionCheckApi(
        run: (_, arguments, onOutput, {workingDirectory}) async {
          if (arguments.contains('outdated')) {
            onOutput(jsonEncode({
              'locked': [
                {
                  'name': 'twig/twig',
                  'version': 'v3.30.0',
                  'latest': 'v3.31.1',
                  'direct-dependency': false,
                },
              ],
            }));
          } else {
            onOutput(jsonEncode(auditJson));
          }
          return 0;
        },
      );

      final project = await api.checkProject(siteAt(dir.path));

      expect(project.status, ProjectVersionStatus.composer);
      expect(project.outdated.length, 1);
      expect(project.directOutdated, isEmpty);
      expect(project.symfonyLatest, isNull);
    });

    test('reads advisories even though Composer exits 1 for them', () async {
      final dir = await composerProject();
      addTearDown(() => dir.delete(recursive: true));
      final api = VersionCheckApi(
        run: (_, arguments, onOutput, {workingDirectory}) async {
          if (arguments.contains('audit')) {
            onOutput(jsonEncode(auditJson));
            return 1;
          }
          onOutput(jsonEncode(outdatedJson));
          return 0;
        },
      );

      final project = await api.checkProject(siteAt(dir.path));

      expect(project.status, ProjectVersionStatus.composer);
      expect(project.error, isNull);
      expect(project.advisories.single.id, 'CVE-2026-133764');
    });

    test('checks outdated assets and recipes when the project uses them',
        () async {
      final dir = await Directory.systemTemp.createTemp('version-check-extra-');
      addTearDown(() => dir.delete(recursive: true));
      await File('${dir.path}/composer.json').writeAsString(jsonEncode({
        'require': {'php': '>=8.4', 'symfony/flex': '^2.0'},
      }));
      await File('${dir.path}/composer.lock').writeAsString(jsonEncode({
        'packages': [
          {'name': 'symfony/http-kernel', 'version': 'v8.1.11'},
        ],
      }));
      await File('${dir.path}/importmap.php').writeAsString('');

      final calls = <String>[];
      final api = VersionCheckApi(
        run: (executable, arguments, onOutput, {workingDirectory}) async {
          calls.add('$executable ${arguments.join(' ')} @ $workingDirectory');
          if (executable == 'php') {
            onOutput(jsonEncode([
              {
                'name': 'bootstrap',
                'current': '5.2.0',
                'latest': '5.3.0',
                'latest-status': 'update-possible',
              }
            ]));
            return 1;
          }
          if (arguments.contains('recipes')) {
            onOutput(' * symfony/framework-bundle (update available)');
            return 1;
          }
          if (arguments.contains('outdated')) {
            onOutput(jsonEncode(outdatedJson));
          } else {
            onOutput(jsonEncode(auditJson));
          }
          return 0;
        },
      );

      final project = await api.checkProject(siteAt(dir.path));

      expect(
          calls,
          contains(
              'php bin/console importmap:outdated --format=json @ ${dir.path}'));
      expect(
          calls,
          contains(
              'composer --no-interaction --no-ansi recipes --outdated @ ${dir.path}'));
      expect(project.outdatedAssets.single.name, 'bootstrap');
      expect(project.outdatedAssets.single.current, '5.2.0');
      expect(project.outdatedAssets.single.latest, '5.3.0');
      expect(project.outdatedAssets.single.status, 'update-possible');
      expect(
          project.outdatedRecipes.single.package, 'symfony/framework-bundle');
      expect(project.outdatedRecipes.single.status, 'update available');
    });

    test('an asset withheld by the minimum release age keeps its version',
        () async {
      final dir = await Directory.systemTemp.createTemp('version-check-hold-');
      addTearDown(() => dir.delete(recursive: true));
      await File('${dir.path}/composer.json').writeAsString(jsonEncode({
        'require': {'php': '>=8.4', 'symfony/flex': '^2.0'},
      }));
      await File('${dir.path}/composer.lock').writeAsString(jsonEncode({
        'packages': [
          {'name': 'symfony/http-kernel', 'version': 'v8.1.11'},
        ],
      }));
      await File('${dir.path}/importmap.php').writeAsString('');

      final api = VersionCheckApi(
        run: (executable, arguments, onOutput, {workingDirectory}) async {
          if (executable == 'php') {
            // importmap:outdated names the version the release-age rule holds back.
            onOutput(jsonEncode([
              {
                'name': 'bootstrap',
                'current': '5.3.0',
                'latest': '5.3.0',
                'latest-status': 'withheld',
                'withheld': '6.0.1',
              }
            ]));
            return 1;
          }
          if (arguments.contains('recipes')) {
            return 1;
          }
          if (arguments.contains('outdated')) {
            onOutput(jsonEncode(outdatedJson));
          } else {
            onOutput(jsonEncode(auditJson));
          }
          return 0;
        },
      );

      final project = await api.checkProject(siteAt(dir.path));

      final asset = project.outdatedAssets.single;
      expect(asset.status, 'withheld');
      expect(asset.latest, '5.3.0'); // newest eligible: no update to install
      expect(asset.withheld, '6.0.1'); // too new, kept out of reach
      expect(asset.isWithheld, isTrue);
      expect(asset.changeLine, '5.3.0 → 6.0.1 (withheld: too new)');
    });

    test('marks a project without composer.lock, not an error', () async {
      final dir = await Directory.systemTemp.createTemp('version-check-none-');
      addTearDown(() => dir.delete(recursive: true));
      await File('${dir.path}/composer.json').writeAsString('{}');
      final api = VersionCheckApi(
        run: (_, __, onOutput, {workingDirectory}) async => 0,
      );

      final project = await api.checkProject(siteAt(dir.path));

      expect(project.status, ProjectVersionStatus.noComposer);
      expect(project.error, contains('No composer.lock'));
    });

    test('keeps a failed audit visible next to the outdated results', () async {
      final dir = await composerProject();
      addTearDown(() => dir.delete(recursive: true));
      final api = VersionCheckApi(
        run: (_, arguments, onOutput, {workingDirectory}) async {
          if (arguments.contains('audit')) {
            onOutput('network unreachable');
            return 1;
          }
          onOutput(jsonEncode(outdatedJson));
          return 0;
        },
      );

      final project = await api.checkProject(siteAt(dir.path));

      expect(project.status, ProjectVersionStatus.error);
      expect(project.outdated.length, 2);
      expect(project.directOutdated.length, 1);
      expect(project.error, contains('audit:'));
      expect(project.error, contains('network unreachable'));
    });
  });

  test('checkAll combines the server and every project', () async {
    final dir = await composerProject();
    addTearDown(() => dir.delete(recursive: true));
    final api = VersionCheckApi(
      run: (_, arguments, onOutput, {workingDirectory}) async {
        if (workingDirectory != null) {
          if (arguments.contains('outdated')) {
            onOutput(jsonEncode(outdatedJson));
          } else {
            onOutput(jsonEncode(auditJson));
          }
        } else {
          onOutput(jsonEncode(serverJson));
        }
        return 0;
      },
    );

    final report = await api.checkAll([siteAt(dir.path)], plesk);

    expect(report.server?.urgentUpdates, 1);
    expect(report.projects.single.advisories.length, 1);
    expect(report.urgentAdvisories, 1);
    expect(report.urgentProjects, 1);
    expect(report.urgentTotal, 2);
    expect(report.hasUrgent, isTrue);
  });
}
