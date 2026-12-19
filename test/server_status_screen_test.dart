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
import 'package:kmy_projects/widgets/ip_address.dart';
import 'package:kmy_projects/widgets/security_dialog.dart';
import 'package:kmy_projects/widgets/version_summary_card.dart';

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
        'viewerIp': '192.0.2.10',
        'countries': {
          '192.0.2.10': 'EC',
          '192.0.2.99': 'CH',
          '203.0.113.7': 'CN',
        },
        'geoip': {'source': 'DB-IP Lite', 'month': '2026-11'},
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
    Server server = vm,
    List<ServerAction>? actions,
    bool phpUpdateAvailable = false}) async {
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
      phpUpdateAvailable: phpUpdateAvailable,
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

const _second = Server(
    name: 'Second',
    remote: 'second',
    sshHost: 'second.example.com',
    baseUrl: 'https://example.org');

/// Two KMyServers, Test VM selected; switching is kept in memory.
class _TwoServersPreferences extends _Preferences {
  @override
  Future<(List<Server>, String)> readServers() async =>
      ([vm, _second], 'Test VM');

  @override
  Future<void> writeServers(List<Server> servers, String active) async {}
}

class _PleskPreferences extends _Preferences {
  @override
  Future<(List<Server>, String)> readServers() async => ([plesk], 'Plesk');
}

/// A configured server, but none selected ("Own remotes").
class _NoActivePreferences extends _Preferences {
  @override
  Future<(List<Server>, String)> readServers() async => ([vm], '');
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

    testWidgets('Sites storage lists every site\'s disk use and database',
        (tester) async {
      final json = _json(healthy: true);
      json['sites'][0]['storage'] = {
        'totalBytes': 1073741824,
        'releasesBytes': 943718400,
        'currentReleaseBytes': 314572800,
        'sharedBytes': 102400,
        'repoBytes': 4194304,
        'releaseCount': 3,
        'keepReleases': 3,
        'databaseBytes': 8388608,
      };
      await showScreen(tester, fetch: (_) async => ServerHealth.fromJson(json));

      expect(find.text('Sites storage'), findsOneWidget);
      expect(find.text('Disk 1.00 GB · databases 8.00 MB'), findsOneWidget);
      expect(find.text('1.00 GB · 3/3 releases · DB 8.00 MB'), findsOneWidget);
    });

    testWidgets('without storage figures there is no Sites storage section',
        (tester) async {
      await showScreen(tester,
          fetch: (_) async => ServerHealth.fromJson(_json(healthy: true)));
      expect(find.text('Sites storage'), findsNothing);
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
      expect(find.text('1 day 1 h 9 min'), findsOneWidget);
      expect(find.text('0.00, 0.01, 0.05'), findsOneWidget);
    });

    test('uptime is written out with units', () {
      expect(formatUptime('1:42'), '1 h 42 min');
      expect(formatUptime(' 7:00'), '7 h');
      expect(formatUptime('45 min'), '45 min');
      expect(formatUptime('1 day,  3:42'), '1 day 3 h 42 min');
      expect(formatUptime('12 days, 21:05'), '12 days 21 h 5 min');
      expect(formatUptime('3 days'), '3 days');
      expect(formatUptime('2 days, 10 min'), '2 days 10 min');
      expect(formatUptime('1 hr'), '1 h');
      expect(formatUptime('0:00'), '0 min');
      expect(formatUptime('a while'), 'a while');
    });

    testWidgets('disk and memory have colored usage bars', (tester) async {
      final json = _json();
      json['memory'] = {'total': '2.0Gi', 'used': '1.9Gi'};
      await showScreen(tester, fetch: (_) async => ServerHealth.fromJson(json));

      final bars = tester
          .widgetList<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator))
          .toList();
      // One bar for the disk (88 %), one for memory (95 %): both red.
      expect(bars.map((bar) => bar.value), [0.88, 0.95]);
      final error =
          Theme.of(tester.element(find.text('System'))).colorScheme.error;
      expect(bars.map((bar) => bar.color), [error, error]);
      expect(find.text('Disk /'), findsOneWidget);
      expect(find.text('88%'), findsOneWidget);
      expect(find.text('95%'), findsOneWidget);

      // A fresh screen, so the healthy report is fetched instead of reused.
      await tester.pumpWidget(const SizedBox());
      await showScreen(tester,
          fetch: (_) async => ServerHealth.fromJson(_json(healthy: true)));
      final healthy = tester
          .widgetList<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator))
          .toList();
      // 15 % disk and 380Mi of 2.0Gi memory (19 %) stay green.
      expect(healthy.map((bar) => bar.value), [0.15, 0.19]);
      expect(healthy.map((bar) => bar.color),
          [Colors.green.shade700, Colors.green.shade700]);
    });

    testWidgets('a wide report has two columns, a narrow one a single column',
        (tester) async {
      await showScreen(tester,
          fetch: (_) async => ServerHealth.fromJson(_json(healthy: true)));
      // 1200 px wide (see showScreen): System, Updates and Security on the left,
      // Services, Backup and Mail on the right.
      final system = tester.getTopLeft(find.text('System'));
      final updates = tester.getTopLeft(find.text('Updates'));
      final services = tester.getTopLeft(find.text('Services'));
      final security = tester.getTopLeft(find.text('Security'));
      final mail = tester.getTopLeft(find.text('Mail'));
      expect(services.dx, greaterThan(system.dx + 300));
      expect(services.dy, system.dy);
      expect(updates.dx, system.dx);
      expect(updates.dy, greaterThan(system.dy));
      expect(security.dx, system.dx);
      expect(security.dy, greaterThan(updates.dy));
      expect(mail.dx, services.dx);
      // Disk and memory are part of the System card; OS updates are in Updates.
      expect(find.text('Disk, memory'), findsNothing);
      expect(find.text('Memory'), findsOneWidget);
      expect(
          find.descendant(
              of: find.ancestor(
                  of: find.text('Updates'), matching: find.byType(Card)),
              matching: find.text('OS updates')),
          findsOneWidget);

      tester.view.physicalSize = const Size(600, 3000);
      await tester.pumpAndSettle();
      final narrowSystem = tester.getTopLeft(find.text('System'));
      final narrowServices = tester.getTopLeft(find.text('Services'));
      expect(narrowServices.dx, narrowSystem.dx);
      expect(narrowServices.dy, greaterThan(narrowSystem.dy));
    });

    testWidgets('the attacks row shows new-IP logins and opens the summary',
        (tester) async {
      await showScreen(
        tester,
        fetch: (_) async => ServerHealth.fromJson(_json(healthy: true)),
      );

      expect(find.text('2057 SSH failures, 1120 web probes, 3 bans'),
          findsOneWidget);
      // New-IP logins are folded behind a summary line until clicked.
      final logins = find.textContaining('SSH logins from 1 new IP');
      expect(logins, findsOneWidget);
      expect(find.textContaining('192.0.2.99'), findsOneWidget);
      expect(find.textContaining('(deploy, 2026-11-26'), findsNothing);
      await tester.tap(logins);
      await tester.pumpAndSettle();
      expect(find.text('deploy, 1×, last 2026-11-26 07:15:00 UTC'),
          findsOneWidget);

      await tester.tap(find.text('Attacks (24 h)'));
      await tester.pumpAndSettle();

      expect(
          find.descendant(
              of: find.byType(AlertDialog), matching: find.text('Security')),
          findsOneWidget);
      expect(find.text('SSH logins'), findsOneWidget);
      final dialog = find.byType(AlertDialog);
      expect(find.descendant(of: dialog, matching: find.text('192.0.2.99')),
          findsOneWidget);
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

    testWidgets('IPs carry their flag; the own IP is no warning; links open',
        (tester) async {
      final opened = <Uri>[];
      final json = _json(healthy: true);
      final security = json['security'] as Map<String, dynamic>;
      // The new IP is this app's own address: no warning line at all.
      security['viewerIp'] = '192.0.2.99';
      await showScreen(tester, fetch: (_) async => ServerHealth.fromJson(json));
      expect(find.textContaining('SSH logins from'), findsNothing);

      final health = ServerHealth.fromJson(_json(healthy: true)).security;
      expect(health.warnedLogins.map((l) => l.ip), ['192.0.2.99']);
      expect(countryFlag('CH'), '\u{1F1E8}\u{1F1ED}');
      expect(countryFlag('nope'), '');

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SecurityDialog(
              security: health,
              openLink: (uri) async {
                opened.add(uri);
                return true;
              }),
        ),
      ));
      await tester.pumpAndSettle();
      // Own IP: tagged, no lookup menu; others: flag and menu.
      expect(find.text('your IP'), findsOneWidget);
      expect(find.text('\u{1F1E8}\u{1F1ED}'), findsOneWidget); // CH, 192.0.2.99
      expect(
          find.text('\u{1F1E8}\u{1F1F3}'), findsOneWidget); // CN, 203.0.113.7
      expect(find.textContaining('IP Geolocation by DB-IP (Lite, 2026-11)'),
          findsOneWidget);

      await tester.tap(find.byTooltip('Look up 192.0.2.99'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('AbuseIPDB'));
      await tester.pumpAndSettle();
      expect(opened, [Uri.parse('https://www.abuseipdb.com/check/192.0.2.99')]);
    });

    testWidgets('shows problems first and the site reasons', (tester) async {
      await showScreen(
        tester,
        fetch: (_) async => ServerHealth.fromJson(_json()),
      );

      // Collapsed: one summary line with a preview, the list opens on a click.
      final problems = find.textContaining(RegExp(r'^\d+ problems  '));
      expect(problems, findsOneWidget);
      expect(find.text('caddy is inactive'), findsNothing);
      await tester.tap(problems);
      await tester.pumpAndSettle();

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

    testWidgets('Update PHP shows the dry run, then installs on confirmation',
        (tester) async {
      final calls = <List<String>>[];
      await showScreen(
        tester,
        fetch: (_) async => ServerHealth.fromJson(_json(healthy: true)),
        run: (_, arguments, onOutput, {workingDirectory}) async {
          calls.add(arguments);
          onOutput(arguments.last == '--yes'
              ? 'php8.5-fpm: active'
              : 'php8.5-fpm 8.5.13-3 -> 8.5.13-4');
          return 0;
        },
        phpUpdateAvailable: true,
      );

      await tester.tap(find.text('Update PHP'));
      await tester.pumpAndSettle();
      expect(find.text('Update PHP: dry run'), findsOneWidget);
      await tester.tap(find.text('Show dry run'));
      await tester.pumpAndSettle();

      expect(calls.single.last, '--php');
      expect(find.text('php8.5-fpm 8.5.13-3 -> 8.5.13-4'), findsOneWidget);
      expect(find.text('Update PHP?'), findsOneWidget);
      expect(find.textContaining('PHP-FPM restarts'), findsOneWidget);
      expect(find.text('Also drop the database and its role'), findsNothing);

      await tester.tap(find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Update PHP')));
      await tester.pumpAndSettle();
      expect(calls.last.sublist(3),
          ['/usr/local/sbin/server-update', '--php', '--yes']);
      expect(find.text('Update PHP finished'), findsOneWidget);
    });

    testWidgets(
        'each action sits in its card; Update PHP only with PHP updates',
        (tester) async {
      await showScreen(
        tester,
        fetch: (_) async => ServerHealth.fromJson(_json(healthy: true)),
      );

      Finder inCard(String title, String button) => find.descendant(
          of: find.ancestor(of: find.text(title), matching: find.byType(Card)),
          matching: find.widgetWithText(OutlinedButton, button));
      expect(inCard('Backup', 'Run backup'), findsOneWidget);
      expect(inCard('Mail', 'Test mail'), findsOneWidget);
      // The buttons come first in their cards, above the status lines.
      expect(tester.getTopLeft(find.text('Run backup')).dy,
          lessThan(tester.getTopLeft(find.textContaining('Last ok')).dy));
      expect(
          tester.getTopLeft(find.text('Test mail')).dy,
          lessThan(
              tester.getTopLeft(find.textContaining('Send-only mail')).dy));
      expect(find.text('Update PHP'), findsNothing);
      // Site creation lives behind the app bar's +, not in the panel.
      expect(find.text('New site…'), findsNothing);

      await showScreen(
        tester,
        fetch: (_) async => ServerHealth.fromJson(_json(healthy: true)),
        phpUpdateAvailable: true,
      );
      final update = find.descendant(
          of: find.ancestor(
              of: find.text('Updates'), matching: find.byType(Card)),
          matching: find.widgetWithText(FilledButton, 'Update PHP'));
      expect(update, findsOneWidget);
      expect(
          tester
              .widget<FilledButton>(update)
              .style
              ?.backgroundColor
              ?.resolve({}),
          Colors.orange.shade800);
      expect(tester.getTopLeft(update).dy,
          lessThan(tester.getTopLeft(find.text('OS updates')).dy));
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

  testWidgets('without a selected server the Server view shows a message only',
      (tester) async {
    final fetched = <Server>[];
    await tester.pumpWidget(MyApp(
      preferences: _NoActivePreferences(),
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
          return ServerHealth.fromJson(_json(healthy: true));
        },
      ),
    ));
    await tester.pumpAndSettle();

    // The version/security check heads the projects.
    expect(find.byType(VersionSummaryCard), findsOneWidget);

    await showView(tester, MainView.server);
    expect(find.text('No server selected'), findsOneWidget);
    expect(find.byType(ServerStatusPanel), findsNothing);
    expect(find.byType(VersionSummaryCard), findsNothing);
  });

  testWidgets('the unmatched-sites note follows the server switch',
      (tester) async {
    Map<String, dynamic> site(String name) => {
          ...(_json(healthy: true)['sites'] as List).single
              as Map<String, dynamic>,
          'name': name,
          'domain': '$name.example',
        };
    await tester.pumpWidget(MyApp(
      preferences: _TwoServersPreferences(),
      services: AppServices(
        settings: _OneSite(),
        fetchInfo: (_) async =>
            const SystemInfo(sfVersion: '8.1.11', phpVersion: '8.5.13'),
        checkRepo: (_, __) async =>
            const RepoStatus(branch: 'master', uncommitted: 0),
        readLocal: (_) async => throw Exception('none'),
        openInTargets: const [],
        fetchServerHealth: (server) async => ServerHealth.fromJson({
          ..._json(healthy: true),
          'sites': [site(server.name == 'Second' ? 'blog' : 'shop')],
        }),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('1 site on Test VM has no local project: shop'),
        findsOneWidget);
    expect(find.textContaining('on Second'), findsNothing);

    Future<void> choose(String item) async {
      await tester.tap(find.byTooltip('Switch the server the sites deploy to'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await tester.pumpAndSettle();
    }

    await choose('Second  (remote second)');
    expect(find.text('1 site on Second has no local project: blog'),
        findsOneWidget);
    expect(find.textContaining('on Test VM'), findsNothing);

    // Without a selected server the note covers every server.
    await choose("Each site's own deploy remote");
    expect(
        find.textContaining('on Test VM has no local project'), findsOneWidget);
    expect(
        find.textContaining('on Second has no local project'), findsOneWidget);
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

    // Only local projects are listed: the server's own site has no local project
    // here, so no row shows its status; a note above the projects names it.
    expect(
        find.byWidgetPredicate((widget) =>
            widget is Tooltip &&
            (widget.message ?? '')
                .contains('starter.localhost: not reachable (HTTP 0)')),
        findsNothing);
    expect(find.text('1 site on Test VM has no local project: starter'),
        findsOneWidget);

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
    // The server site carries the project's id, so it belongs to the Shop row.
    final serverSite = {
      'project_id': 'elkuku/shop',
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

    await tapRowButton(tester, 'Shop', 'Remove site on Test VM…', expand: true);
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
