import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kmy_projects/main.dart';
import 'package:kmy_projects/support/app_services.dart';
import 'package:kmy_projects/support/preferences.dart';
import 'package:kmy_projects/support/repo_status.dart';
import 'package:kmy_projects/support/server.dart';
import 'package:kmy_projects/support/server_health.dart';
import 'package:kmy_projects/support/settings.dart';
import 'package:kmy_projects/support/site.dart';
import 'package:kmy_projects/support/site_creator.dart';
import 'package:kmy_projects/support/site_info.dart';
import 'package:kmy_projects/support/version_check.dart';
import 'package:kmy_projects/widgets/site_card.dart';

import 'helpers.dart';

const _plesk =
    Server(name: 'Plesk', remote: 'elkuku.dev', baseUrl: 'https://example.com');
const _healthPlesk = Server(
  name: 'Plesk',
  remote: 'elkuku.dev',
  baseUrl: 'https://example.com',
  healthKind: ServerHealthKind.plesk,
  healthSshHost: 'root@server.example.com',
);
const _vm = Server(
    name: 'Test VM',
    remote: 'vm',
    sshHost: 'localhost',
    sshPort: 2222,
    baseUrl: 'https://vm.localhost:8443');

ServerHealth _healthy() => ServerHealth.fromJson({
      'schema': 1,
      'generatedAt': '2026-11-26T09:00:00Z',
      'host': 'test-vm',
      'problems': 0,
      'system': {
        'os': 'Debian 13.8, kernel 6.12',
        'kernel': '6.12',
        'uptime': ' 09:00:00 up  1:42',
        'rebootRequired': false,
        'rebootPackages': [],
      },
      'services': [
        {'name': 'caddy', 'state': 'active', 'ok': true},
      ],
      'failedUnits': [],
      'disk': [
        {
          'mount': '/',
          'size': '80G',
          'used': '12G',
          'available': '68G',
          'percent': 15,
        },
      ],
      'memory': {'total': '2.0Gi', 'used': '380Mi'},
      'updates': {'pending': 0, 'lastUnattended': '2026-11-26 06:12'},
      'security': {
        'bannedNow': 0,
        'bannedTotal': 7,
        'listening': [22, 80, 443],
        'firewall': [22, 80, 443],
      },
      'backup': {
        'ok': true,
        'lastOk': '2026-11-26 02:30',
        'ageHours': 7,
        'sets': 14,
      },
      'mail': {'configured': true, 'ok': true, 'last': '2026-11-26 06:00'},
      'sites': [
        {
          'name': 'starter',
          'domain': 'starter.localhost',
          'http': 200,
          'certificate': {'days': 0, 'issuer': 'Caddy Local Authority'},
          'release': '20261125-1412',
          'revision': '33abb4d',
          'deploy': {'state': 'ok', 'when': '2026-11-26 08:45'},
          'critical24h': 0,
          'lastCritical': null,
          'problems': [],
        },
      ],
    });

/// Preferences in memory: tests can't read files inside the fake clock of widget tests.
class _Memory extends Preferences {
  List<Server> servers;
  String active;

  _Memory(this.servers, [this.active = '']);

  @override
  Future<ThemeMode> readThemeMode() async => ThemeMode.light;

  @override
  Future<void> writeThemeMode(ThemeMode mode) async {}

  @override
  Future<(List<Server>, String)> readServers() async => (servers, active);

  @override
  Future<void> writeServers(List<Server> servers, String active) async {
    this.servers = servers;
    this.active = active;
  }
}

class _Sites extends Settings {
  final List<Site> sites;
  _Sites(this.sites);

  @override
  Future<List<Site>> readSettings() async => sites;

  @override
  Future<File> writeSettings(List<Site> sites) async {
    final saved = [...sites];
    this.sites
      ..clear()
      ..addAll(saved);
    return File('unused');
  }
}

