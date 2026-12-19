import 'site.dart' show Site;

/// The read-only report from `server-health --json` (schema 1).
///
/// [problems] is the number of lines the text report marks with `!!`; [warnings] expands those
/// into readable messages for the status page (a site can have several reasons on one line).
class ServerHealth {
  final int schema;
  final DateTime? generatedAt;
  final String host;
  final int problems;
  final SystemHealth system;
  final List<ServiceHealth> services;
  final List<String> failedUnits;
  final List<DiskHealth> disk;
  final MemoryHealth memory;
  final UpdatesHealth updates;
  final SecurityHealth security;
  final BackupHealth backup;
  final MailHealth mail;
  final List<SiteHealth> sites;

  /// `kmyserver` (default for older reports) or `plesk`.
  final String source;

  /// The first lines of `plesk version`, when this is a Plesk report.
  final String pleskVersion;

  /// Informational Plesk panel log errors; they are not counted as problems.
  final List<String> panelErrors;

  const ServerHealth({
    required this.schema,
    required this.generatedAt,
    required this.host,
    required this.problems,
    required this.system,
    required this.services,
    required this.failedUnits,
    required this.disk,
    required this.memory,
    required this.updates,
    required this.security,
    required this.backup,
    required this.mail,
    required this.sites,
    this.source = 'kmyserver',
    this.pleskVersion = '',
    this.panelErrors = const [],
  });

  factory ServerHealth.fromJson(Map<String, dynamic> json) {
    final schema = _int(json['schema']);
    if (schema != 1) {
      throw FormatException('Unknown server-health schema: $schema');
    }

    return ServerHealth(
      schema: schema,
      generatedAt: _date(json['generatedAt']),
      host: _string(json['host']),
      problems: _int(json['problems']),
      system: SystemHealth.fromJson(_map(json['system'])),
      services: [
        for (final value in _list(json['services']))
          ServiceHealth.fromJson(_map(value)),
      ],
      failedUnits: _strings(json['failedUnits']),
      disk: [
        for (final value in _list(json['disk']))
          DiskHealth.fromJson(_map(value)),
      ],
      memory: MemoryHealth.fromJson(_map(json['memory'])),
      updates: UpdatesHealth.fromJson(_map(json['updates'])),
      security: SecurityHealth.fromJson(_map(json['security'])),
      backup: BackupHealth.fromJson(_map(json['backup'])),
      mail: MailHealth.fromJson(_map(json['mail'])),
      sites: [
        for (final value in _list(json['sites']))
          SiteHealth.fromJson(_map(value)),
      ],
      source: _string(json['source']).isEmpty
          ? 'kmyserver'
          : _string(json['source']),
      pleskVersion: _string(json['pleskVersion']),
      panelErrors: _strings(json['panelErrors']),
    );
  }

  /// Everything that needs attention, ready to show at the top of the page.
  List<String> get warnings => [
        if (system.rebootRequired) 'Reboot required',
        for (final unit in failedUnits) 'Failed unit: $unit',
        for (final service in services)
          if (!service.ok) '${service.name} is ${service.state}',
        for (final entry in disk)
          if (entry.percent >= 85) '${entry.mount} is ${entry.percent}% full',
        if (backup.supported && !backup.ok)
          backup.lastOk.isEmpty
              ? 'No backup yet'
              : 'Backup stale since ${backup.lastOk}',
        if (mail.supported && !mail.configured) 'No outgoing mail configured',
        if (mail.supported && mail.configured && !mail.ok) 'Last mail failed',
        for (final site in sites)
          for (final reason in site.problems) '${site.domain}: $reason',
      ];

  bool get isPlesk => source == 'plesk';
}

class SystemHealth {
  final String os;
  final String kernel;
  final String uptime;
  final bool rebootRequired;
  final List<String> rebootPackages;

  const SystemHealth({
    required this.os,
    required this.kernel,
    required this.uptime,
    required this.rebootRequired,
    required this.rebootPackages,
  });

  factory SystemHealth.fromJson(Map<String, dynamic> json) => SystemHealth(
        os: _string(json['os']),
        kernel: _string(json['kernel']),
        uptime: _string(json['uptime']),
        rebootRequired: _bool(json['rebootRequired']),
        rebootPackages: _strings(json['rebootPackages']),
      );
}

