import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kmy_projects/support/server.dart';
import 'package:kmy_projects/support/server_api.dart';
import 'package:kmy_projects/support/server_health.dart';

Map<String, dynamic> _report({bool healthy = false}) => {
      'schema': 1,
      'generatedAt': '2026-11-26T09:00:00Z',
      'host': 'test-vm',
      'problems': healthy ? 0 : 5,
      'system': {
        'os': 'Debian 13.8, kernel 6.12',
        'kernel': '6.12',
        'uptime': ' 09:00:00 up  1:42,  1 user',
        'rebootRequired': false,
        'rebootPackages': [],
      },
      'services': [
        {
          'name': 'caddy',
          'state': healthy ? 'active' : 'inactive',
          'ok': healthy,
        },
        {'name': 'ssh', 'state': 'active', 'ok': true},
      ],
      'failedUnits': healthy ? [] : ['mail-setup.service'],
      'disk': [
        {
          'mount': '/',
          'size': '80G',
          'used': healthy ? '12G' : '70G',
          'available': healthy ? '68G' : '10G',
          'percent': healthy ? 15 : 88,
        },
      ],
      'memory': {'total': '2.0Gi', 'used': healthy ? '380Mi' : '1.4Gi'},
      'updates': {
        'pending': healthy ? 0 : 12,
        'lastUnattended': '2026-11-26 06:12',
      },
      'security': {
        'bannedNow': 0,
        'bannedTotal': 7,
        'listening': [22, 80, 443],
        'firewall': [22, 80, 443],
      },
      'backup': {
        'ok': healthy,
        'lastOk': healthy ? '2026-11-26 02:30' : '2026-11-24 02:30',
        'ageHours': healthy ? 7 : 54,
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
          'certificate': {
            'days': healthy ? 0 : null,
            'issuer': 'Caddy Local Authority'
          },
          'release': '20261125-1412',
          'revision': '33abb4d',
          'deploy': {
            'state': healthy ? 'ok' : 'failed',
            'when': '2026-11-25 14:12',
          },
          'critical24h': healthy ? 0 : 2,
          'lastCritical': healthy ? null : 'Database connection failed',
          if (!healthy)
            'criticals': [
              {
                'time': '2026-11-26T08:50:12',
                'text': 'Database connection failed'
              },
              {'time': '2026-11-26T08:47:03', 'text': 'Cache warmup failed'},
              {'time': '', 'text': ''},
            ],
          'problems': healthy ? [] : ['http 000', 'last deploy failed'],
        },
      ],
    };

