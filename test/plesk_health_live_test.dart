// Opt-in integration check for the real Plesk host. It runs the installed read-only script
// through the app's own ServerApi; no GUI automation and no write command is involved.
//
//   KUKU_PLESK_SSH=root@example.com \
//   KUKU_PLESK_HEALTH=/path/to/KMyServer/bin/plesk-health \
//   flutter test test/plesk_health_live_test.dart
//
// The test is skipped unless KUKU_PLESK_SSH is set. The SSH key/agent or ksshaskpass supplies
// credentials; nothing is stored or printed here.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuku_project_checker/support/server.dart';
import 'package:kuku_project_checker/support/server_api.dart';

void main() {
  final target = Platform.environment['KUKU_PLESK_SSH'];
  final script = Platform.environment['KUKU_PLESK_HEALTH'];

  test(
    'the app reads a live Plesk report',
    skip: target == null ? 'set KUKU_PLESK_SSH to check a real host' : null,
    () async {
      final api = ServerApi(pleskHealth: script);
      final server = Server(
        name: 'Plesk',
        remote: 'elkuku.dev',
        healthKind: ServerHealthKind.plesk,
        healthSshHost: target!,
        baseUrl: 'https://example.com',
      );

      final report = await api.health(server);

      expect(report.schema, 1);
      expect(report.isPlesk, isTrue);
      expect(report.generatedAt, isNotNull);
      expect(report.host, isNotEmpty);
      expect(report.sites, isNotEmpty);
      expect(report.problems, greaterThanOrEqualTo(0));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
