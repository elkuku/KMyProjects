import 'dart:convert';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kmy_projects/main.dart';
import 'package:kmy_projects/screens/monitoring_screen.dart';
import 'package:kmy_projects/support/app_services.dart';
import 'package:kmy_projects/support/server.dart';
import 'package:kmy_projects/support/server_api.dart';
import 'package:kmy_projects/support/server_health.dart';
import 'package:kmy_projects/support/server_metrics.dart';
import 'package:kmy_projects/support/settings.dart';
import 'package:kmy_projects/support/site.dart';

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

const t0 = 1797000000;

/// What `server-metrics --json 24h` prints (shape from KMyServer's test).
Map<String, dynamic> metricsJson({String range = '24h', bool down = false}) => {
      'schema': 1,
      'generatedAt': '2026-12-11T17:20:00Z',
      'host': 'test-vm',
      'range': range,
      'since': t0 - 86400,
      'step': range == '24h' ? 600 : 3600,
      'collectors': {'sysstat': true, 'vnstat': true, 'probes': true},
      'system': {
        'cpus': 2,
        'points': [
          for (var i = 0; i < 6; i++)
            {
              't': t0 + i * 600,
              'cpuUser': 2.5 + i,
              'cpuSystem': 1.0,
              'cpuIowait': 0.1,
              'load1': 0.2,
              'load5': 0.15,
              'load15': 0.1,
              'memUsedPct': 24.0 + i,
              'diskReadKBs': 1.5,
              'diskWriteKBs': 40.0,
              'netRxKBs': 3.0,
              'netTxKBs': 12.0,
              'fs': {'/': 21.05},
            },
          // After a 2-hour gap (reboot): the line breaks.
          {
            't': t0 + 5 * 600 + 7200,
            'cpuUser': 1.0,
            'memUsedPct': 20.0,
            'fs': {'/': 21.1},
          },
        ],
      },
      'traffic': {
        'interfaces': ['ens6'],
        'hours': [
          {'t': t0, 'rx': 1048576, 'tx': 5242880},
          {'t': t0 + 3600, 'rx': 2097152, 'tx': 1048576},
        ],
        'days': [
          {'t': t0 - 86400, 'rx': 104857600, 'tx': 52428800},
          {'t': t0, 'rx': 3145728, 'tx': 6291456},
        ],
        'months': [
          {'t': t0 - 864000, 'rx': 1073741824, 'tx': 536870912},
        ],
      },
      'sites': [
        {
          'name': 'shop',
          'domain': 'shop.example',
          'checks': 2,
          'uptimePct': 100,
          'avgMs': 123,
          'last': {'t': t0 + 600, 'code': 200, 'ms': 120},
          'points': [
            {'t': t0, 'ms': 126, 'failed': 0},
            {'t': t0 + 600, 'ms': 120, 'failed': 0},
          ],
        },
        {
          'name': 'blog',
          'domain': 'blog.example',
          'checks': 2,
          'uptimePct': down ? 0 : 50,
          'avgMs': down ? null : 300,
          'last': {'t': t0 + 600, 'code': 0, 'ms': 10001},
          'points': [
            {'t': t0, 'ms': down ? null : 300, 'failed': down ? 1 : 0},
            {'t': t0 + 600, 'ms': null, 'failed': 1},
          ],
        },
      ],
    };

class _NoSites extends Settings {
  @override
  Future<List<Site>> readSettings() async => [];
}

Future<List<String>> showMonitoring(WidgetTester tester,
    {List<Server> servers = const [vm],
    String active = 'Test VM',
    Future<ServerMetrics> Function(Server, MetricsRange)? fetch}) async {
  final calls = <String>[];
  tester.view.physicalSize = const Size(1400, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MyApp(
    preferences: TestPreferences(servers: servers, active: active),
    services: AppServices(
      settings: _NoSites(),
      openInTargets: const [],
      fetchServerHealth: (_) async =>
          ServerHealth.fromJson({'schema': 1, 'host': 'test-vm'}),
      fetchServerMetrics: (server, range) {
        calls.add('${server.name} ${range.arg}');
        return fetch?.call(server, range) ??
            Future.value(ServerMetrics.fromJson(metricsJson(range: range.arg)));
      },
    ),
  ));
  await tester.pumpAndSettle();
  await showView(tester, MainView.monitoring);
  return calls;
}

