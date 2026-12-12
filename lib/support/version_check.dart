import 'dart:convert';
import 'dart:io';

import 'deployer.dart';
import 'local_versions.dart';
import 'repo_status.dart';
import 'server.dart';
import 'site.dart';

/// Runs the read-only version/security check on demand: one server over SSH and every local
/// project through its installed Composer. Nothing is installed or changed.
typedef CheckVersions = Future<VersionReport> Function(
    List<Site> sites, Server? server,
    {void Function(Site site, ProjectVersion project)? onProjectChecked});

class VersionReport {
  final DateTime? generatedAt;
  final ServerVersion? server;
  final String? serverError;
  final List<ProjectVersion> projects;

  const VersionReport({
    this.generatedAt,
    this.server,
    this.serverError,
    this.projects = const [],
  });

  int get urgentAdvisories =>
      projects.fold(0, (sum, project) => sum + project.advisories.length);

  int get urgentProjects =>
      projects.where((project) => project.advisories.isNotEmpty).length;

  int get urgentUpdates => server?.urgentUpdates ?? 0;

  int get urgentTotal => urgentAdvisories + urgentUpdates;

  bool get hasUrgent => urgentTotal > 0;

  int get outdatedAssetCount =>
      projects.fold(0, (sum, project) => sum + project.outdatedAssets.length);

  int get outdatedRecipeCount =>
      projects.fold(0, (sum, project) => sum + project.outdatedRecipes.length);
}

class ServerVersion {
  final String host;
  final String os;
  final String plesk;
  final String phpCli;
  final String phpFpm;

  /// The full `php -v` output (version, build date, engine, OPcache); empty from an older
  /// version-check.
  final String phpDetails;

  /// The installed PHP core packages with their exact build, e.g. php8.5-fpm
  /// 8.5.13-3+debsuryorg13.1+1; empty from an older version-check.
  final List<PackageUpdate> phpPackages;
  final List<PackageUpdate> updates;

  const ServerVersion({
    required this.host,
    this.os = '',
    this.plesk = '',
    this.phpCli = '',
    this.phpFpm = '',
    this.phpDetails = '',
    this.phpPackages = const [],
    this.updates = const [],
  });

  factory ServerVersion.fromJson(Map<String, dynamic> json) {
    final php = _map(json['php']);
    return ServerVersion(
      host: _string(json['host']),
      os: _string(json['os']),
      plesk: _string(json['plesk']),
      phpCli: _string(php['cli']),
      phpFpm: _string(php['fpm']),
      phpDetails: _string(php['details']),
      phpPackages: [
        for (final value in _list(php['packages']))
          PackageUpdate.fromJson(_map(value)),
      ],
      updates: [
        for (final value in _list(json['updates']?['candidates']))
          PackageUpdate.fromJson(_map(value)),
      ],
    );
  }

  int get pendingUpdates => updates.length;

  int get urgentUpdates => updates.where((update) => update.security).length;

  /// Whether apt lists updates for PHP packages (php8.5-fpm, …), i.e. work for Update PHP.
  bool get phpUpdatesAvailable =>
      updates.any((update) => RegExp(r'^php\d').hasMatch(update.name));

  /// "8.5.13" from "PHP 8.5.13 (cli) …", for a compact badge.
  String get phpVersion =>
      RegExp(r'(?<=PHP )\d+(?:\.\d+)*').firstMatch(phpCli)?.group(0) ?? phpCli;

  /// The tooltip text for the PHP rows: the full `php -v` and the installed package builds,
  /// one per line like the update candidates ("php8.5-fpm  8.5.13-3+debsuryorg13.1+1"), names
  /// padded so the builds line up in the monospace tooltip.
  String get phpTooltip => [
        if (phpDetails.isNotEmpty)
          phpDetails.trim()
        else if (phpCli.isNotEmpty)
          phpCli,
        if (phpPackages.isNotEmpty) ...[
          '',
          'Installed:',
          for (final package in phpPackages)
            '${package.name.padRight(_phpNameWidth)}  ${package.version}',
        ],
      ].join('\n');

  int get _phpNameWidth => phpPackages.fold(
      0,
      (width, package) =>
          package.name.length > width ? package.name.length : width);

  /// The Plesk version line, without the following OS line.
  String get pleskVersion => plesk.split('\n').first.trim();
}

class PackageUpdate {
  final String name;
  final String version;
  final String origin;
  final bool security;

  const PackageUpdate({
    required this.name,
    this.version = '',
    this.origin = '',
    this.security = false,
  });

  factory PackageUpdate.fromJson(Map<String, dynamic> json) => PackageUpdate(
        name: _string(json['name']),
        version: _string(json['version']),
        origin: _string(json['origin']),
        security: json['security'] == true,
      );
}

enum ProjectVersionStatus { composer, noComposer, error }

