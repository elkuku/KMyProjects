import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../support/server.dart';
import '../support/server_api.dart';
import '../support/server_metrics.dart';

/// The third main view: a KMyServer's history from `server-metrics` (sysstat, vnstat and the
/// 5-minute site checks) as charts, for 24 hours, 7 or 30 days. Read-only.
class MonitoringPanel extends StatefulWidget {
  final Server server;
  final FetchServerMetrics fetch;

  /// How often the data reloads on its own while the panel is on screen. The panel only exists
  /// while the Monitoring view is selected, and a hidden or minimized window skips the reload.
  final Duration refreshInterval;

  const MonitoringPanel({
    super.key,
    required this.server,
    required this.fetch,
    this.refreshInterval = const Duration(minutes: 1),
  });

  /// From this width on the cards stand in two columns.
  static const twoColumnWidth = 760.0;

  @override
  State<MonitoringPanel> createState() => _MonitoringPanelState();
}

class _MonitoringPanelState extends State<MonitoringPanel> {
  MetricsRange range = MetricsRange.day;
  late Future<ServerMetrics> metrics;
  Timer? _timer;
  AppLifecycleListener? _lifecycle;
  bool _busy = false;
  bool _missedTick = false;

  @override
  void initState() {
    super.initState();
    metrics = _fetch();
    _timer = Timer.periodic(widget.refreshInterval, (_) => _autoRefresh());
    // Back on screen after being hidden: reload at once if a tick was skipped meanwhile.
    _lifecycle = AppLifecycleListener(onShow: () {
      if (_missedTick) _autoRefresh();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle?.dispose();
    super.dispose();
  }

  /// The window counts as visible while focused (resumed) or merely unfocused (inactive).
  bool get _windowVisible {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null ||
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
  }

  void _autoRefresh() {
    if (!mounted || _busy) return;
    if (!_windowVisible) {
      _missedTick = true;
      return;
    }
    _load();
  }

  Future<ServerMetrics> _fetch() {
    _busy = true;
    _missedTick = false;
    return widget.fetch(widget.server, range).whenComplete(() => _busy = false);
  }

  @override
  void didUpdateWidget(MonitoringPanel old) {
    super.didUpdateWidget(old);
    if (old.server.name != widget.server.name) _load();
  }

  void _load() {
    final next = _fetch();
    setState(() {
      metrics = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: FutureBuilder<ServerMetrics>(
            future: metrics,
            builder: (context, snapshot) {
              final data = snapshot.data;
              final loading = snapshot.connectionState != ConnectionState.done;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Monitoring · ${widget.server.name}',
                                style: theme.textTheme.titleLarge),
                            Text(
                              data?.generatedAt == null
                                  ? 'Refreshes every ${_intervalLabel(widget.refreshInterval)}'
                                      ' · sysstat every 10 min · sites every 5 min'
                                  : 'Updated ${clockTime(data!.generatedAt!)}'
                                      ' · refreshes every ${_intervalLabel(widget.refreshInterval)}'
                                      ' · sysstat every 10 min · sites every 5 min',
                              style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SegmentedButton<MetricsRange>(
                              showSelectedIcon: false,
                              segments: [
                                for (final option in MetricsRange.values)
                                  ButtonSegment(
                                      value: option, label: Text(option.label)),
                              ],
                              selected: {range},
                              onSelectionChanged: (selected) {
                                range = selected.single;
                                _load();
                              },
                            ),
                            const SizedBox(width: 4),
                            loading
                                ? const Padding(
                                    padding: EdgeInsets.all(12),
                                    child: SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    ),
                                  )
                                : IconButton(
                                    onPressed: _load,
                                    tooltip: 'Reload the monitoring data',
                                    icon: const Icon(Icons.refresh),
                                  ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (snapshot.hasError && !loading)
                    _ErrorCard(error: snapshot.error!)
                  else if (data == null)
                    const Padding(
                      padding: EdgeInsets.all(48),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else
                    MetricsReport(metrics: data),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// "minute", "2 min" or "30 s" for the header line.
String _intervalLabel(Duration d) {
  if (d == const Duration(minutes: 1)) return 'minute';
  if (d.inSeconds % 60 == 0) return '${d.inMinutes} min';
  return '${d.inSeconds} s';
}

class _ErrorCard extends StatelessWidget {
  final Object error;
  const _ErrorCard({required this.error});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = '$error'.replaceFirst('Exception: ', '');
    final missing = text.contains('server-metrics') &&
        (text.contains('not found') || text.contains('exit 127'));
    return Card(
      color: colors.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              missing
                  ? 'server-metrics is not installed on this server'
                  : 'Could not read the monitoring data',
              style: TextStyle(
                  fontWeight: FontWeight.w700, color: colors.onErrorContainer),
            ),
            const SizedBox(height: 6),
            SelectableText(
              missing
                  ? 'Run KMyServer\'s bin/install-tools for it: it installs server-metrics '
                      'and sets up sysstat, vnstat and the site checks.'
                  : text,
              style: TextStyle(color: colors.onErrorContainer),
            ),
          ],
        ),
      ),
    );
  }
}

/// The cards for one [ServerMetrics]: system charts in two columns, the sites below.
class MetricsReport extends StatelessWidget {
  final ServerMetrics metrics;
  const MetricsReport({super.key, required this.metrics});

  @override
  Widget build(BuildContext context) {
    final left = <Widget>[_cpu(context), _memory(context), _load(context)];
    final right = <Widget>[_network(context), _disk(context)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!metrics.collectors.sysstat)
          const _Note(
              'No sysstat data yet: run server-metrics --setup (bin/install-tools).'),
        LayoutBuilder(builder: (context, constraints) {
          if (constraints.maxWidth < MonitoringPanel.twoColumnWidth) {
            return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [...left, ...right]);
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: left)),
              const SizedBox(width: 8),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: right)),
            ],
          );
        }),
        _SitesCard(metrics: metrics),
      ],
    );
  }

  List<FlSpot> _spots(double? Function(MetricPoint) value) =>
      seriesSpots(metrics.points, value, metrics.step);

  Widget _cpu(BuildContext context) {
    final last = metrics.points.isEmpty ? null : metrics.points.last;
    return _ChartCard(
      title: 'CPU',
      subtitle: metrics.cpus == null ? null : '${metrics.cpus} cores',
      empty: metrics.points.isEmpty,
      chart: TimeChart(
        range: metrics.range,
        maxY: 100,
        unit: (v) => '${v.toStringAsFixed(v < 10 ? 1 : 0)}%',
        series: [
          ChartSeries('User', Colors.blue, _spots((p) => p.cpuUser)),
          ChartSeries('System', Colors.orange, _spots((p) => p.cpuSystem)),
          ChartSeries('I/O wait', Colors.red, _spots((p) => p.cpuIowait)),
        ],
      ),
      legend: [
        _LegendItem('User', Colors.blue, _pct(last?.cpuUser)),
        _LegendItem('System', Colors.orange, _pct(last?.cpuSystem)),
        _LegendItem('I/O wait', Colors.red, _pct(last?.cpuIowait)),
      ],
    );
  }

  Widget _memory(BuildContext context) {
    final values = [
      for (final p in metrics.points)
        if (p.memUsedPct case final double value) value
    ];
    return _ChartCard(
      title: 'Memory',
      subtitle: values.isEmpty
          ? null
          : 'now ${_pct(values.last)} · peak ${_pct(values.reduce((a, b) => a > b ? a : b))}',
      empty: values.isEmpty,
      chart: TimeChart(
        range: metrics.range,
        maxY: 100,
        unit: (v) => '${v.toStringAsFixed(0)}%',
        warnAt: 80,
        series: [
          ChartSeries('Used', Colors.purple, _spots((p) => p.memUsedPct),
              filled: true),
        ],
      ),
    );
  }

  Widget _load(BuildContext context) {
    final last = metrics.points.isEmpty ? null : metrics.points.last;
    return _ChartCard(
      title: 'Load',
      subtitle: metrics.cpus == null
          ? null
          : 'above ${metrics.cpus} means waiting for a CPU',
      empty: metrics.points.isEmpty,
      chart: TimeChart(
        range: metrics.range,
        unit: (v) => v.toStringAsFixed(2),
        warnAt: metrics.cpus?.toDouble(),
        series: [
          ChartSeries('1 min', Colors.teal, _spots((p) => p.load1)),
          ChartSeries('5 min', Colors.cyan, _spots((p) => p.load5)),
          ChartSeries('15 min', Colors.indigo, _spots((p) => p.load15)),
        ],
      ),
      legend: [
        _LegendItem('1 min', Colors.teal, last?.load1?.toStringAsFixed(2)),
        _LegendItem('5 min', Colors.cyan, last?.load5?.toStringAsFixed(2)),
        _LegendItem('15 min', Colors.indigo, last?.load15?.toStringAsFixed(2)),
      ],
    );
  }

  Widget _network(BuildContext context) {
    final traffic = metrics.traffic;
    final daily = metrics.range == '24h' ? traffic.hours : traffic.days;
    final shown = metrics.range == '7d'
        ? daily.skip(daily.length > 7 ? daily.length - 7 : 0).toList()
        : daily;
    final today = traffic.days.isEmpty ? null : traffic.days.last;
    final month = traffic.months.isEmpty ? null : traffic.months.last;
    final last = metrics.points.isEmpty ? null : metrics.points.last;
    return _ChartCard(
      title: 'Network',
      subtitle:
          traffic.interfaces.isEmpty ? null : traffic.interfaces.join(', '),
      empty: metrics.points.isEmpty && shown.isEmpty,
      chart: TimeChart(
        range: metrics.range,
        unit: (v) => formatRate(v),
        series: [
          ChartSeries('In', Colors.green, _spots((p) => p.netRxKBs)),
          ChartSeries('Out', Colors.blue, _spots((p) => p.netTxKBs)),
        ],
      ),
      legend: [
        _LegendItem('In', Colors.green,
            last?.netRxKBs == null ? null : formatRate(last!.netRxKBs!)),
        _LegendItem('Out', Colors.blue,
            last?.netTxKBs == null ? null : formatRate(last!.netTxKBs!)),
      ],
      extra: [
        if (shown.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(metrics.range == '24h' ? 'Traffic per hour' : 'Traffic per day',
              style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          SizedBox(
              height: 120,
              child:
                  TrafficBars(points: shown, hourly: metrics.range == '24h')),
        ],
        const SizedBox(height: 8),
        Wrap(spacing: 16, runSpacing: 4, children: [
          if (today != null)
            Text('Today ↓ ${formatBytes(today.rx)} ↑ ${formatBytes(today.tx)}'),
          if (month != null)
            Text(
                'This month ↓ ${formatBytes(month.rx)} ↑ ${formatBytes(month.tx)}'),
          if (today == null && month == null)
            const Text(
                'vnstat has no totals yet (it counts from its first hour).'),
        ]),
      ],
    );
  }

  Widget _disk(BuildContext context) {
    final mounts = metrics.mounts;
    final palette = [Colors.brown, Colors.deepOrange, Colors.blueGrey];
    final last = metrics.points.isEmpty ? null : metrics.points.last;
    return _ChartCard(
      title: 'Disk',
      subtitle: mounts.isEmpty || last == null
          ? null
          : mounts
              .map((m) => '$m ${_pct(last.filesystems[m])} full')
              .join(' · '),
      empty: metrics.points.isEmpty,
      chart: TimeChart(
        range: metrics.range,
        unit: (v) => formatRate(v),
        series: [
          ChartSeries('Read', Colors.teal, _spots((p) => p.diskReadKBs)),
          ChartSeries('Write', Colors.orange, _spots((p) => p.diskWriteKBs)),
        ],
      ),
      legend: [
        _LegendItem('Read', Colors.teal,
            last?.diskReadKBs == null ? null : formatRate(last!.diskReadKBs!)),
        _LegendItem(
            'Write',
            Colors.orange,
            last?.diskWriteKBs == null
                ? null
                : formatRate(last!.diskWriteKBs!)),
      ],
      extra: [
        if (mounts.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Filled', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          SizedBox(
            height: 110,
            child: TimeChart(
              range: metrics.range,
              maxY: 100,
              unit: (v) => '${v.toStringAsFixed(v < 10 ? 1 : 0)}%',
              warnAt: 85,
              series: [
                for (final (i, mount) in mounts.indexed)
                  ChartSeries(mount, palette[i % palette.length],
                      _spots((p) => p.filesystems[mount])),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

String? _pct(double? value) =>
    value == null ? null : '${value.toStringAsFixed(value < 10 ? 1 : 0)}%';

/// One spot per sample (x in seconds since the epoch); a gap longer than two steps (a reboot,
/// a stopped collector) breaks the line instead of drawing across it.
List<FlSpot> seriesSpots(List<MetricPoint> points,
    double? Function(MetricPoint) value, Duration step) {
  final spots = <FlSpot>[];
  DateTime? previous;
  for (final point in points) {
    final y = value(point);
    if (y == null) continue;
    if (previous != null &&
        point.time.difference(previous) > step * 2 &&
        spots.isNotEmpty) {
      spots.add(FlSpot.nullSpot);
    }
    spots.add(FlSpot(point.time.millisecondsSinceEpoch / 1000, y));
    previous = point.time;
  }
  return spots;
}

/// "14:05" in local time.
String clockTime(DateTime time) {
  final local = time.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
}

/// "11.12." in local time.
String dayLabel(DateTime time) {
  final local = time.toLocal();
  return '${local.day}.${local.month}.';
}

class ChartSeries {
  final String label;
  final Color color;
  final List<FlSpot> spots;
  final bool filled;

  const ChartSeries(this.label, this.color, this.spots, {this.filled = false});
}

/// A line chart over time: hours on the x axis for 24 h, days otherwise; [warnAt] draws a
/// dashed red line (a threshold such as 80 % memory or the CPU count for load).
class TimeChart extends StatelessWidget {
  final String range;
  final List<ChartSeries> series;
  final double? maxY;
  final double? warnAt;
  final String Function(double) unit;

  const TimeChart({
    super.key,
    required this.range,
    required this.series,
    required this.unit,
    this.maxY,
    this.warnAt,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final small = Theme.of(context)
        .textTheme
        .labelSmall
        ?.copyWith(color: colors.onSurfaceVariant);
    final xs = [
      for (final s in series)
        for (final spot in s.spots)
          if (!spot.isNull()) spot.x
    ];
    if (xs.isEmpty) return const Center(child: Text('No samples yet'));
    final minX = xs.reduce((a, b) => a < b ? a : b);
    var maxX = xs.reduce((a, b) => a > b ? a : b);
    if (maxX == minX) maxX = minX + 600;
    final ys = [
      for (final s in series)
        for (final spot in s.spots)
          if (!spot.isNull()) spot.y
    ];
    final top = maxY ??
        _niceMax([...ys, if (warnAt != null) warnAt!]
            .fold<double>(0, (a, b) => a > b ? a : b));
    final hourly = range == '24h';
    final xInterval = hourly
        ? ((maxX - minX) / 6).clamp(3600, double.infinity).toDouble()
        : ((maxX - minX) / 7).clamp(86400, double.infinity).toDouble();

    return LineChart(
      LineChartData(
        minX: minX,
        maxX: maxX,
        minY: 0,
        maxY: top,
        clipData: const FlClipData.all(),
        gridData: FlGridData(
          drawVerticalLine: false,
          horizontalInterval: top / 4,
          getDrawingHorizontalLine: (_) =>
              FlLine(color: colors.outlineVariant, strokeWidth: 0.5),
        ),
        borderData: FlBorderData(show: false),
        extraLinesData: ExtraLinesData(horizontalLines: [
          if (warnAt != null && warnAt! <= top)
            HorizontalLine(
                y: warnAt!,
                color: colors.error.withValues(alpha: 0.7),
                strokeWidth: 1,
                dashArray: [4, 4]),
        ]),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 56,
              interval: top / 4,
              getTitlesWidget: (value, meta) => SideTitleWidget(
                meta: meta,
                child: Text(unit(value), style: small),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 22,
              interval: xInterval,
              getTitlesWidget: (value, meta) {
                if (value == meta.min || value == meta.max) {
                  return const SizedBox.shrink();
                }
                final time = DateTime.fromMillisecondsSinceEpoch(
                    (value * 1000).round(),
                    isUtc: true);
                return SideTitleWidget(
                  meta: meta,
                  child: Text(hourly ? clockTime(time) : dayLabel(time),
                      style: small),
                );
              },
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            maxContentWidth: 220,
            getTooltipColor: (_) => colors.inverseSurface,
            getTooltipItems: (spots) => [
              for (final (i, spot) in spots.indexed)
                LineTooltipItem(
                  '${i == 0 ? '${_when(spot.x, hourly)}\n' : ''}'
                  '${series[spot.barIndex].label}: ${unit(spot.y)}',
                  TextStyle(
                      color: series[spot.barIndex].color.withValues(alpha: 1),
                      fontSize: 12,
                      fontWeight: FontWeight.w600),
                  textAlign: TextAlign.left,
                ),
            ],
          ),
        ),
        lineBarsData: [
          for (final s in series)
            LineChartBarData(
              spots: s.spots,
              color: s.color,
              barWidth: 1.6,
              isCurved: false,
              dotData: FlDotData(show: s.spots.length == 1),
              belowBarData: BarAreaData(
                  show: s.filled, color: s.color.withValues(alpha: 0.15)),
            ),
        ],
      ),
      duration: Duration.zero,
    );
  }

  static String _when(double x, bool hourly) {
    final time =
        DateTime.fromMillisecondsSinceEpoch((x * 1000).round(), isUtc: true);
    return hourly ? clockTime(time) : '${dayLabel(time)} ${clockTime(time)}';
  }
}

/// A round axis top above [value]: 1, 2, 5 × 10ⁿ steps.
double _niceMax(double value) {
  if (value <= 0) return 1;
  var magnitude = 1.0;
  while (magnitude * 10 <= value) {
    magnitude *= 10;
  }
  while (magnitude > value) {
    magnitude /= 10;
  }
  for (final factor in [1, 2, 2.5, 5, 10]) {
    if (magnitude * factor >= value * 1.1) return magnitude * factor;
  }
  return magnitude * 10;
}

/// vnstat's received and sent bytes as pairs of bars, per hour or per day.
class TrafficBars extends StatelessWidget {
  final List<TrafficPoint> points;
  final bool hourly;

  const TrafficBars({super.key, required this.points, required this.hourly});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final small = Theme.of(context)
        .textTheme
        .labelSmall
        ?.copyWith(color: colors.onSurfaceVariant);
    final top = _niceMax(points
        .map((p) => (p.rx > p.tx ? p.rx : p.tx).toDouble())
        .fold<double>(0, (a, b) => a > b ? a : b));
    final width = points.length > 24 ? 3.0 : 5.0;
    final every = (points.length / 6).ceil().clamp(1, 1000);
    return BarChart(
      BarChartData(
        maxY: top,
        gridData: const FlGridData(show: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 56,
              interval: top / 2,
              getTitlesWidget: (value, meta) => SideTitleWidget(
                  meta: meta, child: Text(formatBytes(value), style: small)),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 20,
              getTitlesWidget: (value, meta) {
                final i = value.toInt();
                if (i < 0 || i >= points.length || i % every != 0) {
                  return const SizedBox.shrink();
                }
                final time = points[i].time;
                return SideTitleWidget(
                  meta: meta,
                  child: Text(hourly ? clockTime(time) : dayLabel(time),
                      style: small),
                );
              },
            ),
          ),
        ),
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            getTooltipColor: (_) => colors.inverseSurface,
            getTooltipItem: (group, groupIndex, rod, rodIndex) {
              final point = points[group.x];
              final when = hourly
                  ? '${dayLabel(point.time)} ${clockTime(point.time)}'
                  : dayLabel(point.time);
              return BarTooltipItem(
                '$when\n↓ ${formatBytes(point.rx)}  ↑ ${formatBytes(point.tx)}',
                TextStyle(color: colors.onInverseSurface, fontSize: 12),
              );
            },
          ),
        ),
        barGroups: [
          for (final (i, point) in points.indexed)
            BarChartGroupData(
              x: i,
              barsSpace: 1,
              barRods: [
                BarChartRodData(
                    toY: point.rx.toDouble(),
                    color: Colors.green,
                    width: width,
                    borderRadius: BorderRadius.zero),
                BarChartRodData(
                    toY: point.tx.toDouble(),
                    color: Colors.blue,
                    width: width,
                    borderRadius: BorderRadius.zero),
              ],
            ),
        ],
      ),
      duration: Duration.zero,
    );
  }
}

class _ChartCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool empty;
  final Widget chart;
  final List<_LegendItem> legend;
  final List<Widget> extra;

  const _ChartCard({
    required this.title,
    required this.chart,
    this.subtitle,
    this.empty = false,
    this.legend = const [],
    this.extra = const [],
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(title, style: theme.textTheme.titleMedium),
                if (subtitle != null) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(subtitle!,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant)),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 150,
              child: empty
                  ? Center(
                      child: Text(
                        'No samples yet: sysstat records every 10 minutes.',
                        style: TextStyle(
                            color: theme.colorScheme.onSurfaceVariant),
                      ),
                    )
                  : chart,
            ),
            if (legend.isNotEmpty && !empty) ...[
              const SizedBox(height: 6),
              Wrap(spacing: 14, runSpacing: 4, children: legend),
            ],
            ...extra,
          ],
        ),
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  final String label;
  final Color color;
  final String? value;

  const _LegendItem(this.label, this.color, this.value);

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 5),
          Text(value == null ? label : '$label $value',
              style: Theme.of(context).textTheme.bodySmall),
        ],
      );
}