class ServiceHealth {
  final String name;
  final String state;
  final bool ok;

  const ServiceHealth(
      {required this.name, required this.state, required this.ok});

  factory ServiceHealth.fromJson(Map<String, dynamic> json) => ServiceHealth(
        name: _string(json['name']),
        state: _string(json['state']),
        ok: _bool(json['ok']),
      );
}

class DiskHealth {
  final String mount;
  final String size;
  final String used;
  final String available;
  final int percent;

  const DiskHealth({
    required this.mount,
    required this.size,
    required this.used,
    required this.available,
    required this.percent,
  });

  factory DiskHealth.fromJson(Map<String, dynamic> json) => DiskHealth(
        mount: _string(json['mount']),
        size: _string(json['size']),
        used: _string(json['used']),
        available: _string(json['available']),
        percent: _int(json['percent']),
      );
}

class MemoryHealth {
  final String total;
  final String used;

  const MemoryHealth({required this.total, required this.used});

  factory MemoryHealth.fromJson(Map<String, dynamic> json) =>
      MemoryHealth(total: _string(json['total']), used: _string(json['used']));

  /// Used memory in percent of total, from free -h's "921Mi" and "3.8Gi"; null when a
  /// value cannot be read.
  int? get percent {
    final usedBytes = parseSize(used);
    final totalBytes = parseSize(total);
    if (usedBytes == null || totalBytes == null || totalBytes <= 0) return null;
    return (usedBytes * 100 / totalBytes).round().clamp(0, 100);
  }
}

/// Bytes of a human-readable size as free -h and df -h print it: "921Mi", "3.8Gi", "118G",
/// "512K", "0B". Units are powers of 1024 either way; null for anything else.
double? parseSize(String value) {
  final match = RegExp(r'^\s*([0-9]+(?:[.,][0-9]+)?)\s*([BKMGTP]?)i?B?\s*$',
          caseSensitive: false)
      .firstMatch(value);
  if (match == null) return null;
  final number = double.parse(match.group(1)!.replaceAll(',', '.'));
  const units = 'BKMGTP';
  final unit = match.group(2)!.toUpperCase();
  final power = unit.isEmpty ? 0 : units.indexOf(unit);
  return number * (1 << (10 * power)).toDouble();
}

class UpdatesHealth {
  final int pending;
  final String lastUnattended;
  final bool supported;

  const UpdatesHealth({
    required this.pending,
    required this.lastUnattended,
    this.supported = true,
  });

  factory UpdatesHealth.fromJson(Map<String, dynamic> json) => UpdatesHealth(
        pending: _int(json['pending']),
        lastUnattended: _string(json['lastUnattended']),
        supported:
            json.containsKey('supported') ? _bool(json['supported']) : true,
      );
}

class SecurityHealth {
  final int bannedNow;
  final int bannedTotal;
  final List<int> listening;
  final List<int> firewall;

  /// Per-jail details and recent log events; null when the server's
  /// server-health is older than the fail2ban details.
  final Fail2banHealth? fail2ban;

  /// Attack summary of the last 24 h; null from an older server-health.
  final AttackSummary? attacks;

  /// The address the report was read from (this app's SSH connection); empty from an older
  /// server-health.
  final String viewerIp;

  /// ISO country code per IP, from the server's local DB-IP Lite database (bin/geoip-update);
  /// IPs it does not know are missing.
  final Map<String, String> countries;

  /// The DB-IP Lite release the countries come from ("2026-12"); empty without a database.
  final String geoipMonth;
  final bool supported;

  const SecurityHealth({
    required this.bannedNow,
    required this.bannedTotal,
    required this.listening,
    required this.firewall,
    this.fail2ban,
    this.attacks,
    this.viewerIp = '',
    this.countries = const {},
    this.geoipMonth = '',
    this.supported = true,
  });

  /// Whether [ip] is the address this app reads the server from.
  bool isViewer(String ip) => viewerIp.isNotEmpty && ip == viewerIp;

  /// Logins from an IP new in these 24 h, without this app's own address: those are you.
  List<SshLogin> get warnedLogins => [
        for (final login in attacks?.newIpLogins ?? const <SshLogin>[])
          if (!isViewer(login.ip)) login,
      ];

