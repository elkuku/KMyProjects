import 'local_versions.dart';
import 'repo_status.dart';
import 'site.dart' show Site, SiteTarget;
import 'version_check.dart' show ProjectVersion;

class SiteInfo {
  final String url;

  /// The site's name, or its host if no name is set.
  final String name;

  /// True if [name] was set in the settings (not taken from the URL).
  final bool hasName;

  /// The public GitHub `owner/repo` id of the saved project.
  String get projectId => site?.projectId ?? '';

  /// The required GitHub repository; empty for old incomplete records.
  final String githubRepo;

  /// False for old records missing a required field; the card shows a banner.
  final bool isComplete;

  /// The selected server the versions are compared with; null in local-only mode.
  final String? compareServer;

  /// Null when no server is selected: then only local versions and git status are shown.
  final Future<SystemInfo>? systemInfo;

  /// Null when no local repository is set for the site.
  final Future<RepoStatus>? repoStatus;

  /// The versions in the local repository; null when no local repository is set.
  final Future<LocalVersions>? localVersions;

  /// The local repository folder with ~ expanded, or null if none is set.
  final String? repoPath;

  /// The dev site's address; null if the site has none.
  final String? devUrl;

  /// What the dev site reports; null if the site has none.
  final Future<SystemInfo>? devInfo;

  /// When the newest commit of the code the dev site deploys from (the local repository's
  /// upstream branch, e.g. origin/master) was made; null without a dev site or repository.
  final Future<DateTime?>? upstreamTime;

  /// The project's environments, each with its own server, URL and deploy remote.
  final List<SiteTarget> targets;

  /// The setting this info was built from, so edits can write targets back.
  final Site? site;

  /// The last read-only security/version result for this project. Mutable so a
  /// completed startup check can fill the already built rows without resetting them.
  ProjectVersion? versionCheck;

  /// True while this project's version/security result is being refreshed. Only
  /// this row shows the small spinner; the rest of the list stays usable.
  bool versionChecking = false;

  /// True while this row's own health + version refresh is running. The row's
  /// refresh button is disabled; other rows stay usable.
  bool refreshing = false;

  /// Whether this project has an environment on the selected server. null in
  /// "Each site's own deploy remote" mode, where no server is singled out.
  final bool? onSelectedServer;

  /// When the futures behind this row were created. Switching servers reuses a row
  /// for a few minutes instead of repeating its reads; Refresh always rebuilds it.
  final DateTime loadedAt;

  /// Every asynchronous read behind this row. The main page waits for these when it
  /// shows a loading overlay after switching servers.
  List<Future> get loading => [
        if (systemInfo != null) systemInfo!,
        if (repoStatus != null) repoStatus!,
        if (localVersions != null) localVersions!,
        if (devInfo != null) devInfo!,
        if (upstreamTime != null) upstreamTime!,
      ];

  SiteInfo({
    required this.url,
    required this.name,
    this.hasName = false,
    this.githubRepo = '',
    this.isComplete = true,
    this.compareServer,
    this.systemInfo,
    this.repoStatus,
    this.localVersions,
    this.repoPath,
    this.devUrl,
    this.devInfo,
    this.upstreamTime,
    this.targets = const [],
    this.site,
    this.versionCheck,
    this.onSelectedServer,
    DateTime? loadedAt,
  }) : loadedAt = loadedAt ?? DateTime.now();

  /// The single target for [server] (a [Server.name]), or null if this project has
  /// none there. Duplicate targets for the same server are rejected (null), not
  /// silently picking the first.
  SiteTarget? targetFor(String server) {
    SiteTarget? found;
    var count = 0;
    for (final target in targets) {
      if (target.server != server) continue;
      count++;
      if (count > 1) return null; // reject duplicate targets on one server
      found = target;
    }
    return found;
  }
}

/// How a dev site that deploys itself from the upstream branch is doing.
enum DevState {
  /// The last deploy was fine and is newer than the newest upstream commit.
  upToDate,

  /// The upstream branch has a commit newer than the last deploy: the deploy didn't
  /// run (yet) or is still running.
  behind,

  /// The last deploy finished with errors.
  errors,

  /// The last deploy didn't finish.
  unfinished,

  /// The site doesn't report its deploys.
  unknown;

  /// The state for the dev site's [deploy] and the time of the newest [upstream] commit.
  static DevState of(LastDeploy? deploy, DateTime? upstream) {
    if (deploy == null) return unknown;
    if (deploy.status == 'errors') return errors;
    if (!deploy.ok) return unfinished;
    if (upstream != null &&
        deploy.at != null &&
        deploy.at!.isBefore(upstream)) {
      return behind;
    }
    return upToDate;
  }
}

/// What a site reports at /system/info/.
///
/// The Symfony and PHP versions are always there ("N/A" when the site hides them); the
/// database and the last deploy only when the site exposes them (KuKu system tools bundle 1.7+).
class SystemInfo {
  final String sfVersion;
  final String phpVersion;

  /// A public project id, when the site exposes one (e.g. `owner/repo`).
  final String? projectId;

  /// "mariadb", "mysql", "postgresql", ...; null if not exposed or unknown.
  final String? dbPlatform;

  /// What the database server reports, e.g. "12.3.4-MariaDB-deb12" or "13.23".
  final String? dbVersion;

  /// The newest run in the site's deploy log; null if not exposed or there is no log.
  final LastDeploy? lastDeploy;

  const SystemInfo({
    required this.sfVersion,
    required this.phpVersion,
    this.projectId,
    this.dbPlatform,
    this.dbVersion,
    this.lastDeploy,
  });

  factory SystemInfo.fromJson(Map<String, dynamic> json) {
    return switch (json) {
      {
        'sf_version': String sfVersion,
        'php_version': String phpVersion,
      } =>
        SystemInfo(
          sfVersion: sfVersion,
          phpVersion: phpVersion,
          projectId: json['project_id'] is String ? json['project_id'] : null,
          dbPlatform:
              json['db_platform'] is String ? json['db_platform'] : null,
          dbVersion: json['db_version'] is String ? json['db_version'] : null,
          lastDeploy: LastDeploy.fromJson(json['last_deploy']),
        ),
      _ => throw const FormatException('Failed to load site info.'),
    };
  }
}

/// The newest run of a site's deploy log.
class LastDeploy {
  /// When the run started; null if the site couldn't read its date.
  final DateTime? at;

  /// "ok", "errors" or "unfinished".
  final String status;

  const LastDeploy({this.at, required this.status});

  bool get ok => status == 'ok';

  /// Null for anything that isn't a {at, status} map.
  static LastDeploy? fromJson(dynamic json) => switch (json) {
        {'status': String status} => LastDeploy(
            at: json['at'] is String ? DateTime.tryParse(json['at']) : null,
            status: status,
          ),
        _ => null,
      };
}