class _Note extends StatelessWidget {
  final String text;
  const _Note(this.text);

  @override
  Widget build(BuildContext context) => Card(
        color: Theme.of(context).colorScheme.secondaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(text),
        ),
      );
}

/// Every site's uptime, average response time, last check and a response-time sparkline with
/// red dots where checks failed.
class _SitesCard extends StatelessWidget {
  final ServerMetrics metrics;
  const _SitesCard({required this.metrics});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sites = metrics.sites;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('Sites', style: theme.textTheme.titleMedium),
                const SizedBox(width: 10),
                Text('HTTPS check from the server every 5 minutes',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
            const SizedBox(height: 8),
            if (sites.isEmpty)
              const Text('No sites found in /etc/caddy/sites.')
            else
              for (final site in sites)
                SiteMetricsRow(site: site, range: metrics.range),
          ],
        ),
      ),
    );
  }
}

class SiteMetricsRow extends StatelessWidget {
  final SiteMetrics site;
  final String range;

  const SiteMetricsRow({super.key, required this.site, required this.range});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final last = site.last;
    final up = last?.up;
    final uptime = site.uptimePct;
    final uptimeColor = uptime == null
        ? colors.onSurfaceVariant
        : uptime >= 99.5
            ? (theme.brightness == Brightness.dark
                ? Colors.green.shade300
                : Colors.green.shade700)
            : uptime >= 95
                ? (theme.brightness == Brightness.dark
                    ? Colors.amber.shade300
                    : Colors.amber.shade800)
                : colors.error;
    final spots = <FlSpot>[
      for (final point in site.points)
        if (point.ms != null)
          FlSpot(point.time.millisecondsSinceEpoch / 1000, point.ms!),
    ];
    final failedAt = {
      for (final point in site.points)
        if (point.failed > 0) point.time.millisecondsSinceEpoch / 1000,
    };
    final failedSpots = <FlSpot>[
      for (final point in site.points)
        if (point.failed > 0)
          FlSpot(point.time.millisecondsSinceEpoch / 1000, point.ms ?? 0),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Tooltip(
            message: last == null
                ? 'Not checked yet'
                : 'Last check ${clockTime(last.time)}: HTTP ${last.code == 0 ? 'no answer' : last.code}',
            child: Icon(
              up == null
                  ? Icons.help_outline
                  : (up ? Icons.check_circle : Icons.error),
              size: 18,
              color: up == null
                  ? colors.onSurfaceVariant
                  : (up ? uptimeColor : colors.error),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 230,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(site.name,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(site.domain,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: colors.onSurfaceVariant)),
              ],
            ),
          ),
          SizedBox(
            width: 84,
            child: Text(
              uptime == null
                  ? '–'
                  : '${uptime.toStringAsFixed(uptime == 100 ? 0 : 2)}%',
              textAlign: TextAlign.right,
              style: TextStyle(color: uptimeColor, fontWeight: FontWeight.w700),
            ),
          ),
          SizedBox(
            width: 84,
            child: Text(
              site.avgMs == null ? '–' : '${site.avgMs!.round()} ms',
              textAlign: TextAlign.right,
            ),
          ),
          SizedBox(
            width: 80,
            child: Text(
              last == null
                  ? ''
                  : (last.up
                      ? '${last.code}'
                      : (last.code == 0 ? 'down' : '${last.code}')),
              textAlign: TextAlign.right,
              style: TextStyle(
                  color: last == null || last.up
                      ? colors.onSurfaceVariant
                      : colors.error),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: SizedBox(
              height: 32,
              child: spots.isEmpty && failedSpots.isEmpty
                  ? const SizedBox.shrink()
                  : LineChart(
                      LineChartData(
                        minY: 0,
                        gridData: const FlGridData(show: false),
                        borderData: FlBorderData(show: false),
                        titlesData: const FlTitlesData(show: false),
                        lineTouchData: LineTouchData(
                          touchTooltipData: LineTouchTooltipData(
                            fitInsideHorizontally: true,
                            fitInsideVertically: true,
                            getTooltipColor: (_) => colors.inverseSurface,
                            getTooltipItems: (touched) => [
                              for (final spot in touched)
                                spot.barIndex == 0
                                    ? LineTooltipItem(
                                        '${TimeChart._when(spot.x, range == '24h')}\n${spot.y.round()} ms'
                                        '${failedAt.contains(spot.x) ? ' · failed checks' : ''}',
                                        TextStyle(
                                            color: colors.onInverseSurface,
                                            fontSize: 12),
                                      )
                                    : null,
                            ],
                          ),
                        ),
                        lineBarsData: [
                          LineChartBarData(
                            spots: spots,
                            color: colors.primary,
                            barWidth: 1.4,
                            dotData: const FlDotData(show: false),
                            belowBarData: BarAreaData(
                                show: true,
                                color: colors.primary.withValues(alpha: 0.12)),
                          ),
                          LineChartBarData(
                            spots: failedSpots,
                            barWidth: 0,
                            color: Colors.transparent,
                            dotData: FlDotData(
                              getDotPainter: (spot, percent, bar, index) =>
                                  FlDotCirclePainter(
                                      radius: 3,
                                      color: colors.error,
                                      strokeWidth: 0),
                            ),
                          ),
                        ],
                      ),
                      duration: Duration.zero,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
