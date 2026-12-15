import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'support/backup_overview.dart';
import 'support/local_backups.dart';
import 'support/project_id_check.dart';
import 'support/app_services.dart';
import 'support/kmyserver.dart';
import 'support/local_server.dart';
import 'support/plural.dart';
import 'support/preferences.dart';
import 'support/repo_status.dart';
import 'support/single_instance.dart';
import 'support/server.dart';
import 'support/server_actions.dart';
import 'support/site.dart';
import 'support/site_info.dart';
import 'support/version_check.dart';
import 'screens/backups_screen.dart';
import 'screens/changes_screen.dart';
import 'screens/monitoring_screen.dart';
import 'screens/server_status_screen.dart';
import 'support/server_health.dart' show ServerHealth, SiteHealth;
import 'widgets/log_viewer_dialog.dart';
import 'widgets/env_editor_dialog.dart';
import 'widgets/deploy_dialog.dart';
import 'widgets/deploy_to_server_dialog.dart';
import 'widgets/environments_dialog.dart';
import 'widgets/add_site_dialog.dart';
import 'widgets/app_version_label.dart';
import 'widgets/rollback_dialog.dart';
import 'widgets/servers_dialog.dart';
import 'widgets/server_action_dialog.dart';
import 'widgets/site_dialog.dart';
import 'widgets/site_card.dart';
import 'widgets/site_row_action.dart';
import 'widgets/version_summary_card.dart';

/// Held for the lifetime of the app; a second launch cannot claim it.
SingleInstance? _instance;

Future<void> main() async {
  // Check before initializing Flutter: a rejected second launch must exit at
  // once, without starting a GTK event loop.
  _instance = await SingleInstance.acquire();
  if (_instance == null) {
    stderr.writeln('KMyProjects is already running.');
    // The Linux runner starts its event loop before Dart main; returning is
    // not enough to end a rejected second launch.
    exit(0);
  }
  runApp(const MyApp());
}

IconData _serverActionIcon(ServerAction action) => switch (action.id) {
      'releases' => Icons.list_alt,
      'rollback' => Icons.history,
      'logDeploy' ||
      'logApp' ||
      'logPhp' ||
      'logCaddy' =>
        Icons.article_outlined,
      'remove' => Icons.delete_outline,
      _ => Icons.settings_outlined,
    };

PopupMenuItem<Future<void> Function()> _menuItem(
        IconData icon, String label, Future<void> Function() action) =>
    PopupMenuItem(
      value: action,
      child: ListTile(
        leading: Icon(icon),
        title: Text(label),
        contentPadding: EdgeInsets.zero,
      ),
    );

/// Runs an Open in… item and shows failures instead of swallowing them.
Future<void> _runOpenAction(
    BuildContext context, Future<void> Function() open) async {
  try {
    await open();
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Could not open it: $e'), persist: false),
    );
  }
}

class MyApp extends StatefulWidget {
  const MyApp({
    super.key,
    this.preferences,
    this.services,
    this.initialVersionReport,
    this.autoVersionCheck,
    this.buildStamp,
  });

  /// Where the theme choice is saved; the default is the app's support folder.
  final Preferences? preferences;

  /// The settings, sites, repositories and apps; the default is the real ones.
  final AppServices? services;

  /// A cached report, so tests and screenshots can show results without running commands.
  final VersionReport? initialVersionReport;

  /// Whether to run the read-only check on startup. The real app does; injected test
  /// services do not unless they opt in.
  final bool? autoVersionCheck;

  /// Fixed build time for the header; null uses the executable's timestamp.
  final String? buildStamp;

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late final Preferences preferences = widget.preferences ?? Preferences();
  late final AppServices services = widget.services ?? AppServices();
  ThemeMode themeMode = ThemeMode.system;

  @override
  void initState() {
    super.initState();

    preferences.readThemeMode().then((mode) {
      if (mounted) setState(() => themeMode = mode);
    });
  }

  void _switchTheme() {
    setState(() => themeMode = nextThemeMode(themeMode));
    preferences.writeThemeMode(themeMode);
  }

  ThemeData _theme(Brightness brightness) => ThemeData(
        colorScheme: _colorScheme(brightness),
        useMaterial3: true,
        // Material 3 draws tooltips in the inverse colors: nearly white in the dark
        // theme. Keep them dark there.
        tooltipTheme: brightness == Brightness.dark
            ? TooltipThemeData(
                decoration: BoxDecoration(
                  color: _colorScheme(brightness).surfaceContainerHighest,
                  border: Border.all(
                      color: _colorScheme(brightness).outlineVariant),
                  borderRadius: BorderRadius.circular(4),
                ),
                textStyle: TextStyle(color: _colorScheme(brightness).onSurface),
              )
            : null,
        // The brief message at the bottom after an action: Material 3 renders it
        // in inverse colors, which is hard to read in dark mode. Light yellow
        // with dark text in both modes instead.
        snackBarTheme: const SnackBarThemeData(
          backgroundColor: Color(0xFFFFF9C4),
          contentTextStyle: TextStyle(color: Color(0xFF212121)),
          actionTextColor: Color(0xFF1B5E20),
        ),
      );

  static ColorScheme _colorScheme(Brightness brightness) =>
      ColorScheme.fromSeed(seedColor: Colors.green, brightness: brightness);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'KMyProjects',
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      themeMode: themeMode,
      home: MyHomePage(
        title: 'KMyProjects',
        themeMode: themeMode,
        onSwitchTheme: _switchTheme,
        services: services,
        preferences: preferences,
        initialVersionReport: widget.initialVersionReport,
        autoVersionCheck: widget.autoVersionCheck ?? widget.services == null,
        buildStamp: widget.buildStamp,
      ),
    );
  }
}

class MyHomePage extends StatefulWidget {
  const MyHomePage({
    super.key,
    required this.title,
    this.themeMode = ThemeMode.system,
    this.onSwitchTheme,
    required this.services,
    this.preferences,
    this.initialVersionReport,
    this.autoVersionCheck = false,
    this.buildStamp,
  });

  final String title;
  final ThemeMode themeMode;
  final VoidCallback? onSwitchTheme;
  final AppServices services;

  /// Where the servers are saved; null keeps them in memory only.
  final Preferences? preferences;

  /// The startup version report, used until the check is run again.
  final VersionReport? initialVersionReport;

  /// Run the read-only check once after the saved server is known.
  final bool autoVersionCheck;

  /// Fixed build time for the header; null uses the executable's timestamp.
  final String? buildStamp;

  @override
  State<MyHomePage> createState() => _MyHomePageState();
}

class _MyHomePageState extends State<MyHomePage> {
  /// Project reads and the version/security report stay usable for this long when
  /// switching servers. The Refresh button ignores the cache and rebuilds everything.
  static const responseCacheTtl = Duration(minutes: 3);

  /// The sites as saved, and what was read about each; both in the same order.
  List<Site> sites = [];
  List<SiteInfo> siteInfos = [];
  bool loaded = false;

  /// The sites whose deploy remote is on a KMyServer server (they can be rolled back);
  /// filled in when their repository status arrives.
  final Map<SiteInfo, KMyServerSite> kmyserverSites = {};

  /// The servers the sites can deploy to, and the active one ('' = each site's own remote).
  List<Server> servers = [];
  String activeServer = '';

  /// Health reports of all configured servers with a check, keyed by [Server.name]. The status
  /// pane shows the active one; every project card can show its own target on any of them.
  final Map<String, Future<ServerHealth>> _health = {};
  final Map<String, List<SiteHealth>> _siteHealth = {};