Map<String, dynamic> _pleskReport() {
  final json = _report(healthy: true);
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

void main() {
  group('ServerHealth', () {
    test('reads the v1 report', () {
      final health = ServerHealth.fromJson(_report());

      expect(health.schema, 1);
      expect(health.generatedAt, DateTime.utc(2026, 11, 26, 9));
      expect(health.host, 'test-vm');
      expect(health.problems, 5);
      expect(health.services.length, 2);
      expect(health.services.first.ok, isFalse);
      expect(health.disk.single.percent, 88);
      expect(health.security.listening, [22, 80, 443]);
      expect(health.backup.ok, isFalse);
      expect(health.sites.single.deploy.failed, isTrue);
      expect(health.sites.single.certificateDays, isNull);
      expect(health.sites.single.lastCritical, 'Database connection failed');
      expect(health.sites.single.criticals.map((e) => e.text),
          ['Database connection failed', 'Cache warmup failed']);
      expect(health.sites.single.criticals.first.time, '2026-11-26T08:50:12');
    });

    test('reads a site\'s storage, and older reports without it', () {
      expect(ServerHealth.fromJson(_report()).sites.single.storage, isNull);
      final json = _report();
      json['sites'][0]['storage'] = {
        'totalBytes': 2147483648,
        'releasesBytes': 1887436800,
        'currentReleaseBytes': 377487360,
        'sharedBytes': 20971520,
        'repoBytes': 8388608,
        'releaseCount': 5,
        'keepReleases': 3,
        'databaseBytes': null,
      };
      final storage = ServerHealth.fromJson(json).sites.single.storage!;
      expect(storage.totalBytes, 2147483648);
      expect(storage.releaseCount, 5);
      expect(storage.keepReleases, 3);
      expect(storage.databaseBytes, isNull);
      expect(storage.extraReleases, isTrue);
    });

    test('reads fail2ban details, and older reports without them', () {
      final json = _report();
      json['security']['fail2ban'] = {
        'version': '1.1.0',
        'jails': [
          {
            'name': 'sshd',
            'currentlyFailed': 1,
            'totalFailed': 46,
            'bannedNow': 1,
            'bannedTotal': 3,
            'bantime': -1,
            'findtime': null,
            'maxretry': 5,
            'banned': ['203.0.113.7'],
          },
        ],
        'events': [
          {
            'time': '2026-12-11 13:01:26',
            'jail': 'sshd',
            'action': 'Unban',
            'ip': '203.0.113.7'
          },
          {
            'time': '2026-12-11 13:34:45',
            'jail': 'sshd',
            'action': 'Restore Ban',
            'ip': '203.0.113.7'
          },
        ],
      };
      final f2b = ServerHealth.fromJson(json).security.fail2ban!;

      expect(f2b.version, '1.1.0');
      expect(f2b.jails.single.bantime, -1);
      expect(f2b.jails.single.findtime, isNull);
      expect(f2b.jails.single.banned, ['203.0.113.7']);
      expect(f2b.events.first.isBan, isFalse);
      expect(f2b.events.last.isBan, isTrue);
      expect(ServerHealth.fromJson(_report()).security.fail2ban, isNull);
      expect(ServerHealth.fromJson(_report()).security.attacks, isNull);
    });

    test('reads the attack summary', () {
      final json = _report();
      json['security']['attacks'] = {
        'since': '2026-12-10T14:42:50Z',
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
            'count': 308,
            'last': '2026-12-11T14:42:48',
            'methods': ['password', 'publickey'],
            'newIp': false,
          },
          {'user': 'deploy', 'ip': '192.0.2.99', 'newIp': true},
        ],
        'webErrors': 1449,
        'webProbes': 1120,
        'sites': [
          {'site': 'elkuku', 'errors': 443, 'probes': 327},
        ],
        'topPaths': [
          {'path': '/.env', 'count': 46},
        ],
        'webTopSources': [],
      };
      final attacks = ServerHealth.fromJson(json).security.attacks!;

      expect(attacks.sshFailed, 2057);
      expect(attacks.sshTopSources.single.value, '203.0.113.7');
      expect(attacks.logins.first.methods, ['password', 'publickey']);
      expect(attacks.logins.last.count, 1);
      expect(attacks.newIpLogins.single.ip, '192.0.2.99');
      expect(attacks.sites.single.probes, 327);
      expect(attacks.topPaths.single.count, 46);
      expect(attacks.webTopSources, isEmpty);
      // An empty object (no data) is treated like an old report.
      json['security']['attacks'] = <String, dynamic>{};
      expect(ServerHealth.fromJson(json).security.attacks, isNull);
    });

    test('reads human sizes and the memory percent', () {
      expect(parseSize('921Mi'), 921 * 1024 * 1024);
      expect(parseSize('3.8Gi'), closeTo(3.8 * 1024 * 1024 * 1024, 1));
      expect(parseSize('118G'), 118 * 1024 * 1024 * 1024);
      expect(parseSize('512K'), 512 * 1024);
      expect(parseSize('0B'), 0);
      expect(parseSize('12'), 12);
      expect(parseSize(''), isNull);
      expect(parseSize('lots'), isNull);

      expect(const MemoryHealth(total: '3.8Gi', used: '921Mi').percent, 24);
      expect(const MemoryHealth(total: '2.0Gi', used: '1.9Gi').percent, 95);
      expect(const MemoryHealth(total: '', used: '921Mi').percent, isNull);
      expect(const MemoryHealth(total: '0B', used: '0B').percent, isNull);
    });

    test('flattens warnings for the status page', () {
      final warnings = ServerHealth.fromJson(_report()).warnings;

      expect(warnings, contains('Failed unit: mail-setup.service'));
      expect(warnings, contains('caddy is inactive'));
      expect(warnings, contains('/ is 88% full'));
      expect(warnings, contains('Backup stale since 2026-11-24 02:30'));
      expect(warnings, contains('Last mail failed'));
      expect(warnings, contains('starter.localhost: http 000'));
      expect(warnings, contains('starter.localhost: last deploy failed'));
    });

    test('a healthy report has no warnings', () {
      final health = ServerHealth.fromJson(_report(healthy: true));

      expect(health.problems, 0);
      expect(health.warnings, isEmpty);
      expect(health.sites.single.problems, isEmpty);
      expect(health.sites.single.deploy.failed, isFalse);
    });

    test('reads a Plesk report without inventing unsupported warnings', () {
      final health = ServerHealth.fromJson(_pleskReport());

      expect(health.isPlesk, isTrue);
      expect(health.pleskVersion, contains('18.0.82.5'));
      expect(health.panelErrors, ['ERR [panel] Failed login attempt']);
      expect(health.security.supported, isFalse);
      expect(health.backup.supported, isFalse);
      expect(health.mail.supported, isFalse);
      expect(health.warnings, isEmpty);
    });

    test('refuses an unknown schema', () {
      final json = _report();
      json['schema'] = 2;
      expect(() => ServerHealth.fromJson(json), throwsFormatException);
    });
  });

  group('ServerApi', () {
    const vm = Server(
        name: 'Test VM', remote: 'vm', sshHost: 'localhost', sshPort: 2222);
    const plesk = Server(
      name: 'Plesk',
      remote: 'elkuku.dev',
      healthKind: ServerHealthKind.plesk,
      healthSshHost: 'root@plesk.example.com',
    );

    test('runs the installed script as root with the server\'s SSH port',
        () async {
      final calls = <String>[];
      final api = ServerApi(
        run: (executable, arguments, onOutput, {workingDirectory}) async {
          calls.add('$executable ${arguments.join(' ')}');
          // ssh notices on stderr are merged with stdout by runCommand.
          onOutput('Warning: no PTY');
          onOutput(jsonEncode(_report(healthy: true)));
          return 0;
        },
      );

      final health = await api.health(vm);

      expect(calls,
          ['ssh -p 2222 root@localhost /usr/local/sbin/server-health --json']);
      expect(health.host, 'test-vm');
      expect(health.warnings, isEmpty);
    });

    test('reports a failed command and missing JSON', () async {
      final failing = ServerApi(
        run: (_, __, onOutput, {workingDirectory}) async {
          onOutput('Permission denied');
          return 255;
        },
      );
      expect(
        () => failing.health(vm),
        throwsA(isA<Exception>().having(
            (error) => error.toString(), 'message', contains('exit 255'))),
      );

      final noJson = ServerApi(
        run: (_, __, onOutput, {workingDirectory}) async {
          onOutput('Permission denied');
          return 0;
        },
      );
      expect(() => noJson.health(vm), throwsFormatException);
    });

    test('runs the workstation Plesk script with only the SSH target',
        () async {
      final calls = <String>[];
      final api = ServerApi(
        pleskHealth: '/opt/bin/plesk-health',
        run: (executable, arguments, onOutput, {workingDirectory}) async {
          calls.add('$executable ${arguments.join(' ')}');
          onOutput(jsonEncode(_pleskReport()));
          return 0;
        },
      );

      final health = await api.health(plesk);

      expect(calls, ['/opt/bin/plesk-health --json root@plesk.example.com']);
      expect(health.isPlesk, isTrue);
      expect(health.panelErrors, isNotEmpty);
    });

    test('rejects Plesk without a health SSH target', () async {
      final api = ServerApi(
        run: (_, __, ___, {workingDirectory}) async => 0,
      );
      expect(
        () => api.health(const Server(
            name: 'Plesk',
            remote: 'elkuku.dev',
            healthKind: ServerHealthKind.plesk)),
        throwsArgumentError,
      );
    });

    test('rejects a server without SSH', () async {
      final api = ServerApi(
        run: (_, __, ___, {workingDirectory}) async => 0,
      );
      expect(
          () => api.health(const Server(name: 'Plesk', remote: 'elkuku.dev')),
          throwsArgumentError);
    });
  });
}