class ProjectVersion {
  final String name;
  final String repoPath;
  final ProjectVersionStatus status;
  final String? error;
  final String? phpConstraint;
  final String? symfony;
  final List<OutdatedPackage> outdated;
  final List<SecurityAdvisory> advisories;
  final List<OutdatedAsset> outdatedAssets;
  final List<OutdatedRecipe> outdatedRecipes;

  const ProjectVersion({
    required this.name,
    required this.repoPath,
    this.status = ProjectVersionStatus.composer,
    this.error,
    this.phpConstraint,
    this.symfony,
    this.outdated = const [],
    this.advisories = const [],
    this.outdatedAssets = const [],
    this.outdatedRecipes = const [],
  });

  bool get hasComposer => status == ProjectVersionStatus.composer;

  /// Whether there is any advisory or outdated package, asset or recipe to list.
  bool get hasUpdateLists =>
      advisories.isNotEmpty ||
      directOutdated.isNotEmpty ||
      outdatedAssets.isNotEmpty ||
      outdatedRecipes.isNotEmpty;

  /// The newest Symfony version Composer reports for this project, if it is outdated.
  /// This intentionally uses all Composer results: Symfony is often only a transitive
  /// dependency, but its newer version is still worth showing.
  String? get symfonyLatest => outdated
      .where((package) => package.name == 'symfony/http-kernel')
      .firstOrNull
      ?.latest;

  /// Only packages declared directly by the project. Transitive updates are noise
  /// here: the warning should tell you what you can actually bump in composer.json.
  List<OutdatedPackage> get directOutdated =>
      outdated.where((package) => package.direct).toList(growable: false);

  /// All advisories share the package names; CVE IDs are used when there is no CVE.
  List<String> get cves => advisories.map((advisory) => advisory.id).toList();
}

class OutdatedPackage {
  final String name;
  final String version;
  final String latest;
  final String status;
  final bool direct;

  const OutdatedPackage({
    required this.name,
    this.version = '',
    this.latest = '',
    this.status = '',
    this.direct = false,
  });

  factory OutdatedPackage.fromJson(Map<String, dynamic> json) =>
      OutdatedPackage(
        name: _string(json['name']),
        version: _version(json['version']),
        latest: _version(json['latest']),
        status: _string(json['latest-status']),
        direct: json['direct-dependency'] == true,
      );
}

/// One outdated JavaScript package from `importmap:outdated`.
class OutdatedAsset {
  final String name;
  final String current;
  final String latest;
  final String status;

  /// The registry's newest version when the project's `minimum_release_age`
  /// rule withholds it ("too new" to install); empty without such a rule.
  /// Then [latest] names the newest eligible version and `importmap:update`
  /// will not install the withheld one.
  final String withheld;

  const OutdatedAsset({
    required this.name,
    this.current = '',
    this.latest = '',
    this.status = '',
    this.withheld = '',
  });

  factory OutdatedAsset.fromJson(Map<String, dynamic> json) => OutdatedAsset(
        name: _string(json['name']),
        current: _version(json['current']),
        latest: _version(json['latest']),
        status: _string(json['latest-status']),
        // Only present when the project sets a minimum release age.
        withheld: _version(json['withheld']),
      );

  /// True when a newer version exists but is held back by the rule: too new.
  bool get isWithheld => withheld.isNotEmpty;

  /// The full line shown for this asset, e.g. `5.2.0 → 5.3.0` or, when the
  /// update is withheld, `5.3.0 → 6.0.1 (withheld: too new)`.
  String get changeLine => isWithheld
      ? '$current → $withheld (withheld: too new)'
      : '$current → $latest';
}

/// One outdated Symfony Flex recipe from `composer recipes --outdated`.
class OutdatedRecipe {
  final String package;

  /// `update available` or `recipe not installed`.
  final String status;

  const OutdatedRecipe({required this.package, this.status = 'outdated'});
}

class SecurityAdvisory {
  final String package;
  final String id;
  final String title;
  final String link;
  final String affectedVersions;
  final String? severity;

  const SecurityAdvisory({
    required this.package,
    required this.id,
    this.title = '',
    this.link = '',
    this.affectedVersions = '',
    this.severity,
  });

  factory SecurityAdvisory.fromJson(String package, Map<String, dynamic> json) {
    final cve = _string(json['cve']);
    return SecurityAdvisory(
      package: package,
      id: cve.isEmpty ? _string(json['advisoryId']) : cve,
      title: _string(json['title']),
      link: _string(json['link']),
      affectedVersions: _string(json['affectedVersions']),
      severity: json['severity'] is String ? json['severity'] : null,
    );
  }
}

/// Runs the fixed read-only commands. [run] is injectable for tests and screenshots.
class VersionCheckApi {
  final RunFunction run;