  /// The main window shows one view at a time: the projects or the server.
  MainView view = MainView.projects;

  /// The workstation's local backup folder (app-wide preference).
  String localBackupFolder = LocalDbBackups.defaultFolder;

  /// The committed `project_id` check per local repository path (raw, as saved).
  Map<String, ProjectIdStatus> _projectIds = {};

  /// The last read-only version/security result; shown in the left pane's summary
  /// card and in the project rows.
  VersionReport? versionReport;

  /// True while a version check runs; the affected summary and rows show their own spinners.
  bool versionChecking = false;

  /// Version checks still running, per server name ('' = none selected). The summary spinner
  /// follows the selected server's checks only, not a late one of the previous server.
  final Map<String, int> _versionRuns = {};

  /// When the current version/security report was fetched, for the short switch cache.
  DateTime? _versionCheckAt;

  /// True until the newly selected server's report has arrived; only the server menu shows
  /// a small spinner, the old list stays visible and usable. The version check that follows
  /// shows its own spinners in the summary and the rows.
  bool switchingServer = false;

  AppServices get services => widget.services;

  Server? get _active => _serverNamed(activeServer);

  Server? _serverNamed(String name) => name.isEmpty
      ? null
      : servers.where((server) => server.name == name).firstOrNull;

  /// The full address of [target], using its server's base URL when it stores only
  /// a subdomain.
  String _targetUrl(SiteTarget target) =>
      target.urlFor(_serverNamed(target.server));

  @override
  void initState() {
    super.initState();

    versionReport = widget.initialVersionReport;
    // Server base URLs and the active target are needed before the site list and the
    // version check can be built. The initial loading spinner covers this first pass.
    _start();
  }

  Future<void> _start() async {
    // The sites do not depend on the saved server: show them even if reading the
    // preferences takes longer. The server-dependent URLs are refreshed below.
    loadInfos(waitForRows: false);
    await _loadServers();
    if (!mounted) return;
    // Now that the active server is known, rebuild the rows with its environment URLs
    // and fetch the health/version reports for that server.
    await _reloadActiveData(showLoading: false);
  }

  Future<void> _loadServers() async {
    final preferences = widget.preferences;
    if (preferences == null) return;
    try {
      final (saved, active) = await preferences.readServers();
      if (mounted) {
        setState(() {
          servers = saved;
          activeServer = active;
        });
      }
    } catch (_) {}
    // Read on its own: it must never delay or block the servers.
    preferences.readLocalBackupFolder().then((folder) {
      if (mounted) setState(() => localBackupFolder = folder);
    }, onError: (_) {});
  }

  Future<void> _saveServers() async =>
      widget.preferences?.writeServers(servers, activeServer);

  /// Reads the report of every server with a health target. One future per server feeds
  /// the status pane (when that server is active) and the matching project cards.
  /// Completes when all reports have settled, for the switch spinner.
  Future<void> _reloadHealth({Server? only}) async {
    final targets = only == null ? servers : [only];
    final futures = <String, Future<ServerHealth>>{
      for (final server in targets)
        if (server.hasHealthCheck)
          server.name: services.fetchServerHealth(server),
    };
    final settled = Future.wait(futures.values.map(
      (future) => future.then((_) {}, onError: (_) {}),
    ));
    setState(() {
      if (only == null) {
        _health
          ..clear()
          ..addAll(futures);
        _siteHealth.clear();
      } else {
        // A server switch keeps the other servers' cached reports.
        _health.addAll(futures);
      }
    });

    for (final entry in futures.entries) {
      entry.value.then((report) {
        if (!mounted || _health[entry.key] != entry.value) return;
        setState(() => _siteHealth[entry.key] = report.sites);
      }, onError: (_) {
        if (!mounted || _health[entry.key] != entry.value) return;
        setState(() => _siteHealth[entry.key] = []);
      });
    }
    await settled;
  }

  /// Reloads everything depending on the active server and waits until the visible data
  /// has settled. Each part shows its own spinner while it is pending; no full-window overlay.
  /// The menu spinner stops earlier, once the server report is in.
  Future<void> _reloadActiveData({
    bool showLoading = true,
    bool refresh = false,
    bool serverSwitch = false,
  }) async {
    if (showLoading && mounted) setState(() => switchingServer = true);
    Future<void>? versions;
    try {
      // A server switch only rebuilds projects that have an environment on that
      // server; other rows keep their cached futures until Refresh or the TTL ends.
      final active = _active;
      await loadInfos(
        waitForRows: false,
        reloadWhen: serverSwitch && active != null
            ? (site) => _deployedOn(site, active)
            : null,
      );
      if (versionReport != null) _applyVersionReport(versionReport!);
      // Switching only asks the newly selected server; Refresh asks every server.
      final health = serverSwitch
          ? active != null
              ? _reloadHealth(only: active)
              : Future<void>.value()
          : _reloadHealth();
      if (widget.autoVersionCheck) {
        versions = _runVersionCheck(force: refresh, serverSwitch: serverSwitch);
      }
      // The menu spinner only covers the server's own report. The version check runs
      // Composer for every project and can take long; its rows have their own spinners.
      await health;
    } finally {
      if (showLoading && mounted) setState(() => switchingServer = false);
    }
    await versions;
  }

  bool _fresh(DateTime? at) =>
      at != null && DateTime.now().difference(at) < responseCacheTtl;

  bool _deployedOn(Site site, Server server) =>
      site.targets.any((target) => target.server == server.name);

  /// The read-only check keeps its result for the summary and the rows. A server
  /// switch checks only projects deployed there (or just the server while the
  /// cached project results are still fresh); Refresh checks every project.
  Future<void> _runVersionCheck({
    bool force = false,
    bool serverSwitch = false,
    List<Site>? checkedOverride,
  }) async {
    final active = _active;
    final previous = versionReport;
    if (!force &&
        !serverSwitch &&
        previous != null &&
        _fresh(_versionCheckAt)) {
      return;
    }

    final reuseProjects =
        serverSwitch && !force && previous != null && _fresh(_versionCheckAt);
    final checked = checkedOverride ??
        (serverSwitch
            ? reuseProjects || active == null
                ? const <Site>[]
                : sites.where((site) => _deployedOn(site, active)).toList()
            : sites);

    if (mounted) {
      setState(() {
        versionChecking = true;
        for (final info in siteInfos) {
          if (info.site != null && checked.contains(info.site)) {
            info.versionChecking = true;
          }
        }
      });
    }
    final runKey = active?.name ?? '';
    _versionRuns[runKey] = (_versionRuns[runKey] ?? 0) + 1;
    // The selected server can change while the check runs (an unreachable server's ssh
    // takes about 2 minutes to give up); its server half must not replace the new one's.
    bool stale() => activeServer != (active?.name ?? '');
    try {
      final fresh = await services.checkVersions(
        checked,
        active,
        onProjectChecked: (site, project) {
          if (!mounted) return;
          setState(() {
            for (final info in siteInfos) {
              if (identical(info.site, site)) {
                info.versionCheck = project;
                info.versionChecking = false;
              }
            }
          });
        },
      );
      // Merge into the report as it is now, not as it was when this check started: a
      // newer check may have finished in between.
      final current = versionReport;
      final merge = serverSwitch || checkedOverride != null || stale();
      final merged = merge && current != null
          ? _mergeVersionReport(fresh, checked, current)
          : fresh;
      final VersionReport? report;
      if (!stale()) {
        report = merged;
      } else if (current != null) {
        // Project results are local Composer checks and stay valid; the server half
        // belongs to the server selected now.
        report = VersionReport(
          generatedAt: current.generatedAt,
          server: current.server,
          serverError: current.serverError,
          projects: merged.projects,
        );
      } else {
        report = null;
      }
      if (mounted && report != null) {
        final keepTime = stale();
        setState(() {
          if (!keepTime) _versionCheckAt = DateTime.now();
          _applyVersionReport(report!);
        });
      }
    } catch (error) {
      if (mounted && !stale()) _showMessage('Version check failed: $error');
    } finally {
      final left = (_versionRuns[runKey] ?? 1) - 1;
      if (left > 0) {
        _versionRuns[runKey] = left;
      } else {
        _versionRuns.remove(runKey);
      }
      if (mounted) {
        setState(() {
          // Another check may still run; only its own rows stop spinning.
          versionChecking = (_versionRuns[activeServer] ?? 0) > 0;
          for (final info in siteInfos) {
            if (_versionRuns.isEmpty ||
                (info.site != null && checked.contains(info.site))) {
              info.versionChecking = false;
            }
          }
        });
      }
    }
  }

