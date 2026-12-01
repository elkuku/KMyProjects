import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kmy_projects/support/server_health.dart';
import 'package:kmy_projects/support/site.dart';
import 'package:kmy_projects/support/site_info.dart';

void main() {
  group('Site.normalizeProjectId', () {
    test('accepts exactly owner/repo', () {
      expect(Site.normalizeProjectId('elkuku/shop'), 'elkuku/shop');
      expect(Site.normalizeProjectId('  elkuku/shop  '), 'elkuku/shop');
      expect(Site.normalizeProjectId('Elkuku/Shop'), 'Elkuku/Shop');
      expect(Site.normalizeProjectId('a-b-c/e.f-g_h'), 'a-b-c/e.f-g_h');
    });

    test('rejects empty, missing, malformed, extra-segment, .git', () {
      for (final bad in <String?>[
        null,
        '',
        '   ',
        'elkuku',
        '/shop',
        'elkuku/',
        'elkuku//shop',
        'elkuku/shop/extra',
        'https://github.com/elkuku/shop',
        'github.com/elkuku/shop',
        'elkuku shop',
        'elkuku/sh op',
        'elkuku/shop.git',
        'elkuku/.git',
        'elkuku/.',
        'elkuku/..',
        'owner repo',
        'nope\nowner/repo',
      ]) {
        expect(Site.normalizeProjectId(bad), isNull,
            reason: 'should reject: $bad');
      }
    });

    test('projectIdError', () {
      expect(Site.projectIdError('elkuku/shop'), isNull);
      expect(Site.projectIdError(''), 'Use owner/repo');
      expect(Site.projectIdError('shop'), 'Use owner/repo');
      expect(Site.projectIdError('a/b/c'), 'Use owner/repo');
    });
  });

  group('Site.sameProjectId', () {
    test('matches only identical non-empty owner/repo, case-insensitive', () {
      expect(Site.sameProjectId('elkuku/shop', 'elkuku/shop'), isTrue);
      expect(Site.sameProjectId('Elkuku/Shop', 'elkuku/shop'), isTrue);
      expect(Site.sameProjectId('elkuku/shop', ' elkuku/shop '), isTrue);
    });

    test('no name/domain/repo-name guessing; empty never matches', () {
      expect(Site.sameProjectId('elkuku/shop', 'shop'), isFalse);
      expect(Site.sameProjectId('shop', 'elkuku/shop'), isFalse);
      expect(Site.sameProjectId('elkuku/shop', 'shop.example.com'), isFalse);
      expect(Site.sameProjectId('elkuku/shop', 'Shop'), isFalse);
      expect(Site.sameProjectId('elkuku/shop', 'elkuku/other'), isFalse);
      expect(Site.sameProjectId('elkuku/shop', 'other/shop'), isFalse);
      expect(Site.sameProjectId('', ''), isFalse);
      expect(Site.sameProjectId('elkuku/shop', ''), isFalse);
      expect(Site.sameProjectId('', 'elkuku/shop'), isFalse);
      expect(Site.sameProjectId(null, null), isFalse);
      expect(Site.sameProjectId(null, 'elkuku/shop'), isFalse);
    });
  });

  group('Site.projectId', () {
    late Directory tmp;

    setUp(() => tmp = Directory.systemTemp.createTempSync('kmy-pid'));
    tearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    Site site({String repoPath = '', String githubRepo = ''}) => Site(
          name: 'Shop',
          repoPath: repoPath,
          githubRepo: githubRepo,
          targets: const [SiteTarget(name: 'x', subdomain: 'shop')],
        );

    test('falls back to GitHub owner/repo', () {
      expect(
        site(githubRepo: 'https://github.com/elkuku/shop').projectId,
        'elkuku/shop',
      );
      expect(site(githubRepo: 'https://github.com/elkuku/shop.git').projectId,
          'elkuku/shop');
      expect(site().projectId, '');
    });

    test('committed project_id file is preferred and validated', () {
      File('${tmp.path}/project_id').writeAsStringSync('elkuku/shop\n');
      expect(
        site(repoPath: tmp.path, githubRepo: 'https://github.com/other/x')
            .projectId,
        'elkuku/shop',
      );
    });

    test('empty or invalid project_id file rejects, then falls back to GitHub',
        () {
      final repo = 'https://github.com/elkuku/shop';
      File('${tmp.path}/project_id').writeAsStringSync('   ');
      expect(site(repoPath: tmp.path, githubRepo: repo).projectId,
          'elkuku/shop'); // empty rejected; GitHub fallback
      File('${tmp.path}/project_id').writeAsStringSync('not-a-project-id');
      expect(site(repoPath: tmp.path, githubRepo: repo).projectId,
          'elkuku/shop'); // invalid rejected; GitHub fallback
      File('${tmp.path}/project_id').writeAsStringSync('a/b/c');
      expect(site(repoPath: tmp.path, githubRepo: repo).projectId,
          'elkuku/shop'); // extra segment rejected
      File('${tmp.path}/project_id').writeAsStringSync('   ');
      expect(site(repoPath: tmp.path).projectId, ''); // rejected, nothing to guess
    });

    test('missing project_id file does not guess from name/domain', () {
      expect(site(repoPath: tmp.path).projectId, '');
    });
  });

  group('SiteTarget project_id', () {
    test('round trips project_id', () {
      const target = SiteTarget(
        name: 'x',
        server: 'VM',
        subdomain: 'shop',
        projectId: 'elkuku/shop',
      );
      final json = target.toJson();
      expect(json['project_id'], 'elkuku/shop');
      expect(SiteTarget.fromJson(json), target);
    });

    test('reads snake_case project_id and rejects invalid', () {
      expect(
        SiteTarget.fromJson(
                {'name': 'x', 'server': 's', 'project_id': 'elkuku/shop'})
            .projectId,
        'elkuku/shop',
      );
      expect(
        SiteTarget.fromJson({'name': 'x', 'server': 's', 'project_id': 'x'})
            .projectId,
        '',
      );
      expect(
        SiteTarget.fromJson({'name': 'x', 'server': 's'}).projectId,
        '',
      );
      // invalid project id rejected, not guessed from name/domain
      expect(
        SiteTarget.fromJson({
          'name': 'shop',
          'server': 's',
          'subdomain': 'shop',
          'project_id': 'shop.example.com',
        }).projectId,
        '',
      );
    });

    test('empty project_id not serialized', () {
      expect(const SiteTarget(name: 'x').toJson().containsKey('project_id'),
          isFalse);
    });
  });

  group('SiteHealth project_id', () {
    Map<String, dynamic> base() => {
          'name': 'shop',
          'domain': 'shop.example.com',
          'http': 200,
          'deploy': {'state': 'ok', 'when': ''},
        };

    test('parses snake_case project_id, rejects empty/invalid', () {
      expect(SiteHealth.fromJson(base()).projectId, isNull);
      expect(SiteHealth.fromJson(base()).projectId, isNull);
      expect(
        SiteHealth.fromJson({...base(), 'project_id': 'elkuku/shop'})
            .projectId,
        'elkuku/shop',
      );
      expect(
        SiteHealth.fromJson({...base(), 'project_id': '  elkuku/shop  '})
            .projectId,
        'elkuku/shop',
      );
      for (final bad in ['', '   ', 'shop', 'elkuku/shop/x', 'shop.example.com']) {
        expect(SiteHealth.fromJson({...base(), 'project_id': bad}).projectId,
            isNull,
            reason: 'should reject: $bad');
      }
      // never guessed from name/domain
      expect(SiteHealth.fromJson(base()).projectId, isNull);
    });
  });

  group('SiteInfo.targetFor duplicate rejection', () {
    SiteInfo info(List<SiteTarget> targets) => SiteInfo(
          url: 'https://shop.example.com',
          name: 'Shop',
          targets: targets,
        );

    test('single target on a server returns it', () {
      final t = info(const [SiteTarget(name: 'a', server: 'VM')]).targetFor('VM');
      expect(t, isNotNull);
      expect(t!.name, 'a');
    });

    test('no target on server returns null', () {
      expect(info(const [SiteTarget(name: 'a', server: 'VM')]).targetFor('X'),
          isNull);
    });

    test('duplicate targets on one server rejected (null), not first', () {
      expect(
        info(const [
          SiteTarget(name: 'a', server: 'VM', projectId: 'elkuku/shop'),
          SiteTarget(name: 'b', server: 'VM', projectId: 'elkuku/shop'),
        ]).targetFor('VM'),
        isNull,
      );
    });
  });
}

