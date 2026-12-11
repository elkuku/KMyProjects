import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kmy_projects/main.dart';
import 'package:kmy_projects/screens/server_status_screen.dart';
import 'package:kmy_projects/support/local_backups.dart';
import 'package:kmy_projects/support/app_services.dart';
import 'package:kmy_projects/support/deployer.dart' show RunFunction;
import 'package:kmy_projects/support/local_versions.dart';
import 'package:kmy_projects/support/preferences.dart';
import 'package:kmy_projects/support/repo_status.dart';
import 'package:kmy_projects/support/server.dart';
import 'package:kmy_projects/support/server_actions.dart';
import 'package:kmy_projects/support/server_api.dart';
import 'package:kmy_projects/support/server_health.dart';
import 'package:kmy_projects/support/settings.dart';
import 'package:kmy_projects/support/site.dart';
import 'package:kmy_projects/support/site_info.dart';

import 'helpers.dart';

const vm = Server(
    name: 'Test VM',
    remote: 'vm',
    sshHost: 'localhost',
    sshPort: 2222,
    baseUrl: 'https://example.com');
const plesk = Server(
  name: 'Plesk',
  remote: 'elkuku.dev',
  healthKind: ServerHealthKind.plesk,
  healthSshHost: 'root@server.example.com',
  baseUrl: 'https://example.com',
);

Map<String, dynamic> _json({bool healthy = false}) => {
      'schema': 1,
      'generatedAt': '2026-11-26T09:00:00Z',
      'host': 'test-vm',
      'problems': healthy ? 0 : 5,
      'system': {
        'os': 'Debian 13.8, kernel 6.12',
        'kernel': '6.12',
        'uptime': ' 09:00:00 up  1:42',
        'rebootRequired': false,
        'rebootPackages': [],
      },
      'services': [
        {
          'name': 'caddy',
          'state': healthy ? 'active' : 'inactive',
          'ok': healthy
        },
      ],
      'failedUnits': [],
      'disk': [
        {
          'mount': '/',
          'size': '80G',
          'used': healthy ? '12G' : '70G',
          'available': healthy ? '68G' : '10G',
          'percent': healthy ? 15 : 88,
        },
      ],
      'memory': {'total': '2.0Gi', 'used': '380Mi'},
      'updates': {'pending': 0, 'lastUnattended': '2026-11-26 06:12'},
      'security': {
        'bannedNow': 0,
        'bannedTotal': 7,
        'listening': [22, 80, 443],
        'firewall': [22, 80, 443],
        'attacks': {
          'since': '2026-11-25T09:00:00Z',
          'sshFailed': 2057,
          'sshFailedIps': 53,
          'sshTopSources': [
            {'ip': '203.0.113.7', 'count': 674},
          ],
          'bans': 3,
          'logins': [
            {
              'user': 'root',
              'ip': '192.0.2.10',
              'count': 12,
              'last': '2026-11-26T08:40:00',
              'methods': ['publickey'],
              'newIp': false,
            },
            {
              'user': 'deploy',
              'ip': '192.0.2.99',
              'count': 1,
              'last': '2026-11-26T07:15:00',
              'methods': ['publickey'],
              'newIp': true,
            },
          ],
          'webErrors': 1449,
          'webProbes': 1120,
          'sites': [
            {'site': 'starter', 'errors': 443, 'probes': 327},
          ],
          'topPaths': [
            {'path': '/.env', 'count': 46},
          ],
          'webTopSources': [
            {'ip': '198.51.100.40', 'count': 254},
          ],
        },
        'fail2ban': {
          'version': '1.1.0',
          'jails': [
            {
              'name': 'sshd',
              'currentlyFailed': 1,
              'totalFailed': 46,
              'bannedNow': 1,
              'bannedTotal': 7,
              'bantime': 3600,
              'findtime': 600,
              'maxretry': 5,
              'banned': ['203.0.113.7'],
            },
          ],
          'events': [
            {
              'time': '2026-11-26 08:14:02',
              'jail': 'sshd',
              'action': 'Found',
              'ip': '198.51.100.23',
            },
            {
              'time': '2026-11-26 08:14:40',
              'jail': 'sshd',
              'action': 'Ban',
              'ip': '203.0.113.7',
            },
          ],
        },
      },
      'backup': {
        'ok': healthy,
        'lastOk': '2026-11-26 02:30',
        'ageHours': 7,
        'sets': 14,
      },
      'mail': {
        'configured': true,
        'ok': healthy,
        'last': healthy ? '2026-11-26 06:00' : '',
      },
      'sites': [
        {
          'name': 'starter',
          'domain': 'starter.localhost',
          'http': healthy ? 200 : 0,
          'certificate': {'days': 0, 'issuer': 'Caddy Local Authority'},
          'release': '20261125-1412',
          'revision': '33abb4d',
          'deploy': {
            'state': healthy ? 'ok' : 'failed',
            'when': '2026-11-26 08:45',
          },
          'critical24h': healthy ? 0 : 2,
          'lastCritical': healthy ? null : 'Database connection failed',
          'problems': healthy ? [] : ['http 000', 'last deploy failed'],
        },
      ],
    };