void main() {
  group('Server', () {
    test('reads back what it saves', () {
      for (final server in [_plesk, _vm]) {
        expect(Server.fromJson(server.toJson()), server);
      }
      expect(_plesk.toJson(), {
        'name': 'Plesk',
        'remote': 'elkuku.dev',
        'baseUrl': 'https://example.com',
      });
      expect(_vm.toJson(), {
        'name': 'Test VM',
        'remote': 'vm',
        'sshHost': 'localhost',
        'sshPort': 2222,
        'baseUrl': 'https://vm.localhost:8443',
      });
      expect(_plesk.isKMyServer, isFalse);
      expect(_vm.isKMyServer, isTrue);
    });

    test('keeps the Plesk health target separate from KMyServer actions', () {
      expect(_healthPlesk.toJson(), {
        'name': 'Plesk',
        'remote': 'elkuku.dev',
        'baseUrl': 'https://example.com',
        'healthKind': 'plesk',
        'healthSshHost': 'root@server.example.com',
      });
      expect(Server.fromJson(_healthPlesk.toJson()), _healthPlesk);
      expect(_healthPlesk.isPlesk, isTrue);
      expect(_healthPlesk.hasHealthCheck, isTrue);
      expect(_healthPlesk.healthTarget, 'root@server.example.com');
      expect(_healthPlesk.isKMyServer, isFalse);

      // An old setting with both fields set still leaves Plesk read-only.
      const both = Server(
        name: 'Plesk',
        remote: 'elkuku.dev',
        sshHost: 'old.example.com',
        healthKind: ServerHealthKind.plesk,
        healthSshHost: 'root@server.example.com',
      );
      expect(both.isKMyServer, isFalse);
      expect(both.healthTarget, 'root@server.example.com');

      expect(Server.healthHostError('root@server.example.com'), isNull);
      expect(Server.healthHostError(''), isNotNull);
      expect(Server.healthHostError('root@host:2222'), isNotNull);
      expect(Server.healthHostError('root:secret@host'), isNotNull);
    });

    test('builds the ssh arguments and the site repository URL', () {
      expect(_vm.sshArgs('root', ['uptime']),
          ['-p', '2222', 'root@localhost', 'uptime']);
      expect(_vm.siteRepoUrl('shop'),
          'ssh://shop@localhost:2222/srv/sites/shop/repo.git');
      expect(
          const Server(name: 'New', remote: 'kmyserver', sshHost: 'h')
              .siteRepoUrl('shop'),
          'shop@h:/srv/sites/shop/repo.git');
      expect(Server.remoteError('kmyserver'), isNull);
      expect(Server.remoteError('my remote'), isNotNull);
    });

    test('adds a subdomain to the base URL, but keeps legacy full domains', () {
      expect(_vm.effectiveBaseUrl, 'https://vm.localhost:8443');
      expect(_vm.hasUrl, isTrue);
      expect(_vm.siteDomain('shop'), 'shop.vm.localhost');
      expect(_vm.siteUrl('shop'), 'https://shop.vm.localhost:8443');
      expect(_plesk.siteDomain('shop'), 'shop.example.com');
      expect(_plesk.siteUrl('shop'), 'https://shop.example.com');

      // Full domains from older settings are not prefixed again.
      expect(_vm.siteDomain('shop.localhost'), 'shop.localhost');
      expect(_vm.siteUrl('shop.localhost'), 'https://shop.localhost:8443');
      expect(_plesk.siteDomain('shop.example.com'), 'shop.example.com');
      expect(_plesk.siteUrl('shop.example.com'), 'https://shop.example.com');

      // Old settings without a base URL still derive one from their legacy fields.
      const legacy = Server(
          name: 'Legacy',
          remote: 'legacy',
          domainSuffix: 'old.localhost',
          sitePort: 8443);
      expect(legacy.effectiveBaseUrl, 'https://old.localhost:8443');
      expect(legacy.siteDomain('shop'), 'shop.old.localhost');
      expect(legacy.siteUrl('shop'), 'https://shop.old.localhost:8443');
      // Saving another server must not strip the address from an untouched legacy one.
      expect(legacy.toJson()['domainSuffix'], 'old.localhost');
      expect(legacy.toJson()['sitePort'], 8443);
      expect(Server.fromJson(legacy.toJson()), legacy);
    });

    test('are kept in preferences.json next to the theme', () async {
      final dir = await Directory.systemTemp.createTemp('servers_test');
      addTearDown(() => dir.delete(recursive: true));
      final preferences = Preferences(directory: () async => dir);

      final (none, noActive) = await preferences.readServers();
      expect(none, isEmpty);
      expect(noActive, '');
      await preferences.writeThemeMode(ThemeMode.dark);
      await preferences.writeServers([_plesk, _vm], 'Test VM');

      final (servers, active) = await preferences.readServers();
      expect(servers, [_plesk, _vm]);
      expect(active, 'Test VM');
      expect(await preferences.readThemeMode(), ThemeMode.dark);

      // Only the canonical base URL is written; legacy URL fields are gone.
      final saved =
          jsonDecode(await File('${dir.path}/preferences.json').readAsString())
              as Map<String, dynamic>;
      expect(saved['servers'], [
        {
          'name': 'Plesk',
          'remote': 'elkuku.dev',
          'baseUrl': 'https://example.com'
        },
        {
          'name': 'Test VM',
          'remote': 'vm',
          'sshHost': 'localhost',
          'sshPort': 2222,
          'baseUrl': 'https://vm.localhost:8443',
        },
      ]);

      // An active server that is no longer in the list means: each site's own remote.
      await preferences.writeServers([_plesk], 'Test VM');
      expect((await preferences.readServers()).$2, '');
    });
  });

  group('switching the server', () {
    Future<List<String>> showApp(WidgetTester tester, _Memory preferences,
        {String siteRemote = SiteTarget.autoDeploy}) async {
      final checked = <String>[];
      await tester.pumpWidget(MyApp(
        preferences: preferences,
        services: AppServices(
          settings: _Sites([
            legacySite(
                name: 'Shop',
                url: 'https://shop.example.com',
                repoPath: '/repo',
                deployRemote: siteRemote)
          ]),
          fetchInfo: (_) async =>
              const SystemInfo(sfVersion: '8.1.11', phpVersion: '8.5.13'),
          checkRepo: (_, remote) async {
            checked.add(remote);
            return const RepoStatus(branch: 'master', uncommitted: 0);
          },
          readLocal: (_) async => throw Exception('none'),
          openInTargets: const [],
          fetchServerHealth: (_) async => _healthy(),
        ),
      ));
      await tester.pumpAndSettle();
      return checked;
    }

    testWidgets('uses the project environment remote on every server',
        (tester) async {
      final preferences = _Memory([_plesk, _vm], 'Test VM');
      final checked = await showApp(tester, preferences);

      expect(checked.last, SiteTarget.autoDeploy);
      expect(find.text('Test VM'), findsOneWidget);

      await tester.tap(find.byTooltip('Switch the server the sites deploy to'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Plesk  (remote elkuku.dev)'));
      await tester.pumpAndSettle();
      expect(checked.last, SiteTarget.autoDeploy);
      expect(preferences.active, 'Plesk');

      await tester.tap(find.byTooltip('Switch the server the sites deploy to'));
      await tester.pumpAndSettle();
      await tester.tap(find.text("Each site's own deploy remote"));
      await tester.pumpAndSettle();
      expect(checked.last, SiteTarget.autoDeploy);
      expect(preferences.active, '');
    });

    testWidgets(
        'projects outside the selected server are dimmed with a clear deploy action',
        (tester) async {
      await tester.pumpWidget(MyApp(
        preferences: _Memory([_vm], 'Test VM'),
        services: AppServices(
          settings: _Sites([
            legacySite(
              name: 'Shop',
              url: 'https://shop.vm.localhost:8443',
              repoPath: '/repo-shop',
              server: 'Test VM',
            ),
            legacySite(
              name: 'Local',
              url: 'https://local.example.com',
              repoPath: '/repo-local',
            ),
          ]),
          fetchInfo: (_) async =>
              const SystemInfo(sfVersion: '8.1.11', phpVersion: '8.5.13'),
          checkRepo: (_, __) async =>
              const RepoStatus(branch: 'master', uncommitted: 0),
          readLocal: (_) async => throw Exception('none'),
          openInTargets: const [],
          fetchServerHealth: (_) async => _healthy(),
        ),
      ));
      await tester.pumpAndSettle();

      final cards = tester.widgetList<SiteCard>(find.byType(SiteCard));
      expect(cards.where((card) => card.site.onSelectedServer == true),
          hasLength(1));
      expect(cards.where((card) => card.site.onSelectedServer == false),
          hasLength(1));
      expect(
        tester
            .widgetList<Opacity>(find.byType(Opacity))
            .any((opacity) => opacity.opacity == 0.55),
        isTrue,
      );

      final tooltip = find.byTooltip('Deploy this project to Test VM…');
      expect(tooltip, findsOneWidget);
      final button = tester.widget<IconButton>(find.descendant(
        of: tooltip,
        matching: find.byType(IconButton),
      ));
      final colors =
          Theme.of(tester.element(find.byType(SiteCard).first)).colorScheme;
      expect((button.icon as Icon).color, colors.primary);
    });

    testWidgets('a switch reuses cached project responses and refreshes fully',
        (tester) async {
      final checked = <List<String>>[];
      final repos = <(String, String)>[];
      final both = Site(
        name: 'Both',
        repoPath: '/repo-both',
        githubRepo: 'https://github.com/example/both',
        targets: [
          const SiteTarget(
              name: 'vm',
              server: 'Test VM',
              url: 'https://both.vm.localhost:8443',
              deployRemote: 'vm'),
          const SiteTarget(
              name: 'plesk',
              server: 'Plesk',
              url: 'https://both.example.com',
              deployRemote: 'elkuku.dev'),
        ],
      );
      final vmOnly = legacySite(
        name: 'VM only',
        url: 'https://only.vm.localhost:8443',
        repoPath: '/repo-only',
        server: 'Test VM',
      );

      await tester.pumpWidget(MyApp(
        preferences: _Memory([_vm, _healthPlesk], 'Test VM'),
        autoVersionCheck: true,
        services: AppServices(
          settings: _Sites([both, vmOnly]),
          fetchInfo: (_) async =>
              const SystemInfo(sfVersion: '8.1.11', phpVersion: '8.5.13'),
          checkRepo: (path, remote) async {
            repos.add((path, remote));
            return const RepoStatus(branch: 'master', uncommitted: 0);
          },
          readLocal: (_) async => throw Exception('none'),
          openInTargets: const [],
          fetchServerHealth: (_) async => _healthy(),
          checkVersions: (sites, server, {onProjectChecked}) async {
            checked.add(sites.map((site) => site.name).toList());
            return VersionReport(
                server: ServerVersion(host: server?.name ?? 'local'));
          },
        ),
      ));
      await tester.pumpAndSettle();

      expect(checked.last, ['Both', 'VM only']);
      final reposAfterStartup = repos.length;

      await tester.tap(find.byTooltip('Switch the server the sites deploy to'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Plesk  (remote elkuku.dev)'));
      await tester.pumpAndSettle();

      // The project report is still fresh, so only the Plesk server half is read.
      // Only the project deployed there gets a new repository status.
      expect(checked.last, isEmpty);
      expect(repos.length, reposAfterStartup + 1);
      expect(repos.last, ('/repo-both', 'elkuku.dev'));

      await tester
          .tap(find.byTooltip('Refresh sites, server status and checks'));
      await tester.pumpAndSettle();
      expect(checked.last, ['Both', 'VM only']);
    });

    testWidgets('switching shows a scoped spinner until the new data arrives',
        (tester) async {
      final preferences = _Memory([_vm, _healthPlesk], 'Test VM');
      var fetches = 0;
      final gate = Completer<ServerHealth>();
      await tester.pumpWidget(MyApp(
        preferences: preferences,
        services: AppServices(
          settings: _Sites([
            legacySite(
                name: 'Shop',
                url: 'https://shop.example.com',
                repoPath: '/repo')
          ]),
          fetchInfo: (_) async =>
              const SystemInfo(sfVersion: '8.1.11', phpVersion: '8.5.13'),
          checkRepo: (_, __) async =>
              const RepoStatus(branch: 'master', uncommitted: 0),
          readLocal: (_) async => throw Exception('none'),
          openInTargets: const [],
          // The two startup reports are instant; the ones after switching wait.
          fetchServerHealth: (_) async {
            fetches++;
            return fetches > 2 ? gate.future : _healthy();
          },
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Switch the server the sites deploy to'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Plesk  (remote elkuku.dev)'));
      await tester.pump();

      // Only the server menu spins; the old list stays visible and usable.
      expect(find.byTooltip('Switching server…'), findsOneWidget);
      expect(find.textContaining('Loading Plesk data'), findsNothing);

      gate.complete(_healthy());
      await tester.pumpAndSettle();
      expect(find.byTooltip('Switching server…'), findsNothing);
      expect(preferences.active, 'Plesk');
    });

    testWidgets('the switch spinner stops once the server report is in',
        (tester) async {
      var checks = 0;
      final gate = Completer<VersionReport>();
      await tester.pumpWidget(MyApp(
        preferences: _Memory([_vm, _healthPlesk], 'Test VM'),
        autoVersionCheck: true,
        services: AppServices(
          settings: _Sites([
            legacySite(
                name: 'Shop',
                url: 'https://shop.example.com',
                repoPath: '/repo',
                server: 'Plesk')
          ]),
          fetchInfo: (_) async =>
              const SystemInfo(sfVersion: '8.1.11', phpVersion: '8.5.13'),
          checkRepo: (_, __) async =>
              const RepoStatus(branch: 'master', uncommitted: 0),
          readLocal: (_) async => throw Exception('none'),
          openInTargets: const [],
          fetchServerHealth: (_) async => _healthy(),
          // The startup check is instant; the one after switching (Composer) is slow.
          checkVersions: (sites, server, {onProjectChecked}) async {
            checks++;
            return checks > 1
                ? gate.future
                : VersionReport(server: ServerVersion(host: 'start'));
          },
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Switch the server the sites deploy to'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Plesk  (remote elkuku.dev)'));
      await tester.pump();
      await tester.pump();
      await tester.pump();

      // The version check is still running, but the menu spinner is already gone.
      expect(checks, 2);
      expect(find.byTooltip('Switching server…'), findsNothing);

      gate.complete(VersionReport(server: ServerVersion(host: 'Plesk')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Switching server…'), findsNothing);
    });

    testWidgets(
        'a late result of the previous server does not replace the new one',
        (tester) async {
      final pleskGate = Completer<VersionReport>();
      final memory = _Memory([_vm, _healthPlesk], 'Plesk');
      await tester.pumpWidget(MyApp(
        preferences: memory,
        autoVersionCheck: true,
        services: AppServices(
          settings: _Sites([
            legacySite(
                name: 'Shop',
                url: 'https://shop.example.com',
                repoPath: '/repo')
          ]),
          fetchInfo: (_) async =>
              const SystemInfo(sfVersion: '8.1.11', phpVersion: '8.5.13'),
          checkRepo: (_, __) async =>
              const RepoStatus(branch: 'master', uncommitted: 0),
          readLocal: (_) async => throw Exception('none'),
          openInTargets: const [],
          fetchServerHealth: (_) async => _healthy(),
          // Plesk's ssh times out long after the switch; the VM answers at once.
          checkVersions: (sites, server, {onProjectChecked}) async {
            for (final site in sites) {
              onProjectChecked?.call(
                  site, ProjectVersion(name: site.name, repoPath: '/repo'));
            }
            return server?.name == 'Plesk'
                ? pleskGate.future
                : VersionReport(serverError: 'vm check error');
          },
        ),
      ));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // Plesk's check still spins, so nothing settles until the switch.
      await tester.tap(find.byTooltip('Switch the server the sites deploy to'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // The menu cannot settle while Plesk's check spins; choose with the keyboard.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(memory.active, 'Test VM');
      // The server half of the check is shown in the Server view.
      await showView(tester, MainView.server);
      expect(find.textContaining('vm check error'), findsOneWidget);

      pleskGate.complete(VersionReport(serverError: 'plesk ssh timed out'));
      await tester.pumpAndSettle();
      expect(find.textContaining('plesk ssh timed out'), findsNothing);
      expect(find.textContaining('vm check error'), findsOneWidget);
      expect(find.textContaining('Version check failed'), findsNothing);
    });

    testWidgets('a Plesk server gets a separate read-only health target',
        (tester) async {
      final preferences = _Memory([]);
      await showApp(tester, preferences);

      await tester.tap(find.byTooltip('Switch the server the sites deploy to'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Servers…'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add server'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Name'), 'Plesk');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Git remote'), 'elkuku.dev');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Server base URL'),
          'https://example.com');
      await tester.ensureVisible(
          find.byType(DropdownButtonFormField<ServerHealthKind>));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<ServerHealthKind>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Plesk').last);
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Plesk SSH target'),
          'root@server.example.com');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(preferences.servers, [_healthPlesk]);
    });

    testWidgets('leaves sites alone that never deploy', (tester) async {
      final checked = await showApp(tester, _Memory([_vm], 'Test VM'),
          siteRemote: SiteTarget.noDeploy);

      expect(checked.last, SiteTarget.noDeploy);
    });

    testWidgets('renaming a server in the app keeps its environments',
        (tester) async {
      final preferences = _Memory([_plesk, _vm], 'Test VM');
      final settings = _Sites([
        const Site(
          name: 'Shop',
          repoPath: '/repo',
          githubRepo: 'https://github.com/elkuku/shop',
          targets: [
            SiteTarget(name: 'Shop', server: 'Plesk', subdomain: 'shop'),
            SiteTarget(
                name: 'Test VM',
                server: 'Test VM',
                subdomain: 'shop',
                deployRemote: 'vm'),
          ],
        ),
      ]);
      await tester.pumpWidget(MyApp(
        preferences: preferences,
        services: AppServices(
          settings: settings,
          fetchInfo: (_) async =>
              const SystemInfo(sfVersion: '8.1.11', phpVersion: '8.5.13'),
          checkRepo: (_, __) async =>
              const RepoStatus(branch: 'master', uncommitted: 0),
          readLocal: (_) async => throw Exception('none'),
          openInTargets: const [],
          fetchServerHealth: (_) async => _healthy(),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Switch the server the sites deploy to'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Servers…'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Edit Test VM'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Name'), 'IONOS US');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(preferences.servers.map((server) => server.name),
          ['Plesk', 'IONOS US']);
      // The active server follows its rename instead of falling back to none.
      expect(preferences.active, 'IONOS US');
      expect(settings.sites.single.targets, const [
        SiteTarget(name: 'Shop', server: 'Plesk', subdomain: 'shop'),
        SiteTarget(
            name: 'IONOS US',
            server: 'IONOS US',
            subdomain: 'shop',
            deployRemote: 'vm'),
      ]);
    });

    testWidgets('servers can be added in the app', (tester) async {
      final preferences = _Memory([]);
      await showApp(tester, preferences);

      await tester.tap(find.byTooltip('Switch the server the sites deploy to'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Servers…'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add server'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Name'), 'New server');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Git remote'), 'kmyserver');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Server base URL'),
          'https://new.example.com');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'SSH host'), 'new.example.com');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(preferences.servers, [
        const Server(
            name: 'New server',
            remote: 'kmyserver',
            sshHost: 'new.example.com',
            baseUrl: 'https://new.example.com')
      ]);
    });
  });

  group('renaming a server', () {
    test('moves the environments on it to the new name', () {
      const shop = Site(name: 'Shop', targets: [
        SiteTarget(name: 'Live', url: 'https://shop.example.org'),
        SiteTarget(
            name: 'Test VM',
            server: 'Test VM',
            subdomain: 'shop',
            deployRemote: 'vm',
            projectId: 'elkuku/shop'),
        SiteTarget(name: 'Staging', server: 'Test VM', subdomain: 'shop-dev'),
      ]);
      const blog = Site(name: 'Blog', targets: [
        SiteTarget(name: 'Blog', server: 'Plesk', subdomain: 'blog'),
      ]);

      final renamed = Site.renameServers([shop, blog], {'Test VM': 'IONOS US'});

      expect(renamed[0].targets, const [
        SiteTarget(name: 'Live', url: 'https://shop.example.org'),
        // Named like its server: follows the rename.
        SiteTarget(
            name: 'IONOS US',
            server: 'IONOS US',
            subdomain: 'shop',
            deployRemote: 'vm',
            projectId: 'elkuku/shop'),
        // The user's own name stays.
        SiteTarget(name: 'Staging', server: 'IONOS US', subdomain: 'shop-dev'),
      ]);
      expect(identical(renamed[1], blog), isTrue);
      expect(identical(Site.renameServers([shop], const {})[0], shop), isTrue);
    });
  });

  group('new site from a template', () {
    const site = NewSite(
      server: _vm,
      name: 'shop',
      domain: 'shop',
      url: 'https://shop.vm.localhost:8443',
      template: 'symfony-starter',
      parentDir: '/home/me/repos/',
      github: true,
    );

    test('creates it on the server, clones it and makes a GitHub repo',
        () async {
      final runs = <String>[];
      final steps = <CreateStep>[];
      final lines = <String>[];
      final failed = await SiteCreator((exe, args, onOutput,
          {String? workingDirectory}) async {
        runs.add('$exe ${args.join(' ')}');
        onOutput('$exe ok');
        return 0;
      }).create(site, onStep: steps.add, onOutput: lines.add);

      expect(failed, isNull);
      expect(steps, CreateStep.values);
      expect(runs, [
        'ssh -p 2222 root@localhost /usr/local/sbin/site-add shop --domain shop.vm.localhost --template symfony-starter',
        'git clone -o vm ssh://shop@localhost:2222/srv/sites/shop/repo.git /home/me/repos/shop',
        'gh repo create shop --private --source /home/me/repos/shop --remote origin --push',
      ]);
      // site-add's output is shown like a server's output (its deploy steps, errors).
      expect(lines.first, 'remote: ssh ok');
    });

    test('creates a public GitHub repository when requested', () async {
      final runs = <String>[];
      final publicSite = NewSite(
        server: site.server,
        name: site.name,
        domain: site.domain,
        url: site.url,
        template: site.template,
        parentDir: site.parentDir,
        github: site.github,
        githubPrivate: false,
      );
      final failed = await SiteCreator((exe, args, onOutput,
          {String? workingDirectory}) async {
        runs.add('$exe ${args.join(' ')}');
        onOutput('$exe ok');
        return 0;
      }).create(publicSite, onStep: (_) {}, onOutput: (_) {});

      expect(failed, isNull);
      expect(runs.last,
          'gh repo create shop --public --source /home/me/repos/shop --remote origin --push');
    });

    test('skips the GitHub repository when it is not requested', () async {
      final runs = <String>[];
      final localSite = NewSite(
        server: site.server,
        name: site.name,
        domain: site.domain,
        url: site.url,
        template: site.template,
        parentDir: site.parentDir,
      );
      final failed = await SiteCreator((exe, args, onOutput,
          {String? workingDirectory}) async {
        runs.add(exe);
        return 0;
      }).create(localSite, onStep: (_) {}, onOutput: (_) {});

      expect(failed, isNull);
      expect(runs, ['ssh', 'git']);
    });

    test('stops at the first failing step', () async {
      final runs = <String>[];
      final failed = await SiteCreator((exe, args, onOutput,
          {String? workingDirectory}) async {
        runs.add(exe);
        return exe == 'git' ? 128 : 0;
      }).create(site, onStep: (_) {}, onOutput: (_) {});

      expect(failed, 'Cloning the site failed');
      expect(runs, ['ssh', 'git']);
    });

    test('checks name, subdomain and template', () {
      expect(NewSite.nameError('shop-2'), isNull);
      expect(NewSite.nameError('Shop'), isNotNull);
      expect(NewSite.nameError('s'), isNotNull);
      expect(NewSite.subdomainError('shop'), isNull);
      expect(NewSite.subdomainError('shop-2'), isNull);
      expect(NewSite.subdomainError('Shop'), isNotNull);
      expect(NewSite.subdomainError('my shop'), isNotNull);
      expect(NewSite.domainError('shop.example.com'), isNull);
      expect(NewSite.templateError('symfony-starter'), isNull);
      expect(NewSite.templateError('https://github.com/symfony/demo.git#main'),
          isNull);
      expect(NewSite.templateError('https://x.git; rm -rf /'), isNotNull);
      expect(NewSite.templateError('git@github.com:a/b.git'), isNotNull);
    });

    testWidgets('the dialog creates the site and adds it to the list',
        (tester) async {
      tester.view.physicalSize = const Size(1000, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final runs = <String>[];
      final sites = <Site>[];
      await tester.pumpWidget(MyApp(
        preferences: _Memory([_plesk, _vm], 'Plesk'),
        services: AppServices(
          // No real ssh in a widget test.
          fetchServerHealth: (_) async => _healthy(),
          settings: _Sites(sites),
          fetchInfo: (_) async =>
              const SystemInfo(sfVersion: '8.1.11', phpVersion: '8.5.13'),
          checkRepo: (_, __) async =>
              const RepoStatus(branch: 'master', uncommitted: 0),
          readLocal: (_) async => throw Exception('none'),
          openInTargets: const [],
          pathExists: (_) async => false,
          run: (exe, args, onOutput, {String? workingDirectory}) async {
            runs.add(exe);
            onOutput('done');
            return 0;
          },
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Add site'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New on KMyServer'));
      await tester.pumpAndSettle();
      expect(find.text('New site from a template'), findsOneWidget);

      await tester.enterText(
          find.widgetWithText(TextFormField, 'Site name'), 'shop');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Display name'), 'Shop');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Subdomain'), 'shop');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'GitHub repository'),
          'https://github.com/elkuku/shop');
      // The address follows the subdomain, with the server's base URL and port.
      expect(find.textContaining('https://shop.vm.localhost:8443'),
          findsOneWidget);
      await tester.tap(find.text('Create a GitHub repository'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Create'));
      await tester.pumpAndSettle();

      expect(runs, ['ssh', 'git']);
      expect(find.text('shop is ready'), findsOneWidget);
      await tester.tap(find.text('Add to the list'));
      await tester.pumpAndSettle();

      expect(sites.single.name, 'Shop');
      expect(sites.single.githubRepo, 'https://github.com/elkuku/shop');
      expect(sites.single.mainTarget.subdomain, 'shop');
      expect(sites.single.mainTarget.server, 'Test VM');
      expect(sites.single.mainTarget.urlFor(_vm),
          'https://shop.vm.localhost:8443');
      expect(sites.single.repoPath, endsWith('/repos/shop'));
    });

    testWidgets('the dialog can create a public GitHub repository',
        (tester) async {
      tester.view.physicalSize = const Size(1000, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final runs = <String>[];
      await tester.pumpWidget(MyApp(
        preferences: _Memory([_plesk, _vm], 'Plesk'),
        services: AppServices(
          // No real ssh in a widget test.
          fetchServerHealth: (_) async => _healthy(),
          settings: _Sites(<Site>[]),
          fetchInfo: (_) async =>
              const SystemInfo(sfVersion: '8.1.11', phpVersion: '8.5.13'),
          checkRepo: (_, __) async =>
              const RepoStatus(branch: 'master', uncommitted: 0),
          readLocal: (_) async => throw Exception('none'),
          openInTargets: const [],
          pathExists: (_) async => false,
          run: (exe, args, onOutput, {String? workingDirectory}) async {
            runs.add('$exe ${args.join(' ')}');
            onOutput('done');
            return 0;
          },
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Add site'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New on KMyServer'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Site name'), 'shop');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Display name'), 'Shop');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Subdomain'), 'shop');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'GitHub repository'),
          'https://github.com/elkuku/shop');
      expect(find.textContaining('https://shop.vm.localhost:8443'),
          findsOneWidget);
      await tester.tap(find.text('Private repository'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Create'));
      await tester.pumpAndSettle();

      expect(runs.last,
          startsWith('gh repo create elkuku/shop --public --source '));
      expect(runs.last, endsWith('/repos/shop --remote origin --push'));
      expect(runs.last, isNot(contains('--private')));
    });

    testWidgets(
        'one wizard switches between an existing project and a new site',
        (tester) async {
      await tester.pumpWidget(MyApp(
        preferences: _Memory([_plesk, _vm], 'Plesk'),
        services: AppServices(
          // No real ssh in a widget test.
          fetchServerHealth: (_) async => _healthy(),
          settings: _Sites(<Site>[]),
          fetchInfo: (_) async =>
              const SystemInfo(sfVersion: '8.1.11', phpVersion: '8.5.13'),
          checkRepo: (_, __) async =>
              const RepoStatus(branch: 'master', uncommitted: 0),
          readLocal: (_) async => throw Exception('none'),
          openInTargets: const [],
          pathExists: (_) async => false,
          run: (_, __, ___, {String? workingDirectory}) async => 0,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Add site'));
      await tester.pumpAndSettle();
      expect(
          find.widgetWithText(TextField, 'Local repository'), findsOneWidget);
      expect(find.text('No environment yet — add one to continue.'),
          findsOneWidget);

      await tester.tap(find.text('New on KMyServer'));
      await tester.pumpAndSettle();
      expect(find.text('New site from a template'), findsOneWidget);
      expect(find.text('Create a GitHub repository'), findsOneWidget);

      await tester.tap(find.text('Existing project'));
      await tester.pumpAndSettle();
      expect(
          find.widgetWithText(TextField, 'Local repository'), findsOneWidget);
      expect(find.text('No environment yet — add one to continue.'),
          findsOneWidget);
    });
  });

  test('local certificates are accepted for loopback addresses only', () {
    for (final host in ['localhost', 'shop.localhost', '127.0.0.1', '::1']) {
      expect(AppServices.isLocalHost(host), isTrue, reason: host);
    }
    for (final host in [
      'example.com',
      'localhost.example.com',
      'shop.localhost.evil.com',
      '10.0.0.1',
      '1270.0.0.1',
    ]) {
      expect(AppServices.isLocalHost(host), isFalse, reason: host);
    }
  });
}