void main() {
  group('server metrics', () {
    test('reads the server-metrics JSON', () {
      final metrics = ServerMetrics.fromJson(metricsJson());
      expect(metrics.range, '24h');
      expect(metrics.step, const Duration(minutes: 10));
      expect(metrics.cpus, 2);
      expect(metrics.collectors.probes, isTrue);
      expect(metrics.points, hasLength(7));
      expect(metrics.points.first.cpuBusy, closeTo(3.6, 0.001));
      expect(metrics.points.first.time,
          DateTime.fromMillisecondsSinceEpoch(t0 * 1000, isUtc: true));
      expect(metrics.points.last.diskReadKBs, isNull);
      expect(metrics.mounts, ['/']);
      expect(metrics.traffic.interfaces, ['ens6']);
      expect(metrics.traffic.months.single.rx, 1073741824);
      final blog = metrics.sites[1];
      expect(blog.last!.up, isFalse);
      expect(blog.failed, 1);
      expect(blog.points.last.ms, isNull);
    });

    test('tolerates missing parts', () {
      final metrics = ServerMetrics.fromJson({'schema': 1});
      expect(metrics.points, isEmpty);
      expect(metrics.sites, isEmpty);
      expect(metrics.collectors.sysstat, isFalse);
      expect(metrics.mounts, isEmpty);
    });

    test('formats bytes and rates', () {
      expect(formatBytes(512), '512 B');
      expect(formatBytes(1536), '1.50 KB');
      expect(formatBytes(1073741824), '1.00 GB');
      expect(formatBytes(150 * 1024 * 1024), '150 MB');
      expect(formatRate(12.34), '12.3 kB/s');
      expect(formatRate(2048), '2.0 MB/s');
    });

    test('a gap of more than two steps breaks the line', () {
      final metrics = ServerMetrics.fromJson(metricsJson());
      final spots = seriesSpots(metrics.points, (p) => p.cpuUser, metrics.step);
      expect(spots, hasLength(8));
      expect(spots[6].isNull(), isTrue);
      expect(seriesSpots(metrics.points, (p) => p.diskReadKBs, metrics.step),
          hasLength(6));
    });

    test('runs the installed script with the fixed range', () async {
      final calls = <String>[];
      final api = ServerApi(
        run: (executable, arguments, onOutput, {workingDirectory}) async {
          calls.add('$executable ${arguments.join(' ')}');
          onOutput('Warning: no PTY');
          onOutput(jsonEncode(metricsJson(range: '7d')));
          return 0;
        },
      );

      final metrics = await api.metrics(vm, MetricsRange.week);

      expect(calls, [
        'ssh -p 2222 root@localhost /usr/local/sbin/server-metrics --json 7d'
      ]);
      expect(metrics.range, '7d');
      expect(() => api.metrics(plesk, MetricsRange.day), throwsArgumentError);
    });
  });

  group('monitoring view', () {
    testWidgets('shows charts, traffic and the sites of the selected server',
        (tester) async {
      final calls = await showMonitoring(tester);

      expect(calls, ['Test VM 24h']);
      expect(find.text('Monitoring · Test VM'), findsOneWidget);
      for (final title in [
        'CPU',
        'Memory',
        'Load',
        'Network',
        'Disk',
        'Sites'
      ]) {
        expect(find.text(title), findsOneWidget, reason: title);
      }
      // CPU, memory, load, network, disk I/O, disk fill, plus one sparkline per site.
      expect(find.byType(LineChart), findsNWidgets(8));
      expect(find.byType(BarChart), findsOneWidget);
      expect(find.text('2 cores'), findsOneWidget);
      expect(find.text('Today ↓ 3.00 MB ↑ 6.00 MB'), findsOneWidget);
      expect(find.text('This month ↓ 1.00 GB ↑ 512 MB'), findsOneWidget);
      expect(find.textContaining('/ 21% full'), findsOneWidget);

      expect(find.text('shop'), findsOneWidget);
      expect(
          find.descendant(
              of: find.byType(SiteMetricsRow), matching: find.text('100%')),
          findsOneWidget);
      expect(find.text('123 ms'), findsOneWidget);
      expect(find.text('50.00%'), findsOneWidget);
      expect(find.text('down'), findsOneWidget);
      expect(
          find.byTooltip(
              'Last check ${clockTime(DateTime.fromMillisecondsSinceEpoch((t0 + 600) * 1000, isUtc: true))}: HTTP no answer'),
          findsOneWidget);
    });

    testWidgets('the range buttons load 7 and 30 days', (tester) async {
      final calls = await showMonitoring(tester);

      await tester.tap(find.text('7 days'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('30 days'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Reload the monitoring data'));
      await tester.pumpAndSettle();

      expect(
          calls, ['Test VM 24h', 'Test VM 7d', 'Test VM 30d', 'Test VM 30d']);
      expect(find.text('Traffic per day'), findsOneWidget);
    });

    testWidgets('reloads every minute only while visible', (tester) async {
      final calls = await showMonitoring(tester);
      expect(find.textContaining('refreshes every minute'), findsOneWidget);

      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(calls, ['Test VM 24h', 'Test VM 24h']);

      // A hidden or minimized window skips the reload ...
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pump(const Duration(minutes: 2));
      await tester.pumpAndSettle();
      expect(calls, hasLength(2));

      // ... and reloads at once when it is shown again.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(calls, hasLength(3));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(calls, hasLength(3));

      // Another view removes the panel, and its timer with it.
      await showView(tester, MainView.projects);
      expect(find.text('Monitoring · Test VM'), findsNothing);
      await tester.pump(const Duration(minutes: 3));
      await tester.pumpAndSettle();
      expect(calls, hasLength(3));
    });

    testWidgets('a missing tool explains how to install it', (tester) async {
      await showMonitoring(tester,
          fetch: (_, __) => Future.error(Exception(
              'server-metrics failed (exit 127)\nbash: /usr/local/sbin/server-metrics: No such file or directory')));

      expect(find.text('server-metrics is not installed on this server'),
          findsOneWidget);
      expect(find.byType(LineChart), findsNothing);
    });

    testWidgets('without samples the cards say so', (tester) async {
      await showMonitoring(tester,
          fetch: (_, __) async => ServerMetrics.fromJson({
                'schema': 1,
                'collectors': {'sysstat': true},
              }));

      expect(find.text('No samples yet: sysstat records every 10 minutes.'),
          findsNWidgets(5));
      expect(find.text('No sites found in /etc/caddy/sites.'), findsOneWidget);
    });

    testWidgets('Plesk and no server show a message only', (tester) async {
      final calls =
          await showMonitoring(tester, servers: [plesk], active: 'Plesk');
      expect(find.text('Plesk has no monitoring'), findsOneWidget);
      expect(calls, isEmpty);

      await tester.pumpWidget(const SizedBox());
      await showMonitoring(tester, servers: [vm], active: '');
      expect(find.text('No server selected'), findsOneWidget);
    });
  });
}
