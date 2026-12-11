import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'server.dart';

/// One environment of a project: local Symfony, Plesk prod, a KMyServer, a VM, …
/// The [server] is a [Server.name], or empty for an environment without a server entry.
/// New environments store only a [subdomain]; [url] is a legacy full address kept for
/// settings written before servers had a base URL.
class SiteTarget {
  static const autoDeploy = '';
  static const noDeploy = '-';

  final String name;
  final String server;

  /// The project's label on [server], e.g. `shop` for `https://shop.vm.example.com`.
  final String subdomain;

  /// Legacy full address from older settings; not written for new environments.
  final String url;

  final String deployRemote;

  /// The public stable `owner/repo` project id of the project on this environment
  /// (see [Site.projectId]); empty when it is unknown. Matching to a server site
  /// uses only this id, never name/domain/repo-name guessing.
  final String projectId;

  const SiteTarget({
    required this.name,
    this.server = '',
    this.subdomain = '',
    this.url = '',
    this.deployRemote = autoDeploy,
    this.projectId = '',
  });

  /// The full address, using the selected server's base URL for new environments.
  /// A subdomain without a server cannot be expanded, but is still worth showing.
  String urlFor(Server? server) =>
      subdomain.isEmpty ? url : server?.siteUrl(subdomain) ?? subdomain;

  /// The host of a legacy [url], or the subdomain of a new environment.
  String get domain =>
      url.isEmpty ? subdomain : (Uri.tryParse(url)?.host ?? '');

  static String? nameError(String text) =>
      text.trim().isEmpty ? 'Enter a name for this environment' : null;

  /// A DNS label: lowercase letters, digits and inner dashes.
  static String? subdomainError(String text) {
    text = text.trim();
    if (text.isEmpty) return 'Enter the subdomain';
    if (!RegExp(r'^[a-z0-9]([a-z0-9-]*[a-z0-9])?$').hasMatch(text)) {
      return 'Use lowercase letters, digits and dashes';
    }
    return null;
  }

  static String? urlError(String text) => Site.urlError(text);

  static String? deployRemoteError(String text) {
    text = text.trim();
    if (text == autoDeploy || text == noDeploy) return null;
    return Server.remoteError(text);
  }

  factory SiteTarget.fromJson(Map<String, dynamic> json) {
    String text(String key) => json[key] is String ? json[key] : '';

    return SiteTarget(
      name: text('name'),
      server: text('server'),
      subdomain: text('subdomain'),
      url: text('url'),
      deployRemote: text('deployRemote'),
      // Accept both `project_id` and `projectId`; store an empty string when invalid.
      projectId: Site.normalizeProjectId(text('project_id')) ??
          Site.normalizeProjectId(text('projectId')) ??
          '',
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'server': server,
        if (subdomain.isNotEmpty)
          'subdomain': subdomain
        // Old settings keep their full URL until the project is edited.
        else
          'url': url,
        if (deployRemote != autoDeploy) 'deployRemote': deployRemote,
        if (projectId.isNotEmpty) 'project_id': projectId,
      };

  @override
  bool operator ==(Object other) =>
      other is SiteTarget &&
      other.name == name &&
      other.server == server &&
      other.subdomain == subdomain &&
      other.url == url &&
      other.deployRemote == deployRemote &&
      other.projectId == projectId;

  @override
  int get hashCode =>
      Object.hash(name, server, subdomain, url, deployRemote, projectId);
}

/// A project to check, with its local repository, GitHub repository and environments.
/// The first [targets] entry is the main address of the project.
class Site {
  final String repoPath;
  final String name;

  /// The required GitHub repository, e.g. `https://github.com/elkuku/shop`.
  final String githubRepo;

  /// The address of the project's dev version, which deploys itself from the code on
  /// GitHub (e.g. via a webhook); empty if there is none.
  final String devUrl;

  /// The project's database name in the workstation's local backups
  /// (`pg-<name>.dump`), e.g. `admin_atacames` on the Plesk server; empty means the
  /// site name on the server. Set by the user, never guessed.
  final String backupDb;

  /// Environments of this project. Never empty for a saved site: adding a project asks
  /// for its first environment before it is stored.
  final List<SiteTarget> targets;

  const Site({
    this.repoPath = '',
    this.name = '',
    this.githubRepo = '',
    this.devUrl = '',
    this.backupDb = '',
    required this.targets,
  });

  static final RegExp _backupDbPattern = RegExp(r'^[A-Za-z0-9_.-]{1,63}$');

  /// An error for a backup database name, or null when valid (empty is valid).
  static String? backupDbError(String text) {
    final value = text.trim();
    if (value.isEmpty || _backupDbPattern.hasMatch(value)) return null;
    return 'Letters, digits, _ . - only';
  }

  /// The main environment of the project, used for versions and opening it.
  SiteTarget get mainTarget => targets.first;

