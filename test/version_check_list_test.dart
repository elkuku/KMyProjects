import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kmy_projects/main.dart';
import 'package:kmy_projects/screens/server_status_screen.dart';
import 'package:kmy_projects/support/app_services.dart';
import 'package:kmy_projects/support/preferences.dart';
import 'package:kmy_projects/support/repo_status.dart';
import 'package:kmy_projects/support/server.dart';
import 'package:kmy_projects/support/server_health.dart';
import 'package:kmy_projects/support/settings.dart';
import 'package:kmy_projects/support/site.dart';
import 'package:kmy_projects/support/site_info.dart';
import 'package:kmy_projects/support/version_check.dart';
import 'package:kmy_projects/widgets/version_summary_card.dart';

import 'helpers.dart';

const plesk = Server(
  name: 'Plesk elkuku.dev',
  remote: 'elkuku.dev',
  baseUrl: 'https://elkuku.dev',
  healthKind: ServerHealthKind.plesk,
  healthSshHost: 'root@server.elkuku.dev',
);

final site = Site(
  name: '4E Ecuador',
  repoPath: '~/repos/4e-website',
  githubRepo: 'https://github.com/elkuku/4e-website',
  targets: const [
    SiteTarget(
        name: 'prod', url: 'https://4e.example.com', deployRemote: 'prod'),
  ],
);

final secondSite = Site(
  name: 'KGPSDiary',
  repoPath: '~/repos/KGPSDiary',
  githubRepo: 'https://github.com/elkuku/KGPSDiary',
  targets: const [
    SiteTarget(
        name: 'prod', url: 'https://diary.example.com', deployRemote: 'prod'),
  ],
);

/// One project whose only asset update is withheld by `minimum_release_age`:
/// the registry's newest version is too new to install.
VersionReport withheldReport() => VersionReport(
      generatedAt: DateTime.utc(2026, 11, 29, 15),
      server: const ServerVersion(
        host: 'server.elkuku.dev',
        os: 'Debian GNU/Linux 13 (trixie)',
        plesk: 'Product version: Plesk Obsidian 18.0.82.5',
      ),
      projects: [
        ProjectVersion(
          name: '4E Ecuador',
          repoPath: '/home/elkuku/repos/4e-website',
          phpConstraint: '>=8.4',
          symfony: '8.1.11',
          outdatedAssets: const [
            OutdatedAsset(
              name: 'bootstrap',
              current: '5.3.0',
              latest: '5.3.0',
              status: 'withheld',
              withheld: '6.0.1',
            ),
          ],
        ),
      ],
    );

VersionReport report() => VersionReport(
      generatedAt: DateTime.utc(2026, 11, 29, 15),
      server: const ServerVersion(
        host: 'server.elkuku.dev',
        os: 'Debian GNU/Linux 13 (trixie)',
        plesk: 'Product version: Plesk Obsidian 18.0.82.5',
        phpCli: 'PHP 8.5.13 (cli)',
        phpFpm: 'php85-fpm',
        phpDetails: 'PHP 8.5.13 (cli) (built: Nov 20 2026) (NTS)',
        phpPackages: [
          PackageUpdate(
              name: 'php8.5-fpm', version: '8.5.13-3+debsuryorg13.1+1'),
        ],
        updates: [
          PackageUpdate(
              name: 'php85-cli',
              version: '8.5.14-1',
              origin: 'o=Debian,a=stable-security',
              security: true),
        ],
      ),
      projects: [
        ProjectVersion(
          name: '4E Ecuador',
          repoPath: '/home/elkuku/repos/4e-website',
          phpConstraint: '>=8.4',
          symfony: '8.1.11',
          outdated: const [
            OutdatedPackage(
                name: 'symfony/http-kernel',
                version: '8.1.11',
                latest: '8.2.0',
                direct: true),
            OutdatedPackage(
                name: 'twig/twig', version: '3.30.0', latest: '3.31.1'),
          ],
          advisories: const [
            SecurityAdvisory(
              package: 'symfony/framework-bundle',
              id: 'CVE-2026-133745',
              title: 'Security bypass',
              affectedVersions: '>=8.0,<8.1.12',
            ),
          ],
          outdatedAssets: const [
            OutdatedAsset(
              name: 'bootstrap',
              current: '5.2.0',
              latest: '5.3.0',
              status: 'update-possible',
            ),
          ],
          outdatedRecipes: const [
            OutdatedRecipe(
              package: 'symfony/framework-bundle',
              status: 'update available',
            ),
          ],
        ),
        const ProjectVersion(
          name: 'KGPSDiary',
          repoPath: '/home/elkuku/repos/KGPSDiary',
          status: ProjectVersionStatus.noComposer,
          error: 'No composer.lock in this repository',
        ),
      ],
    );

