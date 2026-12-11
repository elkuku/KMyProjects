/// The history from KMyServer's `server-metrics --json <range>`: sysstat samples (CPU, load,
/// memory, disk I/O and fill, network), vnstat traffic and the 5-minute HTTPS site checks.
library;

/// The time spans `server-metrics` knows; [arg] is passed to it unchanged.
enum MetricsRange {
  day('24h', '24 hours'),
  week('7d', '7 days'),
  month('30d', '30 days');

  final String arg;
  final String label;
  const MetricsRange(this.arg, this.label);
}

class ServerMetrics {
  final String range;
  final DateTime? generatedAt;
  final Duration step;
  final int? cpus;
  final MetricsCollectors collectors;
  final List<MetricPoint> points;
  final TrafficHistory traffic;
  final List<SiteMetrics> sites;

  const ServerMetrics({
    this.range = '24h',
    this.generatedAt,
    this.step = const Duration(minutes: 10),
    this.cpus,
    this.collectors = const MetricsCollectors(),
    this.points = const [],
    this.traffic = const TrafficHistory(),
    this.sites = const [],
  });

  factory ServerMetrics.fromJson(Map<String, dynamic> json) {
    final system = _map(json['system']);
    return ServerMetrics(
      range: json['range'] is String ? json['range'] as String : '24h',
      generatedAt: DateTime.tryParse('${json['generatedAt'] ?? ''}'),
      step: Duration(seconds: _int(json['step']) ?? 600),
      cpus: _int(system['cpus']),
      collectors: MetricsCollectors.fromJson(_map(json['collectors'])),
      points: _list(system['points']).map(MetricPoint.fromJson).toList(),
      traffic: TrafficHistory.fromJson(_map(json['traffic'])),
      sites: _list(json['sites']).map(SiteMetrics.fromJson).toList(),
    );
  }

  /// Mount points seen in any sample, "/" first.
  List<String> get mounts {
    final mounts = {for (final point in points) ...point.filesystems.keys}
        .toList()
      ..sort((a, b) => a == '/' ? -1 : (b == '/' ? 1 : a.compareTo(b)));
    return mounts;
  }
}

class MetricsCollectors {
  final bool sysstat;
  final bool vnstat;
  final bool probes;

  const MetricsCollectors(
      {this.sysstat = false, this.vnstat = false, this.probes = false});

  factory MetricsCollectors.fromJson(Map<String, dynamic> json) =>
      MetricsCollectors(
        sysstat: json['sysstat'] == true,
        vnstat: json['vnstat'] == true,
        probes: json['probes'] == true,
      );
}

/// One sysstat sample, or the average of a bucket for 7 and 30 days. Rates are kB/s.
class MetricPoint {
  final DateTime time;
  final double? cpuUser;
  final double? cpuSystem;
  final double? cpuIowait;
  final double? load1;
  final double? load5;
  final double? load15;
  final double? memUsedPct;
  final double? diskReadKBs;
  final double? diskWriteKBs;
  final double? netRxKBs;
  final double? netTxKBs;
  final Map<String, double> filesystems;

  const MetricPoint({
    required this.time,
    this.cpuUser,
    this.cpuSystem,
    this.cpuIowait,
    this.load1,
    this.load5,
    this.load15,
    this.memUsedPct,
    this.diskReadKBs,
    this.diskWriteKBs,
    this.netRxKBs,
    this.netTxKBs,
    this.filesystems = const {},
  });

  factory MetricPoint.fromJson(Map<String, dynamic> json) => MetricPoint(
        time: _time(json['t']),
        cpuUser: _double(json['cpuUser']),
        cpuSystem: _double(json['cpuSystem']),
        cpuIowait: _double(json['cpuIowait']),
        load1: _double(json['load1']),
        load5: _double(json['load5']),
        load15: _double(json['load15']),
        memUsedPct: _double(json['memUsedPct']),
        diskReadKBs: _double(json['diskReadKBs']),
        diskWriteKBs: _double(json['diskWriteKBs']),
        netRxKBs: _double(json['netRxKBs']),
        netTxKBs: _double(json['netTxKBs']),
        filesystems: {
          for (final entry in _map(json['fs']).entries)
            if (_double(entry.value) case final double value) entry.key: value,
        },
      );

  /// User + system + iowait: the busy share of all CPUs.
  double? get cpuBusy =>
      cpuUser == null && cpuSystem == null && cpuIowait == null
          ? null
          : (cpuUser ?? 0) + (cpuSystem ?? 0) + (cpuIowait ?? 0);
}