  /// [sites] with every environment on a renamed server ([renames]: old → new
  /// name) moved to the new name. An environment named like its server is renamed
  /// too; any other environment name is the user's and stays.
  static List<Site> renameServers(
      List<Site> sites, Map<String, String> renames) {
    if (renames.isEmpty) return sites;
    return [
      for (final site in sites)
        site.targets.any((target) => renames.containsKey(target.server))
            ? site.withTargets([
                for (final target in site.targets)
                  if (renames[target.server] case final renamed?)
                    SiteTarget(
                      name: target.name == target.server ? renamed : target.name,
                      server: renamed,
                      subdomain: target.subdomain,
                      url: target.url,
                      deployRemote: target.deployRemote,
                      projectId: target.projectId,
                    )
                  else
                    target,
              ])
            : site,
    ];
  }

  Site withTargets(List<SiteTarget> targets) => Site(
        repoPath: repoPath,
        name: name,
        githubRepo: githubRepo,
        devUrl: devUrl,
        backupDb: backupDb,
        targets: targets,
      );

  /// Required for every project. Older records with missing fields are flagged until
  /// they are edited; their name still falls back to the environment for display.
  bool get isComplete =>
      name.trim().isNotEmpty &&
      repoPath.trim().isNotEmpty &&
      githubRepo.trim().isNotEmpty &&
      targets.isNotEmpty &&
      targets.every(
          (target) => target.subdomain.isNotEmpty || target.url.isNotEmpty);

  /// The required fields this record still lacks, in the order the edit form shows them.
  List<String> get missingRequiredFields => [
        if (name.trim().isEmpty) 'display name',
        if (repoPath.trim().isEmpty) 'local repository',
        if (githubRepo.trim().isEmpty) 'GitHub repository',
        if (targets.isEmpty ||
            targets.any(
                (target) => target.subdomain.isEmpty && target.url.isEmpty))
          'environment address',
      ];

  /// A label from the first environment, used for the suggested values below.
  String? get _suggestedLabel {
    if (targets.isEmpty) return null;
    final target = targets.first;
    final label = target.subdomain.isNotEmpty
        ? target.subdomain
        : Uri.tryParse(target.url)?.host.split('.').first ?? '';
    final value = label.trim();
    return value.isEmpty ? null : value;
  }

  /// A display name for an old record that has none, e.g. `Shop`.
  String get suggestedName {
    final label = _suggestedLabel;
    if (label == null) return '';
    return '${label.substring(0, 1).toUpperCase()}${label.substring(1)}';
  }

  /// The conventional local folder for an old record without a repository.
  String get suggestedRepoPath {
    final label = _suggestedLabel;
    return label == null ? '' : '~/repos/$label';
  }

  /// The name part of the suggested GitHub URL, based on the local folder when
  /// it has one. Used to look for an existing repository with a similar name.
  String get suggestedGitHubLabel {
    final folder = repoPath.trim().split(RegExp(r'[/\\]')).lastWhere(
          (part) => part.isNotEmpty,
          orElse: () => '',
        );
    return folder.isEmpty ? _suggestedLabel ?? '' : folder;
  }

  /// The name, or the main environment's name/URL host for an old incomplete record.
  String get displayName {
    if (name.isNotEmpty) return name;
    final target = mainTarget;
    if (target.name.isNotEmpty) return target.name;
    final host = target.domain;

    return host.isNotEmpty ? host : target.url;
  }

  static String? nameError(String text) =>
      text.trim().isEmpty ? 'Enter a display name' : null;

  static String? repoPathError(String text) =>
      text.trim().isEmpty ? 'Enter the local repository folder' : null;

  static String? githubRepoError(String text) {
    text = text.trim();
    if (text.isEmpty) return 'Enter the GitHub repository URL';
    final uri = Uri.tryParse(text);
    final parts = uri?.pathSegments.where((part) => part.isNotEmpty).toList();
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.toLowerCase() != 'github.com' ||
        parts == null ||
        parts.length != 2) {
      return 'Use https://github.com/owner/repo';
    }
    return null;
  }

  /// The owner and repo name from a validated GitHub URL, for `gh repo create`.
  (String, String)? get githubOwnerRepo {
    if (githubRepoError(githubRepo) != null) return null;
    final parts =
        Uri.parse(githubRepo.trim()).pathSegments.where((p) => p.isNotEmpty);
    final list = parts.toList();
    final repo = list[1].replaceFirst(RegExp(r'\.git$'), '');
    return (list[0], repo);
  }

  /// Filename in the project repository root holding the public stable `owner/repo` id.
  /// It must be committed to a public GitHub repository and readable over HTTP(S)
  /// (also exposed at `/system/info/` as `project_id` by the system tools bundle).
  static const projectIdFileName = 'project_id';

  /// `owner/repo`: exactly one slash, non-empty owner and repo, no whitespace, no `.git`.
  /// GitHub names are unique per owner (case-insensitive); case is preserved here.
  static final RegExp _ownerRepoPattern =
      RegExp(r'^[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?/[A-Za-z0-9._-]+$');