Map<String, dynamic> _pleskJson() {
  final json = _json(healthy: true);
  json.addAll({
    'source': 'plesk',
    'pleskVersion': 'Product version: Plesk Obsidian 18.0.82.5',
    'panelErrors': ['ERR [panel] Failed login attempt'],
  });
  json['security']['supported'] = false;
  json['backup']['supported'] = false;
  json['mail']['supported'] = false;
  return json;
}

Future<void> showScreen(WidgetTester tester,
    {required FetchServerHealth fetch,
    RunFunction? run,
    NewSiteFromServer? onNewSite,
    Server server = vm,
    List<ServerAction>? actions}) async {
  // The report is a lazy ListView; a tall test window keeps every section mounted.
  tester.view.physicalSize = const Size(1200, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(MaterialApp(
    home: ServerStatusScreen(
      server: server,
      fetch: fetch,
      run: run ?? (_, __, ___, {workingDirectory}) async => 0,
      actions: actions ?? ServerAction.serverActions,
      onNewSite: onNewSite,
    ),
  ));
  await tester.pumpAndSettle();
}

class _Preferences extends Preferences {
  @override
  Future<ThemeMode> readThemeMode() async => ThemeMode.light;

  @override
  Future<void> writeThemeMode(ThemeMode mode) async {}

  @override
  Future<(List<Server>, String)> readServers() async => ([vm], 'Test VM');
}

class _PleskPreferences extends _Preferences {
  @override
  Future<(List<Server>, String)> readServers() async => ([plesk], 'Plesk');
}

class _OneRepoOnVm extends Settings {
  final sites = <Site>[
    legacySite(
      name: 'Shop',
      url: 'https://shop.example.com',
      repoPath: '~/repos/shop',
      server: vm.name,
      deployRemote: vm.remote,
    ),
  ];

  @override
  Future<List<Site>> readSettings() async => sites;

  @override
  Future<File> writeSettings(List<Site> sites) async {
    final updated = List<Site>.of(sites);
    this.sites
      ..clear()
      ..addAll(updated);
    return File('/dev/null');
  }
}

class _NoSites extends Settings {
  @override
  Future<List<Site>> readSettings() async => [];
}

class _OneSite extends Settings {
  @override
  Future<List<Site>> readSettings() async => [
        legacySite(url: 'https://starter.localhost:8443'),
      ];
}

class _OneRepo extends Settings {
  @override
  Future<List<Site>> readSettings() async => [
        legacySite(
            name: 'Shop',
            url: 'https://shop.example.com',
            repoPath: '~/repos/shop'),
      ];
}

class _NoSitesNoWrite extends Settings {
  int writes = 0;

  @override
  Future<List<Site>> readSettings() async => [];

  @override
  Future<File> writeSettings(List<Site> sites) async {
    writes++;
    return File('/dev/null');
  }
}

void main() {
  useCommittedGitHubProjectIds();
  group('server status screen', () {
    testWidgets('shows a healthy host report without a site list',
        (tester) async {
      await showScreen(
        tester,
        fetch: (_) async => ServerHealth.fromJson(_json(healthy: true)),
      );

      expect(find.text('Server: Test VM'), findsOneWidget);
      expect(find.text('test-vm'), findsOneWidget);
      expect(find.text('Everything looks OK'), findsOneWidget);
      // The server's sites now live in the projects list, not in this pane.
      expect(find.text('starter.localhost'), findsNothing);
      expect(find.text('Sites (1)'), findsNothing);
    });

    testWidgets('System shows the kernel once and splits the uptime',
        (tester) async {
      final json = _json(healthy: true);
      json['system']['os'] = 'Debian GNU/Linux 13 (trixie), kernel 6.12.48';
      json['system']['kernel'] = '6.12.48';
      json['system']['uptime'] =
          ' 14:49:51 up 1 day,  1:09,  2 users,  load average: 0.00, 0.01, 0.05';
      await showScreen(tester, fetch: (_) async => ServerHealth.fromJson(json));

      expect(find.text('Debian GNU/Linux 13 (trixie)'), findsOneWidget);
      expect(find.textContaining('kernel'), findsNothing);
      expect(find.text('6.12.48'), findsOneWidget);
      expect(find.text('1 day, 1:09'), findsOneWidget);
      expect(find.text('0.00, 0.01, 0.05'), findsOneWidget);
    });

    testWidgets('a wide report has two columns, a narrow one a single column',
        (tester) async {
      await showScreen(tester,
          fetch: (_) async => ServerHealth.fromJson(_json(healthy: true)));
      // 1200 px wide (see showScreen): System left, Security right, side by side.
      final system = tester.getTopLeft(find.text('System'));
      final security = tester.getTopLeft(find.text('Security'));
      expect(security.dx, greaterThan(system.dx + 300));
      expect(security.dy, system.dy);

      tester.view.physicalSize = const Size(600, 3000);
      await tester.pumpAndSettle();
      final narrowSystem = tester.getTopLeft(find.text('System'));
      final narrowSecurity = tester.getTopLeft(find.text('Security'));
      expect(narrowSecurity.dx, narrowSystem.dx);
      expect(narrowSecurity.dy, greaterThan(narrowSystem.dy));
    });

    testWidgets('the attacks row shows new-IP logins and opens the summary',
        (tester) async {
      await showScreen(
        tester,
        fetch: (_) async => ServerHealth.fromJson(_json(healthy: true)),
      );

      expect(find.text('2057 SSH failures, 1120 web probes, 3 bans'),
          findsOneWidget);
      expect(
          find.text('SSH login from new IP 192.0.2.99  '
              '(deploy, 2026-11-26 07:15:00 UTC)'),
          findsOneWidget);

      await tester.tap(find.text('Attacks (24 h)'));
      await tester.pumpAndSettle();

      expect(
          find.descendant(
              of: find.byType(AlertDialog), matching: find.text('Security')),
          findsOneWidget);
      expect(find.text('SSH logins'), findsOneWidget);
      expect(find.textContaining('deploy@192.0.2.99'), findsOneWidget);
      expect(find.textContaining('NEW IP'), findsOneWidget);
      expect(find.text('2057 from 53 IPs'), findsOneWidget);
      expect(find.textContaining('/.env'), findsOneWidget);

      await tester.tap(find.text('fail2ban'));
      await tester.pumpAndSettle();
      expect(find.text('Jail sshd'), findsOneWidget);
    });

    testWidgets('the fail2ban row opens the details dialog', (tester) async {
      await showScreen(
        tester,
        fetch: (_) async => ServerHealth.fromJson(_json(healthy: true)),
      );

      await tester.tap(find.text('fail2ban sshd'));
      await tester.pumpAndSettle();

      expect(find.text('Jail sshd'), findsOneWidget);
      expect(find.text('1 now, 46 total'), findsOneWidget);
      expect(find.text('ban for 1 h after 5 failures within 10 min'),
          findsOneWidget);
      // The banned IP shows in the jail and in the Ban event.
      expect(find.text('203.0.113.7'), findsNWidgets(2));
      expect(find.text('198.51.100.23'), findsOneWidget);

      await tester.tap(find.text('Bans only'));
      await tester.pumpAndSettle();
      expect(find.text('198.51.100.23'), findsNothing);

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Jail sshd'), findsNothing);
    });

    testWidgets('shows problems first and the site reasons', (tester) async {
      await showScreen(
        tester,
        fetch: (_) async => ServerHealth.fromJson(_json()),
      );

      expect(find.text('caddy is inactive'), findsOneWidget);
      expect(find.textContaining('Backup stale since'), findsOneWidget);
      expect(find.text('Last mail failed'), findsOneWidget);
      expect(find.text('starter.localhost: http 000'), findsOneWidget);
      expect(
          find.text('starter.localhost: last deploy failed'), findsOneWidget);
    });

    testWidgets('runs an allowlisted action through the injected runner',
        (tester) async {
      final calls = <List<String>>[];
      await showScreen(
        tester,
        fetch: (_) async => ServerHealth.fromJson(_json(healthy: true)),
        run: (_, arguments, onOutput, {workingDirectory}) async {
          calls.add(arguments);
          onOutput('backup ok');
          return 0;
        },
      );

      await tester.tap(find.text('Run backup'));
      await tester.pumpAndSettle();
      final confirm = find.descendant(
          of: find.byType(AlertDialog), matching: find.text('Run backup'));
      await tester.tap(confirm);
      await tester.pumpAndSettle();

      expect(calls, [
        ['-p', '2222', 'root@localhost', '/usr/local/sbin/server-backup', 'run']
      ]);
      expect(find.text('backup ok'), findsOneWidget);
      expect(find.text('Run backup finished'), findsOneWidget);
    });

    testWidgets('links to the existing new-site wizard', (tester) async {
      var opened = 0;
      await showScreen(
        tester,
        fetch: (_) async => ServerHealth.fromJson(_json(healthy: true)),
        onNewSite: () async => opened++,
      );

      await tester.tap(find.text('New site…'));
      expect(opened, 1);
    });

    testWidgets('reports an SSH error and can retry', (tester) async {
      var calls = 0;
      await showScreen(
        tester,
        fetch: (_) async {
          calls++;
          if (calls == 1) throw 'ssh: connect to host failed';
          return ServerHealth.fromJson(_json(healthy: true));
        },
      );

      expect(find.text('Could not read the server'), findsOneWidget);
      expect(find.textContaining('connect to host failed'), findsOneWidget);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(find.text('Everything looks OK'), findsOneWidget);
    });

    testWidgets('a Plesk report is read-only and shows panel errors',
        (tester) async {
      await showScreen(
        tester,
        server: plesk,
        actions: const [],
        fetch: (_) async => ServerHealth.fromJson(_pleskJson()),
      );

      expect(find.text('Server: Plesk'), findsOneWidget);
      expect(find.text('Product version: Plesk Obsidian 18.0.82.5'),
          findsOneWidget);
      expect(find.text('1 entry found'), findsOneWidget);
      expect(find.text('ERR [panel] Failed login attempt'), findsNothing);

      await tester.tap(find.text('Panel log errors · last 20'));
      await tester.pumpAndSettle();
      expect(find.text('ERR [panel] Failed login attempt'), findsOneWidget);
      expect(find.text('Run backup'), findsNothing);
      expect(find.text('New site…'), findsNothing);
      expect(find.text('Mail'), findsNothing);
      expect(find.text('Mail is not set up'), findsNothing);
    });
  });

  testWidgets('the selected server shows its status on the main screen',
      (tester) async {
    final fetched = <Server>[];
    await tester.pumpWidget(MyApp(
      preferences: _Preferences(),
      services: AppServices(
        settings: _NoSites(),
        fetchInfo: (_) async =>
            const SystemInfo(sfVersion: '8.1.11', phpVersion: '8.5.13'),
        checkRepo: (_, __) async =>
            const RepoStatus(branch: 'master', uncommitted: 0),
        readLocal: (_) async => throw Exception('none'),
        openInTargets: const [],
        fetchServerHealth: (server) async {
          fetched.add(server);
          return ServerHealth.fromJson(_json(healthy: true));
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(fetched, [vm]);
    // The project list is the start view; the status waits in the Server view.
    expect(find.text('Server: Test VM'), findsNothing);
    await showView(tester, MainView.server);
    expect(find.text('Server: Test VM'), findsOneWidget);
    expect(find.text('Everything looks OK'), findsOneWidget);

    await tester.tap(find.byTooltip('Switch the server the sites deploy to'));
    await tester.pumpAndSettle();
    expect(find.text('Server status…'), findsNothing);
  });

  testWidgets('a selected Plesk server shows a read-only report',
      (tester) async {
    final fetched = <Server>[];
    await tester.pumpWidget(MyApp(
      preferences: _PleskPreferences(),
      services: AppServices(
        settings: _OneSite(),
        fetchInfo: (_) async =>
            const SystemInfo(sfVersion: '8.1.11', phpVersion: '8.5.13'),
        checkRepo: (_, __) async =>
            const RepoStatus(branch: 'master', uncommitted: 0),
        readLocal: (_) async => throw Exception('none'),
        openInTargets: const [],
        fetchServerHealth: (server) async {
          fetched.add(server);
          return ServerHealth.fromJson(_pleskJson());
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(fetched, [plesk]);
    await showView(tester, MainView.server);
    expect(find.text('Server: Plesk'), findsOneWidget);
    expect(find.text('Everything looks OK'), findsOneWidget);
    expect(find.text('Run backup'), findsNothing);
    expect(find.text('New site…'), findsNothing);
  });

  testWidgets('the main window shows the projects or the server, one at a time',
      (tester) async {
    tester.view.physicalSize = const Size(2000, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MyApp(
      preferences: _Preferences(),
      services: AppServices(
        settings: _OneSite(),
        fetchInfo: (_) async =>
            const SystemInfo(sfVersion: '8.1.11', phpVersion: '8.5.13'),
        checkRepo: (_, __) async =>
            const RepoStatus(branch: 'master', uncommitted: 0),
        readLocal: (_) async => throw Exception('none'),
        openInTargets: const [],
        fetchServerHealth: (_) async => ServerHealth.fromJson(_json()),
      ),
    ));
    await tester.pumpAndSettle();

    // The server's site status reached the site card as icons; the labels wait
    // for the expanded row.
    expect(find.text('offline'), findsNothing);
    expect(find.text('deploy failed'), findsNothing);
    expect(find.byIcon(Icons.public), findsWidgets);
    expect(
        find.byWidgetPredicate((widget) =>
            widget is Tooltip &&
            (widget.message ?? '')
                .contains('starter.localhost: not reachable (HTTP 0)')),
        findsOneWidget);
    await tester.tap(find.byTooltip('Show details').last);
    await tester.pumpAndSettle();
    expect(find.text('offline'), findsOneWidget);
    expect(find.text('deploy failed'), findsOneWidget);
    expect(find.text('2 CRITICAL'), findsOneWidget);

    final panel = find.byWidgetPredicate((w) => w is ServerStatusPanel);
    expect(panel, findsNothing);
    // The Server button shows the problem count while the projects are shown.
    final report = ServerHealth.fromJson(_json());
    expect(find.byTooltip('${report.warnings.length} problems on Test VM'),
        findsOneWidget);

    await showView(tester, MainView.server);
    expect(panel, findsOneWidget);
    expect(find.byType(ReorderableListView), findsNothing);

    await showView(tester, MainView.projects);
    expect(panel, findsNothing);
    expect(find.byType(ReorderableListView), findsOneWidget);
  });

  testWidgets('server sites without a project are listed temporarily',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final settings = _NoSitesNoWrite();
    final calls = <List<String>>[];

    await tester.pumpWidget(MyApp(
      preferences: _Preferences(),
      services: AppServices(
        settings: settings,
        fetchInfo: (_) async =>
            const SystemInfo(sfVersion: '8.1.11', phpVersion: '8.5.13'),
        checkRepo: (_, __) async =>
            const RepoStatus(branch: 'master', uncommitted: 0),
        readLocal: (_) async => throw Exception('none'),
        openInTargets: const [],
        fetchServerHealth: (_) async => ServerHealth.fromJson(_json()),
        run: (_, arguments, onOutput, {workingDirectory}) async {
          calls.add(arguments);
          return 0;
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('No projects yet'), findsNothing);
    expect(find.text('starter'), findsOneWidget);
    expect(find.text('starter.localhost'), findsOneWidget);
    expect(settings.writes, 0);

    await expandRow(tester, 'starter');
    expect(
        find.textContaining('not in the projects (temporary)'), findsOneWidget);
    // The dropdown only opens the site; the allowlisted actions are buttons.
    expect(find.byTooltip('Open in…'), findsOneWidget);
    await tapRowButton(tester, 'starter', 'Releases…');

    await tester.tap(find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Releases'),
    ));
    await tester.pumpAndSettle();

    expect(calls, [
      [
        '-p',
        '2222',
        'starter@localhost',
        '/usr/local/sbin/site-deploy',
        'starter',
        '--list'
      ]
    ]);
    // A read action does not change anything, so no settings write or reload.
    expect(settings.writes, 0);
  });

  testWidgets('a project not on the server can be created and deployed',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final calls = <List<String>>[];
    final pushes = <(String, String, String)>[];
    final health = _json(healthy: true)..['sites'] = [];

    await tester.pumpWidget(MyApp(
      preferences: _Preferences(),
      services: AppServices(
        settings: _OneRepo(),
        fetchInfo: (_) async =>
            const SystemInfo(sfVersion: '8.1.11', phpVersion: '8.5.13'),
        checkRepo: (_, __) async =>
            const RepoStatus(branch: 'master', uncommitted: 0),
        readLocal: (_) async => throw Exception('none'),
        openInTargets: const [],
        listRemotes: (_) async => [
          ('origin', 'https://github.com/elkuku/shop.git'),
        ],
        fetchServerHealth: (_) async => ServerHealth.fromJson(health),
        run: (_, arguments, onOutput, {workingDirectory}) async {
          calls.add(arguments);
          onOutput('remote: ok');
          return 0;
        },
        push: (repoPath, remote, branch, onOutput) async {
          pushes.add((repoPath, remote, branch));
          onOutput('remote: ok');
          return 0;
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tapRowButton(tester, 'Shop', 'Deploy to Test VM…', expand: true);

    expect(find.text('shop'), findsWidgets);
    expect(find.text('Template (public https git URL)'), findsNothing);
    await tester.tap(find.text('Create and deploy'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Deploy'));
    await tester.pumpAndSettle();

    expect(calls[0], [
      '-p',
      '2222',
      'root@localhost',
      '/usr/local/sbin/site-add',
      'shop',
      '--domain',
      'shop.example.com'
    ]);
    expect(calls[0], isNot(contains('--template')));
    expect(calls[1], [
      '-C',
      RepoStatus.expandHome('~/repos/shop'),
      'remote',
      'add',
      'vm',
      'ssh://shop@localhost:2222/srv/sites/shop/repo.git'
    ]);
    expect(pushes, [(RepoStatus.expandHome('~/repos/shop'), 'vm', 'master')]);

    // The deploy dialog reports the push first; closing it finishes this flow.
    await tester.tap(find.widgetWithText(FilledButton, 'Close'));
    await tester.pumpAndSettle();
    expect(find.text('shop is live on Test VM'), findsOneWidget);
  });

  testWidgets('a detected database is created and a backup is imported',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final calls = <List<String>>[];
    final pushes = <(String, String, String)>[];
    final health = _json(healthy: true)..['sites'] = [];

    await tester.pumpWidget(MyApp(
      preferences: _Preferences(),
      services: AppServices(
        settings: _OneRepo(),
        fetchInfo: (_) async =>
            const SystemInfo(sfVersion: '8.1.11', phpVersion: '8.5.13'),
        checkRepo: (_, __) async =>
            const RepoStatus(branch: 'master', uncommitted: 0),
        readLocal: (_) async => const LocalVersions(dbPlatform: 'postgresql'),
        openInTargets: const [],
        listRemotes: (_) async => [
          ('origin', 'https://github.com/elkuku/shop.git'),
        ],
        fetchServerHealth: (_) async => ServerHealth.fromJson(health),
        run: (_, arguments, onOutput, {workingDirectory}) async {
          calls.add(arguments);
          if (arguments.any((arg) => arg.contains('site-db-backups'))) {
            onOutput(
              '{"sets":[{"date":"2026-11-27","dumps":["pg-atacames.dump","pg-shop.dump"]},'
              '{"date":"2026-11-26","dumps":["pg-shop.dump"]}]}',
            );
          } else {
            onOutput('remote: ok');
          }
          return 0;
        },
        push: (repoPath, remote, branch, onOutput) async {
          pushes.add((repoPath, remote, branch));
          onOutput('remote: ok');
          return 0;
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tapRowButton(tester, 'Shop', 'Deploy to Test VM…', expand: true);

    expect(find.text('Create PostgreSQL database'), findsOneWidget);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
    expect(find.text('2026-11-27 · pg-shop.dump'), findsOneWidget);
    // Only the site's own backups are listed, newest first.
    await tester.tap(find.text('Import a backup'));
    await tester.pumpAndSettle();
    expect(find.text('2026-11-26 · pg-shop.dump'), findsWidgets);
    expect(find.text('2026-11-27 · pg-atacames.dump'), findsNothing);
    await tester.tap(find.text('2026-11-27 · pg-shop.dump').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('--db postgresql'), findsOneWidget);
    expect(
      find.textContaining('/usr/local/sbin/site-db-import'),
      findsOneWidget,
    );

    await tester.tap(find.text('Create and deploy'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Deploy'));
    await tester.pumpAndSettle();

    expect(calls[0], [
      '-p',
      '2222',
      'root@localhost',
      '/usr/local/sbin/site-db-backups',
      'list',
    ]);
    expect(calls[1], [
      '-p',
      '2222',
      'root@localhost',
      '/usr/local/sbin/site-add',
      'shop',
      '--domain',
      'shop.example.com',
      '--db',
      'postgresql',
    ]);
    expect(calls[3], [
      '-p',
      '2222',
      'root@localhost',
      '/usr/local/sbin/site-db-import',
      'shop',
      '/var/backups/server/db/2026-11-27/pg-shop.dump',
    ]);
    expect(pushes, [(RepoStatus.expandHome('~/repos/shop'), 'vm', 'master')]);

    await tester.tap(find.widgetWithText(FilledButton, 'Close'));
    await tester.pumpAndSettle();
    expect(find.text('shop is live on Test VM'), findsOneWidget);
  });

  testWidgets('a local backup is listed, uploaded and imported',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final asked = <(String, String)>[];
    const localDump = LocalDbDump(
      host: 'server.elkuku.dev',
      date: '2026-12-01',
      file: 'pg-shop.dump',
      path: '/home/me/backups/server.elkuku.dev/db/2026-12-01/pg-shop.dump',
    );

    final calls = <List<String>>[];
    final pushes = <(String, String, String)>[];
    final health = _json(healthy: true)..['sites'] = [];

    await tester.pumpWidget(MyApp(
      preferences: _Preferences(),
      services: AppServices(
        settings: _OneRepo(),
        fetchInfo: (_) async =>
            const SystemInfo(sfVersion: '8.1.11', phpVersion: '8.5.13'),
        checkRepo: (_, __) async =>
            const RepoStatus(branch: 'master', uncommitted: 0),
        readLocal: (_) async => const LocalVersions(dbPlatform: 'postgresql'),
        openInTargets: const [],
        listRemotes: (_) async => [
          ('origin', 'https://github.com/elkuku/shop.git'),
        ],
        fetchServerHealth: (_) async => ServerHealth.fromJson(health),
        run: (_, arguments, onOutput, {workingDirectory}) async {
          calls.add(arguments);
          if (arguments.any((arg) => arg.contains('site-db-backups'))) {
            onOutput(
              '{"sets":[{"date":"2026-11-27","dumps":["pg-atacames.dump","pg-shop.dump"]},'
              '{"date":"2026-11-26","dumps":["pg-shop.dump"]}]}',
            );
          } else {
            onOutput('remote: ok');
          }
          return 0;
        },
        findLocalDumps: (folder, name) async {
          asked.add((folder, name));
          return name == 'shop' ? [localDump] : const [];
        },
        push: (repoPath, remote, branch, onOutput) async {
          pushes.add((repoPath, remote, branch));
          onOutput('remote: ok');
          return 0;
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tapRowButton(tester, 'Shop', 'Deploy to Test VM…', expand: true);

    expect(find.text('Create PostgreSQL database'), findsOneWidget);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
    // The default stays the server's newest; the local dump is listed apart.
    expect(find.text('2026-11-27 · pg-shop.dump'), findsOneWidget);
    expect(asked, [('~/backups', 'shop')]);
    await tester.tap(find.text('Import a backup'));
    await tester.pumpAndSettle();
    expect(find.text('On the server'), findsOneWidget);
    expect(find.text('On this computer'), findsOneWidget);
    await tester.tap(find.text(localDump.label).last);
    await tester.pumpAndSettle();
    expect(find.textContaining('rsync -e'), findsOneWidget);

    await tester.tap(find.text('Create and deploy'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Deploy'));
    await tester.pumpAndSettle();

    final upload = calls.indexWhere((call) => call.contains(localDump.path));
    final import = calls
        .indexWhere((call) => call.contains('/usr/local/sbin/site-db-import'));
    expect(upload, greaterThan(0));
    expect(calls[upload], [
      '-e',
      'ssh -p 2222',
      '--mkpath',
      '--chmod=D700,F600',
      localDump.path,
      'root@localhost:/var/backups/site-import/2026-12-01/pg-shop.dump',
    ]);
    expect(import, upload + 1);
    expect(calls[import], [
      '-p',
      '2222',
      'root@localhost',
      '/usr/local/sbin/site-db-import',
      'shop',
      '/var/backups/site-import/2026-12-01/pg-shop.dump',
    ]);
    expect(pushes, [(RepoStatus.expandHome('~/repos/shop'), 'vm', 'master')]);

    await tester.tap(find.widgetWithText(FilledButton, 'Close'));
    await tester.pumpAndSettle();
    expect(find.text('shop is live on Test VM'), findsOneWidget);
  });

  testWidgets('another site\'s dump is never listed or preselected',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final calls = <List<String>>[];
    final pushes = <(String, String, String)>[];
    final health = _json(healthy: true)..['sites'] = [];

    await tester.pumpWidget(MyApp(
      preferences: _Preferences(),
      services: AppServices(
        settings: _OneRepo(),
        fetchInfo: (_) async =>
            const SystemInfo(sfVersion: '8.1.11', phpVersion: '8.5.13'),
        checkRepo: (_, __) async =>
            const RepoStatus(branch: 'master', uncommitted: 0),
        readLocal: (_) async => const LocalVersions(dbPlatform: 'postgresql'),
        openInTargets: const [],
        listRemotes: (_) async => [
          ('origin', 'https://github.com/elkuku/shop.git'),
        ],
        fetchServerHealth: (_) async => ServerHealth.fromJson(health),
        run: (_, arguments, onOutput, {workingDirectory}) async {
          calls.add(arguments);
          if (arguments.any((arg) => arg.contains('site-db-backups'))) {
            onOutput(
              '{"sets":[{"date":"2026-11-27","dumps":["pg-atacames.dump"]}]}',
            );
          } else {
            onOutput('remote: ok');
          }
          return 0;
        },
        push: (repoPath, remote, branch, onOutput) async {
          pushes.add((repoPath, remote, branch));
          onOutput('remote: ok');
          return 0;
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tapRowButton(tester, 'Shop', 'Deploy to Test VM…', expand: true);

    expect(find.text('Create PostgreSQL database'), findsOneWidget);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
    // Only another site's dump exists: the new database stays empty by default.
    expect(find.text('No backup (empty database)'), findsOneWidget);
    expect(find.text('2026-11-27 · pg-atacames.dump'), findsNothing);
    expect(find.text('No backups of shop on this server or on this computer'),
        findsOneWidget);
    // Opening the selector still offers only the empty database.
    await tester.tap(find.text('Import a backup'));
    await tester.pumpAndSettle();
    expect(find.text('2026-11-27 · pg-atacames.dump'), findsNothing);
    expect(find.text('No backup (empty database)'), findsWidgets);
    await tester.tap(find.text('No backup (empty database)').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('--db postgresql'), findsOneWidget);
    expect(find.textContaining('/usr/local/sbin/site-db-import'), findsNothing);

    await tester.tap(find.text('Create and deploy'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Deploy'));
    await tester.pumpAndSettle();

    expect(
      calls.any((call) => call.any((arg) => arg.contains('site-db-import'))),
      isFalse,
    );
    expect(pushes, [(RepoStatus.expandHome('~/repos/shop'), 'vm', 'master')]);

    await tester.tap(find.widgetWithText(FilledButton, 'Close'));
    await tester.pumpAndSettle();
    expect(find.text('shop is live on Test VM'), findsOneWidget);
  });

  testWidgets('a failed database import stops before the deploy',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final calls = <List<String>>[];
    final pushes = <(String, String, String)>[];
    final health = _json(healthy: true)..['sites'] = [];

    await tester.pumpWidget(MyApp(
      preferences: _Preferences(),
      services: AppServices(
        settings: _OneRepo(),
        fetchInfo: (_) async =>
            const SystemInfo(sfVersion: '8.1.11', phpVersion: '8.5.13'),
        checkRepo: (_, __) async =>
            const RepoStatus(branch: 'master', uncommitted: 0),
        readLocal: (_) async => const LocalVersions(dbPlatform: 'postgresql'),
        openInTargets: const [],
        listRemotes: (_) async => [
          ('origin', 'https://github.com/elkuku/shop.git'),
        ],
        fetchServerHealth: (_) async => ServerHealth.fromJson(health),
        run: (_, arguments, onOutput, {workingDirectory}) async {
          calls.add(arguments);
          if (arguments.any((arg) => arg.contains('site-db-backups'))) {
            onOutput(
              '{"sets":[{"date":"2026-11-27","dumps":["pg-atacames.dump","pg-shop.dump"]},'
              '{"date":"2026-11-26","dumps":["pg-shop.dump"]}]}',
            );
            return 0;
          }
          if (arguments.any((arg) => arg.contains('site-db-import'))) {
            onOutput('site-db-import: dump is not readable');
            return 1;
          }
          onOutput('remote: ok');
          return 0;
        },
        push: (repoPath, remote, branch, onOutput) async {
          pushes.add((repoPath, remote, branch));
          return 0;
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tapRowButton(tester, 'Shop', 'Deploy to Test VM…', expand: true);
    await tester.tap(find.text('Create and deploy'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Importing the database backup failed'),
      findsOneWidget,
    );
    expect(find.text('Deploy Shop?'), findsNothing);
    expect(pushes, isEmpty);
    expect(
      calls.last.any((arg) => arg.contains('site-db-import')),
      isTrue,
    );
  });

  testWidgets('the detected database option can be turned off', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final calls = <List<String>>[];
    final health = _json(healthy: true)..['sites'] = [];

    await tester.pumpWidget(MyApp(
      preferences: _Preferences(),
      services: AppServices(
        settings: _OneRepo(),
        fetchInfo: (_) async =>
            const SystemInfo(sfVersion: '8.1.11', phpVersion: '8.5.13'),
        checkRepo: (_, __) async =>
            const RepoStatus(branch: 'master', uncommitted: 0),
        readLocal: (_) async => const LocalVersions(dbPlatform: 'postgresql'),
        openInTargets: const [],
        listRemotes: (_) async => [
          ('origin', 'https://github.com/elkuku/shop.git'),
        ],
        fetchServerHealth: (_) async => ServerHealth.fromJson(health),
        run: (_, arguments, onOutput, {workingDirectory}) async {
          calls.add(arguments);
          if (arguments.any((arg) => arg.contains('site-db-backups'))) {
            onOutput(
              '{"sets":[{"date":"2026-11-26","dumps":["pg-old-shop.dump"]}]}',
            );
          } else {
            onOutput('remote: ok');
          }
          return 0;
        },
        push: (_, __, ___, onOutput) async {
          onOutput('remote: ok');
          return 0;
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tapRowButton(tester, 'Shop', 'Deploy to Test VM…', expand: true);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
    expect(find.text('Import a backup'), findsNothing);

    await tester.tap(find.text('Create and deploy'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Deploy'));
    await tester.pumpAndSettle();

    final siteAdd = calls.firstWhere(
        (call) => call.any((arg) => arg.contains('site-add')),
        orElse: () => []);
    expect(siteAdd, isNotEmpty);
    expect(siteAdd, isNot(contains('--db')));
    expect(
      calls.any((call) => call.any((arg) => arg.contains('site-db-import'))),
      isFalse,
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Close'));
    await tester.pumpAndSettle();
    expect(find.text('shop is live on Test VM'), findsOneWidget);
  });

  testWidgets(
      'removing a server site clears stale state and offers deploy again',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    var removed = false;
    final health = _json(healthy: true);
    final serverSite = {
      'name': 'shop',
      'domain': 'shop.example.com',
      'http': 200,
      'certificateDays': null,
      'issuer': '',
      'release': '',
      'revision': '',
      'deploy': {'state': 'ok', 'when': ''},
      'critical24h': 0,
      'lastCritical': null,
      'problems': <String>[],
      'project_id': 'elkuku/shop.example.com',
    };

    await tester.pumpWidget(MyApp(
      preferences: _Preferences(),
      services: AppServices(
        settings: _OneRepoOnVm(),
        fetchInfo: (_) async =>
            const SystemInfo(sfVersion: '8.1.11', phpVersion: '8.5.13'),
        checkRepo: (_, __) async =>
            const RepoStatus(branch: 'master', uncommitted: 0),
        readLocal: (_) async => throw Exception('none'),
        openInTargets: const [],
        listRemotes: (_) async => const [],
        fetchServerHealth: (_) async => ServerHealth.fromJson({
          ...health,
          'sites': removed ? <dynamic>[] : [serverSite],
        }),
        run: (_, arguments, onOutput, {workingDirectory}) async {
          if (arguments.any((arg) => arg == '/usr/local/sbin/site-remove') &&
              arguments.contains('--yes')) {
            removed = true;
          }
          onOutput('ok');
          return 0;
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tapRowButton(tester, 'Shop', 'Remove site on Test VM…', expand: true);
    await tester.tap(find.text('Show dry run'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(
        tester
            .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Remove site'))
            .onPressed,
        isNotNull);
    await tester.tap(find.widgetWithText(FilledButton, 'Remove site'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    expect(find.text('Shop'), findsOneWidget);
    expect(
        find.textContaining('not in the projects (temporary)'), findsNothing);
    expect(find.byTooltip('Deploy this project to Test VM…'), findsOneWidget);
    await expandRow(tester, 'Shop');
    expect(find.byTooltip('Deploy to Test VM…'), findsOneWidget);
  });

  testWidgets(
      'removing a server site deletes its environment, keeping the others',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final settings = _TwoEnvironments();
    var removed = false;
    final health = _json(healthy: true);
    // No project_id on the server: the row is server-only, identified by its
    // domain, which is unique on the server.
    final serverSite = {
      'name': 'shop',
      'domain': vm.siteDomain('shop'),
      'http': 200,
      'certificateDays': null,
      'issuer': '',
      'release': '',
      'revision': '',
      'deploy': {'state': 'ok', 'when': ''},
      'critical24h': 0,
      'lastCritical': null,
      'problems': <String>[],
    };

    await tester.pumpWidget(MyApp(
      preferences: _Preferences(),
      services: AppServices(
        settings: settings,
        fetchInfo: (_) async =>
            const SystemInfo(sfVersion: '8.1.11', phpVersion: '8.5.13'),
        checkRepo: (_, __) async =>
            const RepoStatus(branch: 'master', uncommitted: 0),
        readLocal: (_) async => throw Exception('none'),
        openInTargets: const [],
        listRemotes: (_) async => const [],
        fetchServerHealth: (_) async => ServerHealth.fromJson({
          ...health,
          'sites': removed ? <dynamic>[] : [serverSite],
        }),
        run: (_, arguments, onOutput, {workingDirectory}) async {
          if (arguments.contains('/usr/local/sbin/site-remove') &&
              arguments.contains('--yes')) {
            removed = true;
          }
          onOutput('ok');
          return 0;
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tapRowButton(tester, 'shop', 'Remove site…', expand: true);
    await tester.tap(find.text('Show dry run'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove site'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    // The Test VM environment is gone, not left behind detached; Live stays.
    expect(settings.sites.single.targets, [_liveTarget]);
    expect(find.byTooltip('Deploy this project to Test VM…'), findsOneWidget);
  });
}

const _liveTarget = SiteTarget(name: 'Live', url: 'https://shop.example.org');

class _TwoEnvironments extends Settings {
  final sites = <Site>[
    const Site(
      name: 'Shop',
      repoPath: '~/repos/shop',
      githubRepo: 'https://github.com/elkuku/shop',
      targets: [
        _liveTarget,
        SiteTarget(
            name: 'Test VM',
            server: 'Test VM',
            subdomain: 'shop',
            deployRemote: 'vm'),
      ],
    ),
  ];

  @override
  Future<List<Site>> readSettings() async => sites;

  @override
  Future<File> writeSettings(List<Site> sites) async {
    final updated = List<Site>.of(sites);
    this.sites
      ..clear()
      ..addAll(updated);
    return File('/dev/null');
  }
}