  /// Refreshes only [info]: server health for its own servers, then the
  /// read-only version/security check for just this project. Other projects'
  /// cached results are kept.
  Future<void> _refreshProject(SiteInfo info) async {
    final site = info.site;
    if (site == null || info.refreshing) return;

    final projectServers = _healthServers
        .where((server) => _targetForServer(info, server) != null)
        .toList();

    if (mounted) setState(() => info.refreshing = true);
    try {
      await Future.wait([
        for (final server in projectServers) _reloadHealth(only: server),
        _runVersionCheck(
          force: true,
          serverSwitch: true,
          checkedOverride: [site],
        ),
      ]);
    } finally {
      if (mounted) setState(() => info.refreshing = false);
    }
  }

  /// Keeps cached project results that were not part of this server switch. The
  /// server half of the report always comes from the fresh check.
  VersionReport _mergeVersionReport(
    VersionReport fresh,
    List<Site> checked,
    VersionReport previous,
  ) {
    final paths = checked
        .map((site) =>
            site.repoPath.isEmpty ? null : RepoStatus.expandHome(site.repoPath))
        .whereType<String>()
        .toSet();
    final names = checked
        .map((site) => site.displayName.isEmpty ? site.name : site.displayName)
        .toSet();
    final kept = previous.projects.where((project) {
      final repo = project.repoPath.isEmpty
          ? null
          : RepoStatus.expandHome(project.repoPath);
      return !paths.contains(repo) && !names.contains(project.name);
    });
    return VersionReport(
      generatedAt: fresh.generatedAt,
      server: fresh.server,
      serverError: fresh.serverError,
      projects: [...kept, ...fresh.projects],
    );
  }

  /// Fills the already built rows with their check result. Mutating the existing
  /// [SiteInfo] keeps the cards (and their expanded state) in place.
  void _applyVersionReport(VersionReport report) {
    versionReport = report;
    for (final info in siteInfos) {
      info.versionCheck = _versionFor(info.site, report);
    }
  }

  /// A report project belongs to a site when the local repository matches, or by its
  /// display name for projects without one.
  ProjectVersion? _versionFor(Site? site, VersionReport? report) {
    if (site == null || report == null) return null;
    final repo =
        site.repoPath.isEmpty ? null : RepoStatus.expandHome(site.repoPath);
    final name = site.displayName.isEmpty ? site.name : site.displayName;
    for (final project in report.projects) {
      if (repo != null && project.repoPath == repo) return project;
      if (project.name == name) return project;
    }
    return null;
  }

  /// All sites deploy to [name]'s remote ('' = each site's own deploy remote).
  Future<void> _switchServer(String name) async {
    if (name == activeServer) return;
    setState(() => activeServer = name);
    await _saveServers();
    await _reloadActiveData(serverSwitch: true);
  }

  Future<void> _manageServers() async {
    final edited = await showServersDialog(context, servers);
    if (edited == null || !mounted) return;
    final renames = edited.renames;
    setState(() {
      servers = edited.servers;
      // A renamed active server stays active under its new name.
      activeServer = renames[activeServer] ?? activeServer;
      if (_active == null) activeServer = '';
      // The projects' environments follow a renamed server; otherwise they would
      // point to a server that no longer exists and its sites would show twice.
      sites = Site.renameServers(sites, renames);
    });
    await _saveServers();
    if (renames.isNotEmpty) await _save();
    await _reloadActiveData(refresh: true);
  }

  /// Servers whose report can be matched to projects. Plesk reports count here, but never
  /// expose the KMyServer write actions.
  List<Server> get _healthServers =>
      servers.where((server) => server.hasHealthCheck).toList();

  /// The environment of [info] on [server] (matched by `server.name`).
  ///
  /// Returns null when [info] has no target on [server], or has duplicate targets
  /// for the same server; duplicates are rejected, not silently picking the first.
  SiteTarget? _targetForServer(SiteInfo info, Server server) {
    final name = server.name;
    SiteTarget? found;
    var count = 0;
    for (final target in info.targets) {
      if (target.server != name) continue;
      count++;
      if (count > 1) return null; // reject duplicate targets on one server
      found = target;
    }
    return found;
  }

  /// Two projects are the same only when both have a non-empty valid `owner/repo`
  /// `project_id` and they are equal (case-insensitive). No name/domain/subdomain
  /// or repo-name guessing; empty ids never match.
  static bool _sameProjectId(String? localId, String? serverId) =>
      Site.sameProjectId(localId, serverId);

  /// The local `owner/repo` project id of [info]: the committed `project_id` file
  /// in the repository only, validated exactly; empty without one.
  static String _localProjectId(SiteInfo info) =>
      Site.normalizeProjectId(info.projectId) ?? '';

  /// `owner/repo` project ids that occur on more than one local project, normalized
  /// lowercase; duplicates are rejected (never match, never count as unique).
  Set<String> _duplicateProjectIds() {
    final counts = <String, int>{};
    for (final info in siteInfos) {
      final id = _localProjectId(info);
      if (id.isEmpty) continue; // empty ids are rejected separately
      final key = id.toLowerCase();
      counts[key] = (counts[key] ?? 0) + 1;
    }
    return {
      for (final entry in counts.entries)
        if (entry.value > 1) entry.key,
    };
  }

  bool _matchesOn(Server server, SiteInfo info, SiteHealth health) {
    if (server.name.isEmpty) return false;
    final target = _targetForServer(info, server);
    if (target == null) return false; // no target on server.name, or duplicate targets
    final serverId = health.projectId; // null/empty server id: reject
    if (serverId == null || serverId.isEmpty) return false;
    // Prefer the persisted target id; else the local project id. Empty: reject.
    final localId = target.projectId.isNotEmpty
        ? target.projectId
        : _localProjectId(info);
    if (localId.isEmpty) return false; // empty local id: reject
    if (_duplicateProjectIds().contains(localId.toLowerCase())) {
      return false; // duplicate local project id: reject
    }
    return _sameProjectId(localId, serverId);
  }

  SiteHealth? _healthFor(Server server, SiteInfo info) {
    for (final health in _siteHealth[server.name] ?? const <SiteHealth>[]) {
      if (_matchesOn(server, info, health)) return health;
    }
    return null;
  }