  factory SecurityHealth.fromJson(Map<String, dynamic> json) => SecurityHealth(
        bannedNow: _int(json['bannedNow']),
        bannedTotal: _int(json['bannedTotal']),
        listening: _ints(json['listening']),
        firewall: _ints(json['firewall']),
        fail2ban: json['fail2ban'] is Map
            ? Fail2banHealth.fromJson(_map(json['fail2ban']))
            : null,
        attacks: json['attacks'] is Map && _map(json['attacks']).isNotEmpty
            ? AttackSummary.fromJson(_map(json['attacks']))
            : null,
        viewerIp: _string(json['viewerIp']),
        countries: {
          for (final entry in _map(json['countries']).entries)
            if (entry.value is String) entry.key: entry.value as String,
        },
        geoipMonth: _string(_map(json['geoip'])['month']),
        supported:
            json.containsKey('supported') ? _bool(json['supported']) : true,
      );
}

/// server-health's "attacks": failed SSH logins, logins, bans and web probes of the last 24 h.
class AttackSummary {
  final String since;
  final int sshFailed;
  final int sshFailedIps;
  final List<CountedItem> sshTopSources;
  final int bans;
  final List<SshLogin> logins;
  final int webErrors;
  final int webProbes;
  final List<SiteProbes> sites;
  final List<CountedItem> topPaths;
  final List<CountedItem> webTopSources;

  const AttackSummary({
    this.since = '',
    this.sshFailed = 0,
    this.sshFailedIps = 0,
    this.sshTopSources = const [],
    this.bans = 0,
    this.logins = const [],
    this.webErrors = 0,
    this.webProbes = 0,
    this.sites = const [],
    this.topPaths = const [],
    this.webTopSources = const [],
  });

  factory AttackSummary.fromJson(Map<String, dynamic> json) => AttackSummary(
        since: _string(json['since']),
        sshFailed: _int(json['sshFailed']),
        sshFailedIps: _int(json['sshFailedIps']),
        sshTopSources: CountedItem.list(json['sshTopSources'], 'ip'),
        bans: _int(json['bans']),
        logins: [
          for (final value in _list(json['logins']))
            SshLogin.fromJson(_map(value)),
        ],
        webErrors: _int(json['webErrors']),
        webProbes: _int(json['webProbes']),
        sites: [
          for (final value in _list(json['sites']))
            SiteProbes.fromJson(_map(value)),
        ],
        topPaths: CountedItem.list(json['topPaths'], 'path'),
        webTopSources: CountedItem.list(json['webTopSources'], 'ip'),
      );

  /// Logins from an IP the server first saw in these 24 h (login-alert also sent an alert).
  List<SshLogin> get newIpLogins => [
        for (final login in logins)
          if (login.newIp) login,
      ];
}

/// An IP or a path with how often it was seen.
class CountedItem {
  final String value;
  final int count;

  const CountedItem(this.value, this.count);

  static List<CountedItem> list(Object? json, String key) => [
        for (final item in _list(json))
          CountedItem(_string(_map(item)[key]), _int(_map(item)['count'])),
      ];
}

class SshLogin {
  final String user;
  final String ip;
  final int count;
  final String last;
  final List<String> methods;
  final bool newIp;

  const SshLogin({
    required this.user,
    required this.ip,
    this.count = 1,
    this.last = '',
    this.methods = const [],
    this.newIp = false,
  });

  factory SshLogin.fromJson(Map<String, dynamic> json) => SshLogin(
        user: _string(json['user']),
        ip: _string(json['ip']),
        count: _int(json['count'], 1),
        last: _string(json['last']),
        methods: _strings(json['methods']),
        newIp: _bool(json['newIp']),
      );
}

class SiteProbes {
  final String site;
  final int errors;
  final int probes;

  const SiteProbes({required this.site, this.errors = 0, this.probes = 0});

  factory SiteProbes.fromJson(Map<String, dynamic> json) => SiteProbes(
        site: _string(json['site']),
        errors: _int(json['errors']),
        probes: _int(json['probes']),
      );
}

class Fail2banHealth {
  final String version;
  final List<Fail2banJail> jails;

  /// The newest Found/Ban/Unban lines of fail2ban.log, oldest first.
  final List<Fail2banEvent> events;

  const Fail2banHealth({
    required this.version,
    required this.jails,
    required this.events,
  });