  /// The workstation-side script from KMyServer's `bin/version-check`, installed in ~/.local/bin.
  final String versionCheck;

  VersionCheckApi({RunFunction? run, String? versionCheck})
      : run = run ?? runCheckCommand,
        versionCheck = versionCheck ?? _defaultVersionCheck;

  static String get _defaultVersionCheck {
    final home = Platform.environment['HOME'];
    return home == null ? 'version-check' : '$home/.local/bin/version-check';
  }

  Future<VersionReport> checkAll(
    List<Site> sites,
    Server? server, {
    void Function(Site site, ProjectVersion project)? onProjectChecked,
  }) async {
    ServerVersion? checked;
    String? serverError;
    if (server != null && server.hasHealthCheck) {
      try {
        checked = await checkServer(server);
      } catch (error) {
        serverError = _errorText(error);
      }
    }

    // Projects are independent: they are checked in parallel and each one reports
    // as soon as its own result is ready, so a row spinner can disappear early.
    final projects = await Future.wait([
      for (final site in sites)
        checkProject(site).then((project) {
          onProjectChecked?.call(site, project);
          return project;
        }),
    ]);
    return VersionReport(
      generatedAt: DateTime.now(),
      server: checked,
      serverError: serverError,
      projects: projects,
    );
  }

  /// Runs the installed `version-check --json` for [server]. No free-form SSH command is built.
  Future<ServerVersion> checkServer(Server server) async {
    if (!server.hasHealthCheck) {
      throw ArgumentError.value(
          server.name, 'server', 'No health target is set');
    }

    final args = <String>['--json'];
    if (server.sshPort != null) args.addAll(['--port', '${server.sshPort}']);
    // KMyServer's health target is a bare host (the script connects as root); Plesk already has
    // its own user@host target and never inherits KMyServer actions.
    args.add(
        server.isPlesk ? server.healthSshHost : 'root@${server.healthTarget}');

    final output = <String>[];
    final exitCode = await run(versionCheck, args, output.add);
    if (exitCode != 0) {
      throw Exception(
          'version-check failed (exit $exitCode)\n${output.join('\n')}');
    }

    final json = _json(output);
    if (_int(json['schema']) != 1) {
      throw FormatException('Unknown version-check schema: ${json['schema']}');
    }
    return ServerVersion.fromJson(json);
  }

  /// Runs Composer's read-only outdated and audit checks in the project's Composer folder.
  Future<ProjectVersion> checkProject(Site site) async {
    final name = site.displayName.isEmpty ? site.name : site.displayName;
    final repo = site.repoPath;
    if (repo.isEmpty) {
      return ProjectVersion(
        name: name,
        repoPath: '',
        status: ProjectVersionStatus.noComposer,
        error: 'No local repository',
      );
    }

    final repoPath = RepoStatus.expandHome(repo);
    final folder = await LocalVersions.projectFolder(repoPath);
    final lock = File('$folder/composer.lock');
    if (!await lock.exists()) {
      return ProjectVersion(
        name: name,
        repoPath: repoPath,
        status: ProjectVersionStatus.noComposer,
        error: 'No composer.lock in this repository',
      );
    }

    String? phpConstraint;
    String? symfony;
    try {
      final manifest =
          jsonDecode(await File('$folder/composer.json').readAsString());
      phpConstraint = manifest['require']?['php'] is String
          ? manifest['require']['php'] as String
          : null;
      symfony = LocalVersions.symfonyFromLock(await lock.readAsString());
    } on FormatException {
      symfony = null;
    } on IOException {
      symfony = null;
    }

    final errors = <String>[];
    List<OutdatedPackage> outdated = const [];
    List<SecurityAdvisory> advisories = const [];
    List<OutdatedAsset> outdatedAssets = const [];
    List<OutdatedRecipe> outdatedRecipes = const [];

    try {
      final json = await _composer(folder, const [
        'outdated',
        '--locked',
        '--format=json',
      ]);
      outdated = [
        for (final value in _list(json['locked']))
          OutdatedPackage.fromJson(_map(value)),
      ];
    } catch (error) {
      errors.add('outdated: ${_errorText(error)}');
    }

    try {
      // Composer exits 1 when advisories exist; that is a result, not a failed check. A real
      // failure has no JSON object and is reported by _json().
      final json = await _composer(
          folder,
          const [
            'audit',
            '--locked',
            '--format=json',
            '--ignore-unreachable',
          ],
          allowVulnerabilityExit: true);
      advisories = [
        for (final entry in _map(json['advisories']).entries)
          for (final value in _list(entry.value))
            SecurityAdvisory.fromJson(entry.key, _map(value)),
      ];
    } catch (error) {
      errors.add('audit: ${_errorText(error)}');
    }

    if (await File('$folder/importmap.php').exists()) {
      try {
        outdatedAssets = await _outdatedAssets(folder);
      } catch (error) {
        errors.add('assets: ${_errorText(error)}');
      }
    }

    if (await _usesFlex(folder)) {
      try {
        outdatedRecipes = await _outdatedRecipes(folder);
      } catch (error) {
        errors.add('recipes: ${_errorText(error)}');
      }
    }

    return ProjectVersion(
      name: name,
      repoPath: repoPath,
      status: errors.isEmpty
          ? ProjectVersionStatus.composer
          : ProjectVersionStatus.error,
      error: errors.isEmpty ? null : errors.join('\n'),
      phpConstraint: phpConstraint,
      symfony: symfony,
      outdated: outdated,
      advisories: advisories,
      outdatedAssets: outdatedAssets,
      outdatedRecipes: outdatedRecipes,
    );
  }