  /// The servers where this project was found, active server first.
  List<MapEntry<Server, SiteHealth>> _matchedServers(SiteInfo info) {
    final matched = <Server, SiteHealth>{
      for (final server in _healthServers)
        if (_healthFor(server, info) case final health?) server: health,
    };
    final ordered = <MapEntry<Server, SiteHealth>>[];
    final active = _active;
    if (active != null && matched.containsKey(active)) {
      ordered.add(MapEntry(active, matched[active]!));
    }
    ordered.addAll(matched.entries.where((entry) => entry.key != active));
    return ordered;
  }

  /// The report shown on a project card: only the selected server's, so the card's
  /// status (HTTP, deploy, CRITICALs, code) is about the server being looked at.
  List<SiteServerHealth> _cardHealths(SiteInfo info) => [
        for (final entry in _matchedServers(info))
          if (entry.key == _active)
            SiteServerHealth(
              server: entry.key.name,
              health: entry.value,
              openLog: entry.key.isKMyServer
                  ? (levels) => _showLogEntries(entry.key, entry.value, levels)
                  : null,
            ),
      ];

  /// The site's parsed app log on [server] (`server-log <site> --entries`, read-only).
  Future<void> _showLogEntries(
          Server server, SiteHealth health, Set<String>? levels) =>
      showLogViewerDialog(
        context,
        title: '${health.domain} on ${server.name}: log entries',
        load: () => services.fetchLogEntries(server, health.name),
        levels: levels,
      );

  /// Runs one allowlisted server action for the given environment.
  Future<void> _runServerAction(
      ServerAction action, Server server, SiteHealth health) async {
    final done = await showServerActionDialog(
      context,
      action: action,
      server: server,
      siteName: health.name,
      run: services.run,
    );
    if (!mounted || !done) return;
    if (action.id == 'remove') await _forgetServerSite(server, health);
    if (action.risk != ServerActionRisk.read) {
      await Future.wait([
        loadInfos(),
        _reloadHealth(),
      ]);
    }
  }

  /// A removed KMyServer site is no longer an environment of its project: the
  /// project's environment on [server] for that site is deleted, so Deploy to
  /// server is offered again. The environment is the one on the same server with
  /// the same `project_id`, or with exactly the removed site's domain there (a
  /// domain is unique on a server; nothing else is compared). A project's only
  /// environment is kept, detached from the server, since every project needs
  /// one. The local project and its git remotes are not touched.
  Future<void> _forgetServerSite(Server server, SiteHealth health) async {
    final domain = health.domain.toLowerCase();
    final serverId = health.projectId;
    var changed = false;
    for (final info in List.of(siteInfos)) {
      final site = info.site;
      if (site == null) continue;
      final localId = _localProjectId(info);
      bool removed(SiteTarget target) {
        if (target.server != server.name) return false;
        final id = target.projectId.isNotEmpty ? target.projectId : localId;
        if (serverId != null && _sameProjectId(id, serverId)) return true;
        return domain.isNotEmpty &&
            target.subdomain.isNotEmpty &&
            server.siteDomain(target.subdomain).toLowerCase() == domain;
      }

      if (!site.targets.any(removed)) continue;
      final kept = site.targets.where((target) => !removed(target)).toList();
      final targets = kept.isNotEmpty
          ? kept
          : [
              for (final target in site.targets)
                SiteTarget(
                  name: target.name,
                  server: '',
                  url: _targetUrl(target),
                  deployRemote: SiteTarget.noDeploy,
                  projectId: target.projectId,
                ),
            ];
      _storeTargets(info, targets);
      changed = true;
    }
    if (changed) await _save();
  }

  /// Runs the project's fixed local `bin/start` or `bin/stop` script.
  Future<void> _runLocalServerAction(
      SiteInfo info, LocalServerAction action) async {
    final repoPath = info.repoPath;
    if (repoPath == null) return;

    final output = <String>[];
    final exitCode =
        await services.localServerAction(repoPath, action, output.add);
    if (!mounted) return;

    final verb = action == LocalServerAction.start ? 'started' : 'stopped';
    _showMessage(
      exitCode == 0
          ? '${info.name} $verb'
          : 'Could not ${action.name} ${info.name}',
    );
  }

  /// Writes the edited environments back to the setting [info] came from.
  void _storeTargets(SiteInfo info, List<SiteTarget> targets) {
    var index = info.site == null
        ? -1
        : sites.indexWhere((site) => identical(site, info.site));
    if (index < 0) {
      index = sites.indexWhere((site) =>
          site.displayName == info.name && site.repoPath == info.repoPath);
    }
    if (index >= 0) sites[index] = sites[index].withTargets(targets);
  }

  Future<void> _editEnvironments(SiteInfo info) async {
    final edited = await showEnvironmentsDialog(
      context,
      targets: info.targets,
      servers: servers,
    );
    if (edited == null || edited.isEmpty || !mounted) return;
    _storeTargets(info, edited);
    await _save();
    if (!mounted) return;
    loadInfos();
    _reloadHealth();
  }

  /// Creates a site on [server] for a project that is not there yet, then deploys it.
  /// The chosen domain/name is recorded as the project's environment on that server.
  Future<void> _deployToServer(
      SiteInfo info, Server server, SiteTarget? target) async {
    final repoPath = info.repoPath;
    if (!server.isKMyServer || repoPath == null) return;

    // A stable, unique `owner/repo` project id (committed `project_id`, public
    // GitHub) is required; empty or duplicate ids are rejected.
    final projectId = _localProjectId(info);
    if (projectId.isEmpty) {
      _showMessage(
          'Commit a project_id (owner/repo) before deploying to a server: '
          'use Fix project id…');
      return;
    }
    if (_duplicateProjectIds().contains(projectId.toLowerCase())) {
      _showMessage('Duplicate project id $projectId; ids must be unique');
      return;
    }

    final remotes = await services.listRemotes(repoPath);
    final status = await services.checkRepo(repoPath, server.remote);
    if (!mounted) return;

    // A local database (compose/.env) prefills the dialog's DB option; the user
    // can still override it. KMyServer creates PostgreSQL only.
    var dbDetected = false;
    try {
      final local = await services.readLocal(RepoStatus.expandHome(repoPath));
      dbDetected = local.dbPlatform != null;
    } catch (_) {
      dbDetected = false;
    }
    if (!mounted) return;

    final subdomain = target?.subdomain.isNotEmpty == true
        ? target!.subdomain
        : suggestedSiteName(info.name);
    final result = await showDeployToServerDialog(
      context,
      server: server,
      site: info,
      subdomain: subdomain,
      repoPath: repoPath,
      status: status,
      remotes: remotes,
      dbDetected: dbDetected,
      run: services.run,
      push: services.push,
      findLocalDumps: (name) =>
          services.findLocalDumps(localBackupFolder, name),
    );
    if (result == null || !mounted) return;
    // A failed import still records the site, but must stay visible as an error.
    if (result.error case final message?) _showMessage(message);

    final targets = [...info.targets];
    // Reject duplicate targets for one server; replace the single existing one.
    final index = targets.indexWhere((item) => item.server == server.name);
    final updated = SiteTarget(
      name: index < 0 ? server.name : targets[index].name,
      server: server.name,
      subdomain: result.subdomain,
      deployRemote: server.remote,
      projectId: projectId,
    );
    if (index < 0) {
      targets.add(updated);
    } else {
      targets[index] = updated;
    }
    _storeTargets(info, targets);
    await _save();
    if (!mounted) return;
    loadInfos();
    _reloadHealth();
  }