  factory Fail2banHealth.fromJson(Map<String, dynamic> json) => Fail2banHealth(
        version: _string(json['version']),
        jails: [
          for (final value in _list(json['jails']))
            Fail2banJail.fromJson(_map(value)),
        ],
        events: [
          for (final value in _list(json['events']))
            Fail2banEvent.fromJson(_map(value)),
        ],
      );
}

class Fail2banJail {
  final String name;
  final int currentlyFailed;
  final int totalFailed;
  final int bannedNow;
  final int bannedTotal;

  /// Seconds; null when fail2ban did not report them.
  final int? bantime;
  final int? findtime;
  final int? maxretry;
  final List<String> banned;

  const Fail2banJail({
    required this.name,
    required this.currentlyFailed,
    required this.totalFailed,
    required this.bannedNow,
    required this.bannedTotal,
    this.bantime,
    this.findtime,
    this.maxretry,
    this.banned = const [],
  });

  factory Fail2banJail.fromJson(Map<String, dynamic> json) => Fail2banJail(
        name: _string(json['name']),
        currentlyFailed: _int(json['currentlyFailed']),
        totalFailed: _int(json['totalFailed']),
        bannedNow: _int(json['bannedNow']),
        bannedTotal: _int(json['bannedTotal']),
        bantime: _intOrNull(json['bantime']),
        findtime: _intOrNull(json['findtime']),
        maxretry: _intOrNull(json['maxretry']),
        banned: _strings(json['banned']),
      );
}

class Fail2banEvent {
  final String time;
  final String jail;

  /// Found, Ban, Unban, Restore Ban or Increase Ban.
  final String action;
  final String ip;

  const Fail2banEvent({
    required this.time,
    required this.jail,
    required this.action,
    required this.ip,
  });

  factory Fail2banEvent.fromJson(Map<String, dynamic> json) => Fail2banEvent(
        time: _string(json['time']),
        jail: _string(json['jail']),
        action: _string(json['action']),
        ip: _string(json['ip']),
      );

  bool get isBan => action.contains('Ban') && action != 'Unban';
}

class BackupHealth {
  final bool ok;
  final String lastOk;
  final int ageHours;
  final int sets;
  final bool supported;

  const BackupHealth({
    required this.ok,
    required this.lastOk,
    required this.ageHours,
    required this.sets,
    this.supported = true,
  });

  factory BackupHealth.fromJson(Map<String, dynamic> json) => BackupHealth(
        ok: _bool(json['ok']),
        lastOk: _string(json['lastOk']),
        ageHours: _int(json['ageHours']),
        sets: _int(json['sets']),
        supported:
            json.containsKey('supported') ? _bool(json['supported']) : true,
      );
}

class MailHealth {
  final bool configured;
  final bool ok;
  final String last;
  final bool supported;

  const MailHealth({
    required this.configured,
    required this.ok,
    required this.last,
    this.supported = true,
  });

  factory MailHealth.fromJson(Map<String, dynamic> json) => MailHealth(
        configured: _bool(json['configured']),
        ok: _bool(json['ok']),
        last: _string(json['last']),
        supported:
            json.containsKey('supported') ? _bool(json['supported']) : true,
      );
}

class SiteHealth {
  /// The site user / folder name; older reports only had the domain, so fall back to its label.
  final String name;
  final String domain;
  final int http;
  final int? certificateDays;
  final String issuer;
  final String release;
  final String revision;
  final DeployHealth deploy;
  final int critical24h;
  final String? lastCritical;

  /// The newest CRITICALs of the last 24 h (at most 20), newest first; empty from an
  /// older server-health, which only sent [lastCritical].
  final List<CriticalEntry> criticals;
  final List<String> problems;

  /// The public stable `owner/repo` project id reported for this site (`project_id`,
  /// e.g. from the committed file exposed at `/system/info/` or read by
  /// `server-health`); null when missing, empty, or not exactly `owner/repo`.
  /// Matching a project to a server site uses only this id, never name/domain.
  final String? projectId;

  /// Disk use of the site's folder and its database; null from an older server-health.
  final SiteStorage? storage;

  const SiteHealth({
    required this.name,
    required this.domain,
    required this.http,
    required this.certificateDays,
    required this.issuer,
    required this.release,
    required this.revision,
    required this.deploy,
    required this.critical24h,
    required this.lastCritical,
    required this.problems,
    this.criticals = const [],
    this.projectId,
    this.storage,
  });