class _Preferences extends Preferences {
  @override
  Future<ThemeMode> readThemeMode() async => ThemeMode.light;

  @override
  Future<void> writeThemeMode(ThemeMode mode) async {}

  @override
  Future<(List<Server>, String)> readServers() async => ([plesk], plesk.name);
}

class _Settings extends Settings {
  _Settings([this.sites = const []]);

  final List<Site> sites;

  @override
  Future<List<Site>> readSettings() async =>
      sites.isEmpty ? [site, secondSite] : sites;
}

ServerHealth sampleHealth() => ServerHealth.fromJson({
      'schema': 1,
      'generatedAt': '2026-11-29T15:00:00Z',
      'host': 'server.elkuku.dev',
      'source': 'plesk',
      'pleskVersion': 'Product version: Plesk Obsidian 18.0.82.5',
      'problems': 0,
      'system': {
        'os': 'Debian',
        'kernel': '6',
        'uptime': '',
        'rebootRequired': false,
        'rebootPackages': [],
      },
      'services': [],
      'failedUnits': [],
      'disk': [],
      'memory': {'total': '', 'used': ''},
      'updates': {'pending': 0, 'lastUnattended': ''},
      'security': {
        'supported': false,
        'bannedNow': 0,
        'bannedTotal': 0,
        'listening': [],
        'firewall': [],
      },
      'backup': {
        'supported': false,
        'ok': true,
        'lastOk': '',
        'ageHours': 0,
        'sets': 0,
      },
      'mail': {
        'supported': false,
        'configured': false,
        'ok': false,
        'last': '',
      },
      'sites': [],
    });