  /// Reads the sites and rebuilds their rows. By default it also waits for the futures
  /// behind those rows; the startup and server paths skip that wait so each card can show
  /// its own spinner and the server pane does not wait on local repositories.
  /// Rebuilds [SiteInfo] rows. [reloadWhen] selects which saved sites need fresh
  /// futures; the others keep their still-cached reads (and expanded state).
  Future<void> loadInfos({
    bool waitForRows = true,
    bool Function(Site site)? reloadWhen,
  }) async {
    List<Site> saved;
    try {
      saved = await services.settings.readSettings();
    } catch (_) {
      if (mounted) setState(() => loaded = true);
      return;
    }
    if (!mounted) return;

    final previous = siteInfos;
    final infos = <SiteInfo>[];
    for (var i = 0; i < saved.length; i++) {
      final site = saved[i];
      final cached = i < previous.length &&
          reloadWhen != null &&
          !reloadWhen(site) &&
          _fresh(previous[i].loadedAt);
      infos.add(cached ? _reuseInfo(previous[i], site) : _siteInfo(site));
    }

    setState(() {
      sites = saved;
      kmyserverSites.clear();
      siteInfos = infos;
      loaded = true;
    });
    for (final info in infos) {
      _trackKMyServer(info);
    }
    _checkProjectIds();
    if (!waitForRows) return;
    await Future.wait(siteInfos.expand((info) => info.loading).map(
          (future) => future.then((_) {}, onError: (_) {}),
        ));
  }

  /// Keeps a project's cached reads while updating it to the newly saved settings.
  /// Server-specific site info is dropped: the row is not deployed on this server.
  SiteInfo _reuseInfo(SiteInfo old, Site site) {
    final active = _active;
    final activeTarget = active == null
        ? null
        : site.targets
            .where((target) => target.server == active.name)
            .firstOrNull;
    final visibleTarget = activeTarget ?? site.mainTarget;
    final info = SiteInfo(
      url: _targetUrl(visibleTarget),
      name: site.displayName,
      hasName: site.name.isNotEmpty,
      githubRepo: site.githubRepo,
      isComplete: site.isComplete,
      repoPath:
          site.repoPath.isEmpty ? null : RepoStatus.expandHome(site.repoPath),
      devUrl: old.devUrl,
      devInfo: old.devInfo,
      upstreamTime: old.upstreamTime,
      targets: site.targets,
      site: site,
      versionCheck: old.versionCheck,
      onSelectedServer: active == null ? null : activeTarget != null,
      // Git status and local versions are still fresh; the server comparison is not.
      repoStatus: old.repoStatus,
      localVersions: old.localVersions,
      loadedAt: old.loadedAt,
    );
    info.versionChecking = old.versionChecking;
    return info;
  }

  /// Records a repo's KMyServer deploy target once its status arrives, guarded so
  /// a row replaced by a later reload cannot write into the current map.
  void _trackKMyServer(SiteInfo info) {
    final future = info.repoStatus;
    if (future == null) return;
    future.then((status) {
      final deployUrl = status.deployUrl;
      if (deployUrl == null) return;
      final server = KMyServerSite.fromRemoteUrl(deployUrl);
      if (server != null && mounted && kmyserverSites.containsKey(info)) {
        kmyserverSites[info] = server;
      }
    }, onError: (_) {});
  }

  /// Starts reading a site's git status and local versions, plus the versions of
  /// the selected server's environment when one is selected.
  SiteInfo _siteInfo(Site site) {
    final main = site.mainTarget;
    final repoPath =
        site.repoPath.isEmpty ? null : RepoStatus.expandHome(site.repoPath);

    // The target for the active server wins; otherwise the main environment is used
    // only for display, not for a remote request.
    final active = _active;
    final activeTarget = active == null
        ? null
        : site.targets
            .where((target) => target.server == active.name)
            .firstOrNull;
    final visibleTarget = activeTarget ?? main;
    final url = _targetUrl(visibleTarget);
    final deployRemote = activeTarget?.deployRemote ?? main.deployRemote;

    // Only a selected server triggers a /system/info/ comparison.
    Future<SystemInfo>? systemInfo;
    if (active != null && activeTarget != null && url.isNotEmpty) {
      systemInfo = services.fetchInfo(url)..ignore();
    }

    final info = SiteInfo(
      url: url,
      name: site.displayName,
      hasName: site.name.isNotEmpty,
      githubRepo: site.githubRepo,
      isComplete: site.isComplete,
      compareServer: systemInfo == null ? null : active?.name,
      systemInfo: systemInfo,
      repoStatus: repoPath == null
          ? null
          : (services.checkRepo(site.repoPath, deployRemote)..ignore()),
      localVersions:
          repoPath == null ? null : (services.readLocal(repoPath)..ignore()),
      repoPath: repoPath,
      devUrl: site.devUrl.isEmpty ? null : site.devUrl,
      devInfo: active != null && site.devUrl.isNotEmpty
          ? (services.fetchInfo(site.devUrl)..ignore())
          : null,
      upstreamTime: site.devUrl.isEmpty || repoPath == null
          ? null
          : (services.upstreamTime(repoPath)..ignore()),
      targets: site.targets,
      site: site,
      versionCheck: _versionFor(site, versionReport),
      onSelectedServer: active == null ? null : activeTarget != null,
    );
    info.repoStatus?.then((status) {
      final server = status.deployUrl == null
          ? null
          : KMyServerSite.fromRemoteUrl(status.deployUrl!);
      if (server != null) kmyserverSites[info] = server;
    }, onError: (_) {});

    return info;
  }