  factory SiteHealth.fromJson(Map<String, dynamic> json) {
    final cert = _map(json['certificate']);
    final last = _string(json['lastCritical']);
    final domain = _string(json['domain']);
    final name = _string(json['name']);
    return SiteHealth(
      name: name.isEmpty ? domain.split('.').first : name,
      domain: domain,
      http: _int(json['http']),
      certificateDays: _intOrNull(cert['days']),
      issuer: _string(cert['issuer']),
      release: _string(json['release']),
      revision: _string(json['revision']),
      deploy: DeployHealth.fromJson(_map(json['deploy'])),
      critical24h: _int(json['critical24h']),
      lastCritical: last.isEmpty ? null : last,
      criticals: [
        for (final entry in _list(json['criticals']))
          if (CriticalEntry.fromJson(_map(entry)) case final e
              when e.text.isNotEmpty)
            e,
      ],
      problems: _strings(json['problems']),
      // `project_id` snake_case from server-health; reject empty/invalid ids.
      projectId: Site.normalizeProjectId(_string(json['project_id'])) ??
          Site.normalizeProjectId(_string(json['projectId'])),
      storage: json['storage'] is Map
          ? SiteStorage.fromJson(_map(json['storage']))
          : null,
    );
  }
}

/// A site's disk use on the server (`/srv/sites/<name>`, in disk blocks) and its
/// PostgreSQL database size, all in bytes.
class SiteStorage {
  final int totalBytes;
  final int releasesBytes;
  final int currentReleaseBytes;
  final int sharedBytes;
  final int repoBytes;
  final int releaseCount;

  /// `KEEP_RELEASES` of the site: site-deploy removes older releases after a deploy.
  final int keepReleases;

  /// Null when the site has no database.
  final int? databaseBytes;

  const SiteStorage({
    required this.totalBytes,
    required this.releasesBytes,
    required this.currentReleaseBytes,
    required this.sharedBytes,
    required this.repoBytes,
    required this.releaseCount,
    required this.keepReleases,
    required this.databaseBytes,
  });

  factory SiteStorage.fromJson(Map<String, dynamic> json) => SiteStorage(
        totalBytes: _int(json['totalBytes']),
        releasesBytes: _int(json['releasesBytes']),
        currentReleaseBytes: _int(json['currentReleaseBytes']),
        sharedBytes: _int(json['sharedBytes']),
        repoBytes: _int(json['repoBytes']),
        releaseCount: _int(json['releaseCount']),
        keepReleases: _int(json['keepReleases']),
        databaseBytes: _intOrNull(json['databaseBytes']),
      );

  /// More releases than the site keeps: they go with its next deploy.
  bool get extraReleases => keepReleases > 0 && releaseCount > keepReleases;
}

/// One CRITICAL log entry: [time] is `YYYY-MM-DDTHH:MM:SS`, [text] the whole entry in
/// Monolog's plain line shape (`[datetime] channel.CRITICAL: message (Exception at file:line)`).
class CriticalEntry {
  final String time;
  final String text;

  const CriticalEntry({required this.time, required this.text});

  factory CriticalEntry.fromJson(Map<String, dynamic> json) =>
      CriticalEntry(time: _string(json['time']), text: _string(json['text']));
}

class DeployHealth {
  final String state;
  final String when;

  const DeployHealth({required this.state, required this.when});

  factory DeployHealth.fromJson(Map<String, dynamic> json) =>
      DeployHealth(state: _string(json['state']), when: _string(json['when']));

  bool get failed => state == 'failed';
}

Map<String, dynamic> _map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

List<Object?> _list(Object? value) =>
    value is List ? List<Object?>.from(value) : <Object?>[];

String _string(Object? value) => value is String ? value : '';

int _int(Object? value, [int fallback = 0]) {
  if (value is num) return value.toInt();
  return int.tryParse(_string(value)) ?? fallback;
}

int? _intOrNull(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse(_string(value));
}

bool _bool(Object? value) => value == true;

List<String> _strings(Object? value) => _list(value).map(_string).toList();

List<int> _ints(Object? value) => [
      for (final item in _list(value)) _int(item),
    ];

DateTime? _date(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;