  /// AssetMapper is only relevant when the project has an import map.
  Future<List<OutdatedAsset>> _outdatedAssets(String folder) async {
    final output = <String>[];
    final exitCode = await run(
      'php',
      ['bin/console', 'importmap:outdated', '--format=json'],
      output.add,
      workingDirectory: folder,
    );
    if (exitCode != 0 && exitCode != 1) {
      throw Exception(
          'importmap:outdated exited $exitCode\n${output.join('\n')}');
    }

    final array = _jsonArray(output);
    return [
      for (final value in array) OutdatedAsset.fromJson(_map(value)),
    ];
  }

  /// Symfony Flex recipes are only relevant when Flex is installed.
  Future<bool> _usesFlex(String folder) async {
    try {
      final manifest =
          jsonDecode(await File('$folder/composer.json').readAsString());
      final require = _map(manifest['require']);
      final dev = _map(manifest['require-dev']);
      return require['symfony/flex'] != null || dev['symfony/flex'] != null;
    } catch (_) {
      return false;
    }
  }

  Future<List<OutdatedRecipe>> _outdatedRecipes(String folder) async {
    final output = <String>[];
    final exitCode = await run(
      'composer',
      ['--no-interaction', '--no-ansi', 'recipes', '--outdated'],
      output.add,
      workingDirectory: folder,
    );
    if (exitCode != 0 && exitCode != 1) {
      throw Exception(
          'composer recipes exited $exitCode\n${output.join('\n')}');
    }

    final recipes = <OutdatedRecipe>[];
    final pattern = RegExp(r'^\s*\*\s+([^\s]+)(?:\s+\((.+)\))?\s*$');
    for (final line in output) {
      final match = pattern.firstMatch(line);
      if (match == null) continue;
      recipes.add(OutdatedRecipe(
        package: match.group(1)!,
        status: match.group(2) ?? 'outdated',
      ));
    }
    return recipes;
  }

  Future<Map<String, dynamic>> _composer(String folder, List<String> arguments,
      {bool allowVulnerabilityExit = false}) async {
    final output = <String>[];
    final exitCode = await run(
      'composer',
      ['--no-interaction', ...arguments],
      output.add,
      workingDirectory: folder,
    );
    if (exitCode != 0 && !(allowVulnerabilityExit && exitCode == 1)) {
      throw Exception('composer exited $exitCode\n${output.join('\n')}');
    }
    return _json(output);
  }

  /// ssh/Composer can write notices to stderr; [run] merges both streams. Use the object in
  /// the middle instead of requiring the first line to be `{`.
  Map<String, dynamic> _json(List<String> output) {
    final text = output.join('\n');
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end <= start) {
      throw FormatException('No JSON in check output', text);
    }
    final decoded = jsonDecode(text.substring(start, end + 1));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Check output was not an object');
    }
    return decoded;
  }

  /// Same as [_json], for a command that answers with an array.
  List<Object?> _jsonArray(List<String> output) {
    final text = output.join('\n');
    final start = text.indexOf('[');
    final end = text.lastIndexOf(']');
    if (start < 0 || end <= start) {
      throw FormatException('No JSON array in check output', text);
    }
    final decoded = jsonDecode(text.substring(start, end + 1));
    if (decoded is! List) {
      throw const FormatException('Check output was not an array');
    }
    return List<Object?>.from(decoded);
  }
}

Map<String, dynamic> _map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

List<Object?> _list(Object? value) =>
    value is List ? List<Object?>.from(value) : <Object?>[];

String _string(Object? value) => value is String ? value : '';

/// Composer prefixes tagged versions with "v"; the rest of the app shows plain numbers.
String _version(Object? value) => _string(value).replaceFirst(RegExp('^v'), '');

String _errorText(Object error) =>
    '$error'.replaceFirst(RegExp(r'^Exception: '), '');

int _int(Object? value, [int fallback = 0]) {
  if (value is num) return value.toInt();
  return int.tryParse(_string(value)) ?? fallback;
}
