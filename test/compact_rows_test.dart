import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kmy_projects/support/server_health.dart';
import 'package:kmy_projects/support/site_info.dart';
import 'package:kmy_projects/support/version_check.dart';
import 'package:kmy_projects/widgets/site_card.dart';

void main() {
  testWidgets('project row keeps a compact header', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 400,
                child: SiteCard(
                  site: SiteInfo(url: 'https://shop.example.com', name: 'Shop'),
                ),
              ),
            ],
          ),
        ),
      ),
    ));

    expect(find.text('Shop'), findsOneWidget);
    expect(find.text('https://shop.example.com'), findsNothing);
    expect(tester.getSize(find.byType(Card)).height, lessThan(70));
    final toggle = tester.widget<IconButton>(find.ancestor(
      of: find.byTooltip('Show details'),
      matching: find.byType(IconButton),
    ));
    expect(toggle.constraints?.minHeight, 28);
  });

  testWidgets('project badges are icons until the row is expanded',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 400,
                child: SiteCard(
                  site: SiteInfo(
                    url: 'https://shop.example.com',
                    name: 'Shop',
                    versionCheck: const ProjectVersion(
                      name: 'Shop',
                      repoPath: '/home/elkuku/repos/shop',
                      status: ProjectVersionStatus.noComposer,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ));

    expect(find.text('No composer.lock'), findsNothing);
    expect(find.byTooltip('No composer.lock'), findsOneWidget);
    final collapsed = tester.widget<InfoBadge>(
      find.ancestor(
        of: find.byIcon(Icons.folder_off_outlined),
        matching: find.byType(InfoBadge),
      ),
    );
    expect(collapsed.iconOnly, isTrue);
    expect(tester.getSize(find.byType(Card)).height, lessThan(80));

    await tester.tap(find.byTooltip('Show details'));
    await tester.pumpAndSettle();
    expect(find.text('No composer.lock'), findsOneWidget);
    expect(find.byTooltip('No composer.lock'), findsNothing);
    final expanded = tester.widget<InfoBadge>(
      find.ancestor(
        of: find.text('No composer.lock'),
        matching: find.byType(InfoBadge),
      ),
    );
    expect(expanded.iconOnly, isFalse);
  });

  testWidgets('all collapsed icons stay on one row', (tester) async {
    const health = SiteHealth(
      name: 'shop',
      domain: 'shop.example.com',
      http: 200,
      certificateDays: null,
      issuer: '',
      release: '',
      revision: '',
      deploy: DeployHealth(state: 'ok', when: ''),
      critical24h: 1,
      lastCritical: 'Cache miss',
      problems: [],
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 420,
            child: SiteCard(
              site: SiteInfo(
                url: 'https://shop.example.com',
                name: 'Shop',
                versionCheck: const ProjectVersion(
                  name: 'Shop',
                  repoPath: '/home/elkuku/repos/shop',
                  symfony: '8.0.0',
                  advisories: [
                    SecurityAdvisory(
                        package: 'symfony/http-kernel', id: 'CVE-1'),
                  ],
                  outdated: [
                    OutdatedPackage(
                        name: 'symfony/http-kernel',
                        version: '8.0.0',
                        latest: '8.1.12',
                        direct: true),
                    OutdatedPackage(
                        name: 'twig/twig',
                        version: '3',
                        latest: '4',
                        direct: true),
                  ],
                ),
              ),
              serverHealths: const [
                SiteServerHealth(server: 'Test VM', health: health),
              ],
            ),
          ),
        ),
      ),
    ));

    final badges = find.byType(InfoBadge);
    expect(badges, findsNWidgets(6));
    final top = tester.getTopLeft(badges.first).dy;
    for (var i = 0; i < 6; i++) {
      expect(tester.getTopLeft(badges.at(i)).dy, closeTo(top, 0.5));
    }
    expect(tester.getSize(find.byType(Card)).height, lessThan(90));
  });

  testWidgets('the CRITICAL badge opens the full message', (tester) async {
    const message = 'Uncaught PHP Exception Doctrine\\DBAL\\Exception\\'
        'TableNotFoundException: "relation \\"user\\" does not exist" at Driver.php line 51';
    const health = SiteHealth(
      name: 'shop',
      domain: 'shop.example.com',
      http: 500,
      certificateDays: null,
      issuer: '',
      release: '',
      revision: '',
      deploy: DeployHealth(state: 'ok', when: ''),
      critical24h: 3,
      lastCritical: message,
      problems: [],
    );

    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: ServerSiteStatus(health: health)),
    ));

    await tester.tap(find.text('3 CRITICAL'));
    await tester.pumpAndSettle();

    expect(find.text('shop.example.com: 3 CRITICAL errors in 24 h'),
        findsOneWidget);
    expect(find.text(message), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Copy'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Close'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('the CRITICAL dialog lists every reported error', (tester) async {
    const health = SiteHealth(
      name: 'shop',
      domain: 'shop.example.com',
      http: 200,
      certificateDays: null,
      issuer: '',
      release: '',
      revision: '',
      deploy: DeployHealth(state: 'ok', when: ''),
      critical24h: 25,
      lastCritical: 'second',
      criticals: [
        CriticalEntry(time: '2026-12-12T10:00:01', text: 'second'),
        CriticalEntry(time: '2026-12-12T09:00:00', text: 'first'),
      ],
      problems: [],
    );

    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: ServerSiteStatus(health: health)),
    ));
    await tester.tap(find.text('25 CRITICAL'));
    await tester.pumpAndSettle();

    expect(find.text('The newest 2 of 25, newest first.'), findsOneWidget);
    expect(find.text('2026-12-12 10:00:01'), findsOneWidget);
    expect(find.text('second'), findsOneWidget);
    expect(find.text('first'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Copy all'), findsOneWidget);
  });

  testWidgets('with a log the CRITICAL badge opens it at CRITICAL',
      (tester) async {
    Set<String>? opened;
    const health = SiteHealth(
      name: 'shop',
      domain: 'shop.example.com',
      http: 200,
      certificateDays: null,
      issuer: '',
      release: '',
      revision: '',
      deploy: DeployHealth(state: 'ok', when: ''),
      critical24h: 2,
      lastCritical: 'boom',
      problems: [],
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ServerSiteStatus(
            health: health, openLog: (levels) => opened = levels),
      ),
    ));
    await tester.tap(find.text('2 CRITICAL'));
    await tester.pumpAndSettle();

    expect(opened, {'EMERGENCY', 'ALERT', 'CRITICAL'});
    expect(find.byType(AlertDialog), findsNothing);
  });
}