/// vnstat totals in bytes, summed over every interface but lo.
class TrafficHistory {
  final List<String> interfaces;
  final List<TrafficPoint> hours;
  final List<TrafficPoint> days;
  final List<TrafficPoint> months;

  const TrafficHistory({
    this.interfaces = const [],
    this.hours = const [],
    this.days = const [],
    this.months = const [],
  });

  factory TrafficHistory.fromJson(Map<String, dynamic> json) => TrafficHistory(
        interfaces: json['interfaces'] is List
            ? (json['interfaces'] as List).whereType<String>().toList()
            : const [],
        hours: _list(json['hours']).map(TrafficPoint.fromJson).toList(),
        days: _list(json['days']).map(TrafficPoint.fromJson).toList(),
        months: _list(json['months']).map(TrafficPoint.fromJson).toList(),
      );
}

class TrafficPoint {
  final DateTime time;
  final int rx;
  final int tx;

  const TrafficPoint({required this.time, this.rx = 0, this.tx = 0});

  factory TrafficPoint.fromJson(Map<String, dynamic> json) => TrafficPoint(
        time: _time(json['t']),
        rx: _int(json['rx']) ?? 0,
        tx: _int(json['tx']) ?? 0,
      );
}

/// The HTTPS checks of one site. A check counts as up with a 2xx or 3xx answer.
class SiteMetrics {
  final String name;
  final String domain;
  final int checks;
  final double? uptimePct;
  final double? avgMs;
  final SiteCheck? last;
  final List<SitePoint> points;

  const SiteMetrics({
    required this.name,
    this.domain = '',
    this.checks = 0,
    this.uptimePct,
    this.avgMs,
    this.last,
    this.points = const [],
  });

  factory SiteMetrics.fromJson(Map<String, dynamic> json) => SiteMetrics(
        name: '${json['name'] ?? ''}',
        domain: '${json['domain'] ?? ''}',
        checks: _int(json['checks']) ?? 0,
        uptimePct: _double(json['uptimePct']),
        avgMs: _double(json['avgMs']),
        last: json['last'] is Map<String, dynamic>
            ? SiteCheck.fromJson(json['last'] as Map<String, dynamic>)
            : null,
        points: _list(json['points']).map(SitePoint.fromJson).toList(),
      );

  int get failed => points.fold(0, (sum, point) => sum + point.failed);
}

class SiteCheck {
  final DateTime time;
  final int code;
  final int ms;

  const SiteCheck({required this.time, required this.code, required this.ms});

  factory SiteCheck.fromJson(Map<String, dynamic> json) => SiteCheck(
        time: _time(json['t']),
        code: _int(json['code']) ?? 0,
        ms: _int(json['ms']) ?? 0,
      );

  bool get up => code >= 200 && code < 400;
}

/// A bucket of checks: the average time of those that answered, and how many failed.
class SitePoint {
  final DateTime time;
  final double? ms;
  final int failed;

  const SitePoint({required this.time, this.ms, this.failed = 0});

  factory SitePoint.fromJson(Map<String, dynamic> json) => SitePoint(
        time: _time(json['t']),
        ms: _double(json['ms']),
        failed: _int(json['failed']) ?? 0,
      );
}

/// "1.2 GB" for a byte count, in powers of 1024 like vnstat.
String formatBytes(num bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final digits = unit == 0 || value >= 100 ? 0 : (value >= 10 ? 1 : 2);
  return '${value.toStringAsFixed(digits)} ${units[unit]}';
}

/// "12.3 kB/s", "1.4 MB/s" for a rate in kB/s.
String formatRate(double kBs) => kBs >= 1024
    ? '${(kBs / 1024).toStringAsFixed(1)} MB/s'
    : '${kBs.toStringAsFixed(1)} kB/s';

Map<String, dynamic> _map(Object? value) =>
    value is Map<String, dynamic> ? value : const {};

List<Map<String, dynamic>> _list(Object? value) =>
    value is List ? value.whereType<Map<String, dynamic>>().toList() : const [];

double? _double(Object? value) => value is num ? value.toDouble() : null;

int? _int(Object? value) => value is num ? value.round() : null;

DateTime _time(Object? value) => DateTime.fromMillisecondsSinceEpoch(
    ((value is num ? value : 0) * 1000).round(),
    isUtc: true);