Future<void> showApp(WidgetTester tester,
    {Future<VersionReport> Function()? check,
    VersionReport? initialReport,
    bool autoVersionCheck = true,
    bool settle = true,
    List<Site>? sites,
    CheckVersions? checkVersions,
    Future<ServerHealth> Function(Server server)? fetchServerHealth}) async {
  tester.view.physicalSize = const Size(1200, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final runCheck = check ?? () async => report();
  await tester.pumpWidget(MyApp(
    preferences: _Preferences(),
    initialVersionReport: initialReport,
    autoVersionCheck: autoVersionCheck,
    services: AppServices(
      settings: _Settings(sites ?? const []),
      fetchInfo: (_) async =>
          const SystemInfo(sfVersion: '8.1.11', phpVersion: '8.5.13'),
      checkRepo: (_, __) async =>
          const RepoStatus(branch: 'master', uncommitted: 0),
      readLocal: (_) async => throw Exception('none'),
      openInTargets: const [],
      fetchServerHealth: fetchServerHealth ?? ((_) async => sampleHealth()),
      checkVersions:
          checkVersions ?? ((_, __, {onProjectChecked}) => runCheck()),
    ),
  ));
  if (settle) {
    await tester.pumpAndSettle();
  }
}

Finder tooltipContaining(String text) => find.byWidgetPredicate((widget) =>
    widget is Tooltip &&
    (widget.message ?? widget.richMessage?.toPlainText() ?? '').contains(text));

void main() {
  testWidgets('the check fills the summary above the projects and their rows',
      (tester) async {
    var checked = 0;
    await showApp(tester, check: () async {
      checked++;
      return report();
    });

    expect(checked, 1);
    expect(find.byTooltip('Version check'), findsNothing);
    // The summary heads the project list (the start view), not the server panel.
    expect(find.byType(VersionSummaryCard), findsOneWidget);
    expect(
      find.ancestor(
        of: find.byType(VersionSummaryCard),
        matching: find.byType(ReorderableListView),
      ),
      findsOneWidget,
    );
    // The projects' card counts advisories only; the server's PHP and security
    // updates are in the server panel.
    expect(find.text('URGENT: 1 advisory in 1 project'), findsOneWidget);
    expect(find.text('PHP CLI'), findsNothing);
    expect(find.textContaining('URGENT: 1 security update'), findsNothing);
    // The summary counts outdated assets and recipes over all projects.
    expect(find.textContaining('1 outdated asset'), findsOneWidget);
    expect(find.textContaining('1 outdated recipe'), findsOneWidget);
    // Collapsed project badges are icons only; their text lives in the tooltip
    // until the row is expanded.
    expect(find.text('URGENT: 1 advisory'), findsNothing);
    expect(tooltipContaining('CVE-2026-133745'), findsOneWidget);
    expect(tooltipContaining('bootstrap 5.2.0 → 5.3.0'), findsOneWidget);
    expect(tooltipContaining('symfony/framework-bundle (update available)'),
        findsOneWidget);
    expect(tooltipContaining('Symfony 8.1.11 → 8.2.0'), findsOneWidget);
    expect(find.byTooltip('No composer.lock'), findsOneWidget);

    await showView(tester, MainView.server);
    expect(
      find.ancestor(
        of: find.byType(ServerVersionDetails),
        matching: find.byType(ServerStatusPanel),
      ),
      findsOneWidget,
    );
    expect(find.text('PHP CLI'), findsOneWidget);
    // The short version in the row, the full one behind the (i) icon of both PHP rows.
    expect(find.text('8.5.13'), findsWidgets);
    expect(tooltipContaining('php8.5-fpm  8.5.13-3+debsuryorg13.1+1'),
        findsNWidgets(2));
    expect(tooltipContaining('(built: Nov 20 2026) (NTS)'), findsNWidgets(2));
    // The installed builds are only in the tooltip, not rows of their own.
    expect(find.textContaining('8.5.13-3+debsuryorg13.1+1'), findsNothing);
    // The update list is folded behind its summary line until clicked.
    final updates = find.textContaining('URGENT: 1 security update of ');
    expect(updates, findsOneWidget);
    expect(find.text('php85-cli'), findsNothing);
    await tester.tap(updates);
    await tester.pumpAndSettle();
    expect(find.text('php85-cli'), findsOneWidget);
    // The version check's OS line is not repeated beside the status report.
    expect(find.text('Debian GNU/Linux 13 (trixie)'), findsNothing);
  });

  testWidgets('the expanded row shows full badge labels with every detail',
      (tester) async {
    await showApp(tester);

    await tester.tap(find.byTooltip('Show details').first);
    await tester.pumpAndSettle();

    // Counts and Symfony versions appear once, as full badges in the details.
    expect(find.text('URGENT: 1 advisory'), findsOneWidget);
    expect(find.text('1 outdated package'), findsOneWidget);
    expect(find.text('Symfony 8.1.11 → 8.2.0'), findsOneWidget);
    expect(find.text('URGENT: 1 security advisory'), findsNothing);

    // Both lists start collapsed; open each one to see the full report.
    // The count badges are the headers of their collapsed lists, shown once.
    expect(find.text('URGENT: security advisories'), findsNothing);
    expect(find.text('Outdated packages'), findsNothing);
    expect(find.textContaining('CVE-2026-133745'), findsNothing);
    expect(find.textContaining('symfony/http-kernel'), findsNothing);

    await tester.tap(find.text('URGENT: 1 advisory'));
    await tester.pumpAndSettle();
    expect(find.textContaining('CVE-2026-133745'), findsOneWidget);
    expect(find.text('Affected: >=8.0,<8.1.12'), findsOneWidget);

    await tester.tap(find.text('1 outdated package'));
    await tester.pumpAndSettle();
    expect(find.textContaining('symfony/http-kernel'), findsOneWidget);
    // The indirect Twig update is hidden from the warning and its list.
    expect(find.textContaining('twig/twig'), findsNothing);
    expect(find.text('>=8.4'), findsOneWidget);

    expect(find.text('1 outdated asset'), findsOneWidget);
    expect(find.text('1 outdated recipe'), findsOneWidget);

    await tester.tap(find.text('1 outdated asset'));
    await tester.pumpAndSettle();
    expect(find.textContaining('bootstrap'), findsOneWidget);
    expect(find.textContaining('5.2.0 → 5.3.0'), findsOneWidget);

    await tester.tap(find.text('1 outdated recipe'));
    await tester.pumpAndSettle();
    expect(find.textContaining('symfony/framework-bundle'), findsWidgets);
    expect(find.textContaining('update available'), findsOneWidget);
  });

  testWidgets('a withheld asset names the version that is too new',
      (tester) async {
    await showApp(tester, check: () async => withheldReport());

    // The collapsed tooltip shows the withheld version, not current → current.
    expect(
      tooltipContaining('bootstrap 5.3.0 → 6.0.1 (withheld: too new)'),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Show details').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('1 outdated asset'));
    await tester.pumpAndSettle();

    expect(find.textContaining('bootstrap'), findsOneWidget);
    expect(
      find.text('5.3.0 → 6.0.1 (withheld: too new)'),
      findsOneWidget,
    );
  });

  testWidgets('refresh reruns the checks and keeps the rows in place',
      (tester) async {
    var checked = 0;
    await showApp(tester, check: () async {
      checked++;
      return report();
    });

    await tester.tap(find.byTooltip('Refresh sites, server status and checks'));
    await tester.pumpAndSettle();

    expect(checked, 2);
    expect(tooltipContaining('CVE-2026-133745'), findsOneWidget);
  });

  testWidgets('a pending check only spins in the summary and affected rows',
      (tester) async {
    final gate = Completer<VersionReport>();
    await showApp(tester, check: () => gate.future, settle: false);

    // Let the row and health futures settle, but not the gated check.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.byTooltip('Checking versions and advisories…'), findsWidgets);
    expect(find.textContaining('Switching server…'), findsNothing);
    expect(find.textContaining('data…'), findsNothing);

    expect(find.text('Checking the saved projects…'), findsOneWidget);

    gate.complete(report());
    await tester.pumpAndSettle();
    expect(find.text('URGENT: 1 advisory in 1 project'), findsOneWidget);
  });

  testWidgets('a failed check reports the error without losing the list',
      (tester) async {
    var checked = 0;
    await showApp(tester, initialReport: report(), check: () async {
      checked++;
      if (checked == 2) throw 'composer is not installed';
      return report();
    });

    await tester.tap(find.byTooltip('Refresh sites, server status and checks'));
    await tester.pumpAndSettle();

    expect(
        find.textContaining('Version check failed: composer is not installed'),
        findsOneWidget);
    expect(find.text('URGENT: 1 advisory in 1 project'), findsOneWidget);
    expect(tooltipContaining('CVE-2026-133745'), findsOneWidget);
  });

  testWidgets('project refresh checks only that project and its servers',
      (tester) async {
    final checkedSites = <List<Site>>[];
    var healthChecks = 0;
    final refreshSite = Site(
      name: '4E Ecuador',
      repoPath: '~/repos/4e-website',
      githubRepo: 'https://github.com/elkuku/4e-website',
      targets: [
        SiteTarget(
          name: 'prod',
          server: plesk.name,
          subdomain: '4e',
          deployRemote: 'prod',
        ),
      ],
    );

    VersionReport reportFor(List<Site> sites) {
      final names = sites
          .map(
              (site) => site.displayName.isEmpty ? site.name : site.displayName)
          .toSet();
      final base = report();
      return VersionReport(
        generatedAt: base.generatedAt,
        server: base.server,
        projects: base.projects.where((p) => names.contains(p.name)).toList(),
      );
    }

    await showApp(
      tester,
      sites: [refreshSite, secondSite],
      checkVersions: (sites, server, {onProjectChecked}) async {
        checkedSites.add(List.of(sites));
        return reportFor(sites);
      },
      fetchServerHealth: (server) async {
        healthChecks++;
        return sampleHealth();
      },
    );

    expect(find.byTooltip('Refresh project'), findsNWidgets(2));
    final healthBefore = healthChecks;
    final checksBefore = checkedSites.length;

    await tester.tap(find.byTooltip('Refresh project').first);
    await tester.pumpAndSettle();

    expect(checkedSites.length, checksBefore + 1);
    expect(checkedSites.last, hasLength(1));
    expect(checkedSites.last.single.name, refreshSite.name);
    expect(healthChecks, healthBefore + 1);
    expect(find.text('KGPSDiary'), findsOneWidget);
  });
}