  void _showMessage(String text, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        action: action,
        // Flutter keeps a snack bar with an action visible until it is tapped
        // (persist defaults to action != null). Ours should always go away.
        persist: false,
        duration: Duration(seconds: action == null ? 4 : 8),
      ));
  }

  /// Saves the sites; a failure is shown, the list keeps the change.
  Future<void> _save() async {
    try {
      await services.settings.writeSettings(sites);
    } catch (e) {
      if (mounted) _showMessage('Could not save the sites: $e');
    }
  }

  /// One wizard for both ways of adding a site. The server pane preselects the
  /// template flow; the top bar and the empty list open it on an existing project.
  Future<void> _addSite(
      {AddSiteSource source = AddSiteSource.existing, Server? server}) async {
    final site = await showAddSiteDialog(
      context,
      servers: servers,
      server: server,
      source: source,
      run: services.run,
      pickFolder: services.pickFolder,
      exists: services.pathExists,
    );
    if (site == null || !mounted) return;

    setState(() {
      sites.add(site);
      siteInfos.add(_siteInfo(site));
    });
    await _save();
    _reloadHealth();
  }

  Future<void> _editSite(int index) async {
    final current = sites[index];
    final details = await showSiteDialog(context,
        site: current,
        pickFolder: services.pickFolder,
        listGitHubRepos: services.listGitHubRepos);
    if (details == null || !mounted) return;

    final site = Site(
      name: details.name,
      repoPath: details.repoPath,
      githubRepo: details.githubRepo,
      devUrl: details.devUrl,
      backupDb: details.backupDb,
      targets: current.targets,
    );
    setState(() {
      sites[index] = site;
      siteInfos[index] = _siteInfo(site);
    });
    await _save();
  }

  Future<void> _removeSite(int index) async {
    final site = sites[index];
    final info = siteInfos[index];

    setState(() {
      sites.removeAt(index);
      siteInfos.removeAt(index);
    });
    await _save();
    if (!mounted) return;

    _showMessage(
      'Removed ${info.name}',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () {
          if (!mounted) return;
          final at = index.clamp(0, sites.length);
          setState(() {
            sites.insert(at, site);
            siteInfos.insert(at, info);
          });
          _save();
        },
      ),
    );
  }

  Future<void> _moveSite(int from, int to) async {
    if (to == from) return;

    setState(() {
      sites.insert(to, sites.removeAt(from));
      siteInfos.insert(to, siteInfos.removeAt(from));
    });
    await _save();
  }

  /// Buttons for one project. Common actions stay in the collapsed row; the rest
  /// are shown when the row is expanded. The Open in… actions have their own menu.
  /// Checks every local project's committed `project_id` (read-only git calls).
  Future<void> _checkProjectIds() async {
    final checked = <String, ProjectIdStatus>{};
    for (final site in List.of(sites)) {
      try {
        final status = await services.projectIds.check(site);
        if (status != null) checked[site.repoPath] = status;
      } catch (_) {
        // A repository that cannot be read keeps no status: no badge, no fix.
      }
    }
    if (!mounted) return;
    setState(() => _projectIds = ProjectIdCheck.markDuplicates(checked));
  }

  ProjectIdStatus? _projectIdOf(SiteInfo info) {
    final repoPath = info.site?.repoPath;
    return repoPath == null ? null : _projectIds[repoPath];
  }

  /// Writes the GitHub `owner/repo` to `project_id` and commits only that file,
  /// after the user confirmed. Nothing is pushed.
  Future<void> _fixProjectId(SiteInfo info) async {
    final site = info.site;
    final status = _projectIdOf(info);
    final id = status?.expected;
    if (site == null || status == null || id == null) return;
    final repo = site.repoPath;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.fingerprint),
        title: Text('Fix the project id of ${info.name}?'),
        content: Text([
          status.message.split('\n').first,
          '',
          'This writes "$id" to ${Site.projectIdFileName} in $repo and commits '
              'only that file ("Add project_id $id"). Nothing is pushed; the next '
              'deploy carries it to the servers.',
        ].join('\n')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(true),
            icon: const Icon(Icons.check),
            label: const Text('Write and commit'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final error = await services.projectIds.fix(site, id);
    if (!mounted) return;
    _showMessage(error ?? 'Committed project_id $id in ${info.name}');
    await _checkProjectIds();
    if (!mounted) return;
    _refreshProject(info);
  }

  List<SiteRowAction> _siteActions(int index) {
    final info = siteInfos[index];
    final repoPath = info.repoPath;
    final healthServers = _healthServers;
    // A Plesk report can match a project, but only KMyServers have site actions.
    final matched =
        _matchedServers(info).where((entry) => entry.key.isKMyServer).toList();
    String label(String base, Server server) =>
        healthServers.length > 1 ? '$base on ${server.name}…' : '$base…';

    final actions = <SiteRowAction>[
      SiteRowAction(
        Icons.refresh,
        'Refresh project',
        info.refreshing ? null : () => _refreshProject(info),
      ),
      SiteRowAction(Icons.edit_outlined, 'Edit…', () => _editSite(index)),
      SiteRowAction(Icons.layers_outlined, 'Environments…',
          () => _editEnvironments(info)),
    ];

    // A missing or wrong committed project id can be fixed from the row itself.
    final projectId = _projectIdOf(info);
    if (projectId != null && projectId.fixable) {
      actions.insert(
          0,
          SiteRowAction(
              Icons.fingerprint, 'Fix project id…', () => _fixProjectId(info),
              prominent: true));
      actions.insert(
          1,
          SiteRowAction(Icons.fingerprint, 'Fix the project id…',
              () => _fixProjectId(info),
              place: SiteActionPlace.details, prominent: true));
    }

    // The most relevant server's two common actions stay in the collapsed row.
    if (matched.isNotEmpty) {
      final first = matched.first;
      actions.add(SiteRowAction(
        Icons.list_alt,
        label('Releases', first.key),
        () => _runServerAction(ServerAction.releases, first.key, first.value),
      ));
      actions.add(SiteRowAction(
        Icons.history,
        label('Roll back', first.key),
        () => _runServerAction(ServerAction.rollback, first.key, first.value),
      ));
    } else if (kmyserverSites[info] != null) {
      actions.add(SiteRowAction(
        Icons.history,
        'Roll back…',
        () => _rollback(info, kmyserverSites[info]!),
      ));
    }

    for (final (position, entry) in matched.indexed) {
      final server = entry.key;
      final health = entry.value;
      if (position > 0) {
        actions.add(SiteRowAction(
          Icons.list_alt,
          label('Releases', server),
          () => _runServerAction(ServerAction.releases, server, health),
          place: SiteActionPlace.details,
        ));
        actions.add(SiteRowAction(
          Icons.history,
          label('Roll back', server),
          () => _runServerAction(ServerAction.rollback, server, health),
          place: SiteActionPlace.details,
        ));
      }
      if (server.isKMyServer) {
        actions.add(SiteRowAction(
          Icons.manage_search,
          label('Log entries', server),
          () => _showLogEntries(server, health, null),
          place: SiteActionPlace.details,
          menu: healthServers.length > 1 ? 'Logs on ${server.name}' : 'Logs',
        ));
      }
      for (final log in ServerAction.logActions) {
        actions.add(SiteRowAction(
          _serverActionIcon(log),
          label(log.label, server),
          () => _runServerAction(log, server, health),
          place: SiteActionPlace.details,
          menu: healthServers.length > 1 ? 'Logs on ${server.name}' : 'Logs',
        ));
      }
      actions.add(SiteRowAction(
        Icons.key_outlined,
        label('Edit .env.local', server),
        () => _editEnv(server, health),
        place: SiteActionPlace.details,
      ));
      actions.add(SiteRowAction(
        Icons.delete_outline,
        'Remove site on ${server.name}…',
        () => _runServerAction(ServerAction.remove, server, health),
        place: SiteActionPlace.details,
        danger: true,
      ));
    }

    // Creating a site on a server is only offered for the selected one, and only
    // while this project is not there yet. Other servers keep their own actions.
    final selected = _active;
    SiteRowAction? deployToServer;
    if (repoPath != null &&
        selected != null &&
        selected.isKMyServer &&
        _health[selected.name] != null &&
        !matched.any((entry) => entry.key == selected) &&
        _targetForServer(info, selected) == null) {
      final headerLabel = 'Deploy this project to ${selected.name}…';
      void deploy() => _deployToServer(info, selected, null);
      // The row is dimmed because it has no environment here, so the way out is
      // visible both as a coloured header icon and as the first labelled action.
      // The two tooltips differ so both controls stay distinguishable in tests
      // and for screen readers.
      actions.add(SiteRowAction(Icons.rocket_launch, headerLabel, deploy,
          prominent: true));
      deployToServer = SiteRowAction(
        Icons.rocket_launch,
        'Deploy to ${selected.name}…',
        deploy,
        place: SiteActionPlace.details,
        prominent: true,
      );
    }

    if (deployToServer != null) actions.insert(0, deployToServer);

    actions.add(SiteRowAction(
      Icons.delete_outline,
      'Remove',
      () => _removeSite(index),
      place: SiteActionPlace.details,
      danger: true,
    ));
    return actions;
  }

  /// The only dropdown on a project row: open its environments or local tools.
  Widget _siteOpenInMenu(int index) {
    final info = siteInfos[index];

    return PopupMenuButton<Future<void> Function()>(
      tooltip: 'Open in…',
      icon: const Icon(Icons.open_in_new),
      onSelected: (open) => _runOpenAction(context, open),
      itemBuilder: (context) => [
        if (Site.urlError(info.url) == null)
          _menuItem(
              Icons.public, 'Open in browser', () => _launchUrl(info.url)),
        for (final target in info.targets.skip(1))
          if (Site.urlError(_targetUrl(target)) == null)
            _menuItem(
                Icons.public,
                'Open ${target.name} (${Uri.parse(_targetUrl(target)).host})',
                () => _launchUrl(_targetUrl(target))),
        if (info.devUrl != null)
          _menuItem(Icons.science_outlined, 'Open dev site',
              () => _launchUrl(info.devUrl!)),
        if (info.repoPath != null && services.openInTargets.isNotEmpty) ...[
          const PopupMenuDivider(),
          for (final (target, executable) in services.openInTargets)
            _menuItem(target.icon, target.label,
                () => target.open(executable, info.repoPath!)),
        ],
      ],
    );
  }

  /// Edits the site's shared/.env.local on a KMyServer (site-env show/save).
  Future<void> _editEnv(Server server, SiteHealth health) => showEnvEditorDialog(
        context,
        server: server,
        siteName: health.name,
        run: services.run,
        runInput: services.runInput,
      );

  void _showChanges(SiteInfo siteInfo) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ChangesScreen(
        title: siteInfo.name,
        changes: services.repoChanges(siteInfo.repoPath!),
      ),
    ));
  }

  Future<void> _deploy(SiteInfo siteInfo, RepoStatus status) async {
    final pushed = await showDeployDialog(
      context,
      siteName: siteInfo.name,
      repoPath: siteInfo.repoPath!,
      status: status,
      push: services.push,
    );

    // The deploy remote has the commits now.
    if (pushed && mounted) {
      loadInfos();
      _reloadHealth();
    }
  }

  Future<void> _rollback(SiteInfo siteInfo, KMyServerSite server) async {
    final rolledBack = await showRollbackDialog(
      context,
      siteName: siteInfo.name,
      site: server,
      rollback: services.rollback,
    );

    // The site reports the rollback as its newest deploy.
    if (rolledBack && mounted) {
      loadInfos();
      _reloadHealth();
    }
  }

  /// The active server: where all sites deploy, or each site's own remote.
  /// Sets the app-wide local backup folder offered by Deploy to server.
  Future<void> _editLocalBackupFolder() async {
    final controller = TextEditingController(text: localBackupFolder);
    final folder = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.folder_outlined),
        title: const Text('Local backup folder'),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: controller,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'Folder',
                  hintText: LocalDbBackups.defaultFolder,
                  helperText: 'Backups pulled from servers: '
                      '<host>/db/<date>/pg-<name>.dump',
                  helperMaxLines: 2,
                  suffixIcon: IconButton(
                    tooltip: 'Choose a folder',
                    icon: const Icon(Icons.folder_open),
                    onPressed: () async {
                      final picked = await services.pickFolder(
                          RepoStatus.expandHome(controller.text.trim()));
                      if (picked != null) controller.text = picked;
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (folder == null || !mounted) return;
    final value = folder.isEmpty ? LocalDbBackups.defaultFolder : folder;
    setState(() => localBackupFolder = value);
    await widget.preferences?.writeLocalBackupFolder(value);
  }

  Widget _serverMenu() {
    const manage = '\u0000manage';
    const backups = '\u0000backups';

    return PopupMenuButton<String>(
      tooltip: 'Switch the server the sites deploy to',
      onSelected: (value) {
        if (value == manage) {
          _manageServers();
        } else if (value == backups) {
          _editLocalBackupFolder();
        } else {
          _switchServer(value);
        }
      },
      itemBuilder: (context) => [
        CheckedPopupMenuItem(
          value: '',
          checked: activeServer.isEmpty,
          child: const Text("Each site's own deploy remote"),
        ),
        for (final server in servers)
          CheckedPopupMenuItem(
            value: server.name,
            checked: server.name == activeServer,
            child: Text('${server.name}  (remote ${server.remote})'),
          ),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: manage,
          child: ListTile(
            leading: Icon(Icons.edit_outlined),
            title: Text('Servers…'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        const PopupMenuItem(
          value: backups,
          child: ListTile(
            leading: Icon(Icons.folder_outlined),
            title: Text('Local backup folder…'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.dns_outlined),
            const SizedBox(width: 6),
            Text(_active?.name ?? 'Own remotes'),
            const Icon(Icons.arrow_drop_down),
          ],
        ),
      ),
    );
  }

  Widget _emptyState(BuildContext context) {
    final theme = Theme.of(context);

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.travel_explore,
              size: 64, color: theme.colorScheme.primary),
          const SizedBox(height: 16),
          Text('No projects yet', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          const Text('Add your Symfony projects to see their versions.'),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _addSite,
            icon: const Icon(Icons.add),
            label: const Text('Add site'),
          ),
        ],
      ),
    );
  }

  Future<void> _launchUrl(String uri) async {
    final Uri url = Uri.parse(uri);
    if (!await launchUrl(url)) {
      throw Exception('Could not launch $uri');
    }
  }

  Widget _statusPane(Server server) => ServerStatusPanel(
        server: server,
        report: _health[server.name]!,
        onReload: _reloadHealth,
        run: services.run,
        actions: server.isKMyServer ? ServerAction.serverActions : const [],
        onVmStarted: () => _reloadActiveData(refresh: true),
        updateDetails: ServerVersionDetails(
            report: versionReport, checking: versionChecking),
        phpUpdateAvailable: versionReport?.server?.phpUpdatesAvailable ?? false,
        // The version card lists the PHP candidates: check again once they are installed.
        onActionDone: (action) {
          if (action.id == ServerAction.phpUpdate.id) {
            _runVersionCheck(serverSwitch: true);
          }
        },
      );

  /// Sites that no local project matches (by `project_id` only) on the selected KMyServer,
  /// or on every KMyServer while none is selected. They are not listed as rows; the
  /// project list only names them in a note, which follows the server switch.
  Map<Server, List<SiteHealth>> get _unmatchedServerSites {
    final result = <Server, List<SiteHealth>>{};
    final active = _active;
    final shown = active == null
        ? servers.where((server) => server.isKMyServer)
        : [if (active.isKMyServer) active];
    for (final server in shown) {
      final seen = <String>{};
      for (final health in _siteHealth[server.name] ?? const <SiteHealth>[]) {
        if (siteInfos.any((info) => _matchesOn(server, info, health))) continue;
        final key = (health.projectId ?? health.domain).toLowerCase();
        if (!seen.add(key)) continue;
        result.putIfAbsent(server, () => []).add(health);
      }
    }
    return result;
  }

  /// "2 sites on Test VM have no local project: shop, starter"; null when every server site
  /// belongs to a project.
  Widget? _unmatchedNote(BuildContext context) {
    final unmatched = _unmatchedServerSites;
    if (unmatched.isEmpty) return null;
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.secondaryContainer,
      margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline,
                size: 18, color: theme.colorScheme.onSecondaryContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final entry in unmatched.entries)
                    SelectableText(
                      '${countLabel(entry.value.length, 'site')} on ${entry.key.name} '
                      '${entry.value.length == 1 ? 'has' : 'have'} no local project: '
                      '${entry.value.map((site) => site.name.isEmpty ? site.domain : site.name).join(', ')}',
                      style: TextStyle(
                          color: theme.colorScheme.onSecondaryContainer),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _versionSummary() =>
      VersionSummaryCard(report: versionReport, checking: versionChecking);

  Widget _siteList(BuildContext context) {
    final list = ReorderableListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 6),
      // The version/security check sits above the projects it covers; it does not move.
      header: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _versionSummary(),
            if (_unmatchedNote(context) case final Widget note?) note,
          ],
        ),
      ),
      // The handle on the left moves a project; the rest of the card stays clickable.
      buildDefaultDragHandles: false,
      itemCount: siteInfos.length,
      onReorderItem: (from, to) =>
          _moveSite(from, to.clamp(0, siteInfos.length - 1).toInt()),
      itemBuilder: (context, index) {
        final siteInfo = siteInfos[index];
        return SiteCard(
          // Stays with the site when it moves.
          key: ObjectKey(siteInfo),
          site: siteInfo,
          dragHandle: ReorderableDragStartListener(
            index: index,
            child: const MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: Tooltip(
                message: 'Drag to move the site',
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4),
                  child: Icon(Icons.drag_indicator, size: 20),
                ),
              ),
            ),
          ),
          actions: _siteActions(index),
          projectId: _projectIdOf(siteInfo),
          openInMenu: _siteOpenInMenu(index),
          onTap:
              siteInfo.repoPath == null ? null : () => _showChanges(siteInfo),
          onDeploy: siteInfo.repoPath == null
              ? null
              : (status) => _deploy(siteInfo, status),
          serverHealths: _cardHealths(siteInfo),
          localServerStatus: siteInfo.repoPath == null
              ? null
              : () => services.localServerStatus(siteInfo.repoPath!),
          onLocalServerAction: siteInfo.repoPath == null
              ? null
              : (action) => _runLocalServerAction(siteInfo, action),
        );
      },
    );

    // The summary card heads the list; each project's half of the check stays in
    // its row, collapsed as badges and expanded as full details.
    return siteInfos.isEmpty ? _emptyState(context) : list;
  }

  /// One view at a time, switched in the app bar: the project list with the version/security
  /// check on top, or the selected server's status (a message only without one).
  Widget _body(BuildContext context) {
    if (!loaded) return const Center(child: CircularProgressIndicator());
    if (view == MainView.projects) return _siteList(context);
    if (view == MainView.monitoring) return _monitoring(context);
    if (view == MainView.backups) return _backups();

    final server = _active;
    if (server == null ||
        !server.hasHealthCheck ||
        _health[server.name] == null) {
      return _noServerMessage(context, server);
    }
    return SingleChildScrollView(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: _statusPane(server),
        ),
      ),
    );
  }

  /// The selected KMyServer's history (server-metrics); Plesk servers have no collectors.
  Widget _monitoring(BuildContext context) {
    final server = _active;
    if (server == null || !server.isKMyServer) {
      final theme = Theme.of(context);
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.monitor_heart_outlined,
                size: 48, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(
              server == null
                  ? 'No server selected'
                  : '${server.name} has no monitoring',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              server == null
                  ? 'Choose a server in the server menu to see its history.'
                  : 'Monitoring needs a KMyServer with server-metrics installed.',
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      );
    }
    return MonitoringPanel(
      key: ValueKey('monitoring-${server.name}'),
      server: server,
      fetch: services.fetchServerMetrics,
    );
  }

  /// Every project's backups. They are linked by exact names only: the project's backup
  /// database name, its site on a server (by `project_id`) and its KMyServer git remotes.
  Widget _backups() {
    final server = _active;
    return BackupsPanel(
      folder: localBackupFolder,
      server: server != null && server.isKMyServer ? server : null,
      projects: [
        for (final info in siteInfos)
          BackupProject(title: info.name, names: {
            if (info.site?.backupDb case final String name?
                when name.isNotEmpty)
              name,
            for (final server in _healthServers)
              if (_healthFor(server, info)?.name case final String name?
                  when name.isNotEmpty)
                name,
          }),
      ],
      siteNames: _remoteSiteNames,
      scanLocal: services.scanLocalBackups,
      fetchServer: services.fetchServerBackups,
      fetchCloud: services.fetchCloudBackups,
    );
  }

  /// The KMyServer site names in each project's git remotes; they are known even when a
  /// server does not answer. A repository that cannot be read adds none.
  Future<Map<String, Set<String>>> _remoteSiteNames() async {
    final result = <String, Set<String>>{};
    await Future.wait([
      for (final info in siteInfos)
        if (info.repoPath case final String path?)
          () async {
            try {
              final remotes = await services.listRemotes(path);
              result.putIfAbsent(info.name, () => {}).addAll([
                for (final (_, url) in remotes)
                  if (KMyServerSite.fromRemoteUrl(url) case final site?)
                    site.name,
              ]);
            } catch (_) {}
          }(),
    ]);
    return result;
  }

  Widget _noServerMessage(BuildContext context, Server? server) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.dns_outlined,
              size: 48, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(
            server == null
                ? 'No server selected'
                : '${server.name} has no status check',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            server == null
                ? 'Choose a server in the server menu to see its status.'
                : 'Set up its SSH access in Servers… to see its status.',
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  /// Projects | Server. The Server button carries the active server's problem count, so a
  /// problem stays visible from the project list.
  Widget _viewSwitch() {
    final server = _active;
    final report = server == null ? null : _health[server.name];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: FutureBuilder<ServerHealth>(
        future: report,
        builder: (context, snapshot) {
          final problems = snapshot.data?.warnings.length ?? 0;
          // Labels only where they fit: from 800 px the app bar holds the icons alone.
          final labels = MediaQuery.sizeOf(context).width >= 1280;
          final serverTip = problems > 0
              ? '$problems ${problems == 1 ? 'problem' : 'problems'} on ${server!.name}'
              : 'Server';
          return SegmentedButton<MainView>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: MainView.projects,
                icon: const Icon(Icons.view_list_outlined),
                label: labels ? const Text('Projects') : null,
                tooltip: 'Projects',
              ),
              ButtonSegment(
                value: MainView.server,
                icon: Badge(
                  isLabelVisible: problems > 0,
                  label: Text('$problems'),
                  child: const Icon(Icons.dns_outlined),
                ),
                label: labels ? const Text('Server') : null,
                tooltip: serverTip,
              ),
              ButtonSegment(
                value: MainView.monitoring,
                icon: const Icon(Icons.monitor_heart_outlined),
                label: labels ? const Text('Monitoring') : null,
                tooltip: 'Monitoring',
              ),
              ButtonSegment(
                value: MainView.backups,
                icon: const Icon(Icons.backup_outlined),
                label: labels ? const Text('Backups') : null,
                tooltip: 'Backups',
              ),
            ],
            selected: {view},
            onSelectionChanged: (selected) =>
                setState(() => view = selected.single),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext ctx) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        title: AppVersionTitle(
          title: widget.title,
          buildStamp: widget.buildStamp,
        ),
        actions: [
          _viewSwitch(),
          _serverMenu(),
          if (switchingServer)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6),
              child: Tooltip(
                message: 'Switching server…',
                child: SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
          IconButton(
            // The add-site dialog offers both an existing project and a new site from the
            // template; the selected KMyServer is preselected for the new one.
            onPressed: () => _addSite(
                server: _active?.isKMyServer ?? false ? _active : null),
            tooltip: 'Add site',
            icon: const Icon(Icons.add),
          ),
          if (widget.onSwitchTheme != null)
            IconButton(
              onPressed: widget.onSwitchTheme,
              tooltip: themeModeButton(widget.themeMode).$2,
              icon: Icon(themeModeButton(widget.themeMode).$1),
            ),
          IconButton(
            onPressed: () => _reloadActiveData(refresh: true),
            tooltip: 'Refresh sites, server status and checks',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _body(ctx),
    );
  }
}

/// What the main window shows: the project list, the selected server's status, its
/// monitoring history or the projects' backups.
enum MainView { projects, server, monitoring, backups }