  /// Normalizes [text] to a validated `owner/repo` id, or null when it is not
  /// exactly `owner/repo`. Empty, missing, or malformed ids are rejected (null),
  /// never guessed.
  static String? normalizeProjectId(String? text) {
    if (text == null) return null;
    final value = text.trim();
    if (value.isEmpty) return null;
    if (!_ownerRepoPattern.hasMatch(value)) return null;
    // Reject `.`, `..`, `.git`, and repo names ending in `.git`.
    final repo = value.substring(value.indexOf('/') + 1);
    if (repo == '.' || repo == '..' || repo == '.git') return null;
    if (repo.toLowerCase().endsWith('.git')) return null;
    return value;
  }

  /// An error for a user-entered `owner/repo` project id, or null when valid.
  static String? projectIdError(String text) =>
      normalizeProjectId(text) == null ? 'Use owner/repo' : null;

  /// Whether [a] and [b] are the same `owner/repo` id. Both must be non-empty;
  /// GitHub names are case-insensitive. No name/domain/repo-name guessing.
  static bool sameProjectId(String? a, String? b) {
    final left = normalizeProjectId(a);
    final right = normalizeProjectId(b);
    return left != null &&
        right != null &&
        left.toLowerCase() == right.toLowerCase();
  }

  /// Replaces reading the `project_id` file, for widget tests whose projects
  /// have no repository on disk. Null (the default) reads the real file.
  @visibleForTesting
  static String? Function(Site site)? committedProjectIdReader;

  /// The committed `owner/repo` id read from `project_id` in the local repository
  /// root ([repoPath]); null when absent, unreadable, empty, or not `owner/repo`.
  String? get localProjectId {
    final root = repoPath.trim();
    if (root.isEmpty) return null;
    final reader = committedProjectIdReader;
    if (reader != null) return normalizeProjectId(reader(this));
    try {
      final file = File('${_expandHome(root)}/$projectIdFileName');
      if (!file.existsSync()) return null;
      return normalizeProjectId(file.readAsStringSync());
    } catch (_) {
      return null;
    }
  }

  /// A public, stable project id: `owner/repo`, from the committed `project_id`
  /// file in the project repository only.
  ///
  /// Empty when that file is missing, unreadable or not exactly `owner/repo`.
  /// Nothing is derived from the GitHub repository, name or domain: servers can
  /// only report the committed file, so a derived id would never match one.
  /// [githubOwnerRepo] is what **Fix project id…** proposes to commit.
  String get projectId => localProjectId ?? '';

  /// Expands a leading `~` to the user's home directory.
  static String _expandHome(String path) {
    if (path == '~') return Platform.environment['HOME'] ?? path;
    if (path.startsWith('~/')) {
      final home = Platform.environment['HOME'];
      return home == null ? path : '$home${path.substring(1)}';
    }
    return path;
  }

  /// An error for an environment address, or null if [text] is a full http(s) URL.
  static String? urlError(String text) {
    text = text.trim();
    if (text.isEmpty || text == 'https://' || text == 'http://') {
      return 'Enter the address of the site';
    }
    final uri = Uri.tryParse(text);
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      return 'Use a full address, like https://shop.example.com';
    }

    return null;
  }

  /// Reads current settings and the older formats with a single `url` (and `deployRemote`)
  /// at the top level. Those fields become the first environment; they are not written again.
  factory Site.fromJson(dynamic json) {
    if (json is String) {
      return Site(targets: [
        SiteTarget(name: Uri.tryParse(json)?.host ?? '', url: json)
      ]);
    }
    if (json is! Map<String, dynamic>) {
      throw const FormatException('Invalid site in settings.');
    }

    String text(String key) => json[key] is String ? json[key] : '';
    final parsed = <SiteTarget>[];
    if (json['targets'] is List) {
      for (final target in json['targets']) {
        if (target is Map<String, dynamic>) {
          parsed.add(SiteTarget.fromJson(target));
        }
      }
    }

    final legacyUrl = text('url');
    if (parsed.isEmpty) {
      if (legacyUrl.isEmpty) {
        throw const FormatException('Invalid site in settings.');
      }
      final legacyName = text('name');
      parsed.add(SiteTarget(
        name: legacyName.isNotEmpty
            ? legacyName
            : Uri.tryParse(legacyUrl)?.host ?? '',
        url: legacyUrl,
        deployRemote: text('deployRemote'),
      ));
    }

    return Site(
      name: text('name'),
      repoPath: text('repoPath'),
      githubRepo: text('githubRepo'),
      devUrl: text('devUrl'),
      backupDb: backupDbError(text('backupDb')) == null
          ? text('backupDb').trim()
          : '',
      targets: parsed,
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'repoPath': repoPath,
        'githubRepo': githubRepo,
        if (devUrl.isNotEmpty) 'devUrl': devUrl,
        if (backupDb.isNotEmpty) 'backupDb': backupDb,
        'targets': [for (final target in targets) target.toJson()],
      };
}
