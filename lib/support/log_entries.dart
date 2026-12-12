/// A site's parsed app log from KMyServer's `server-log <site> --entries` (schema 1): every
/// Monolog entry (plain file, JSON file or FPM pool) and PHP error log line, newest first.
class LogEntries {
  final String site;

  /// The files that were read, as the server names them.
  final List<String> sources;
  final List<LogEntry> entries;

  const LogEntries(
      {required this.site, required this.sources, required this.entries});

  factory LogEntries.fromJson(Map<String, dynamic> json) {
    final schema = json['schema'];
    if (schema != 1) {
      throw FormatException('Unknown server-log schema: $schema');
    }
    return LogEntries(
      site: _string(json['site']),
      sources: [
        for (final source in _list(json['sources']))
          if (source is String) source,
      ],
      entries: [
        for (final entry in _list(json['entries']))
          if (entry is Map<String, dynamic>) LogEntry.fromJson(entry),
      ],
    );
  }
}

/// Monolog's levels, most severe first; anything else sorts after them.
const logLevels = [
  'EMERGENCY',
  'ALERT',
  'CRITICAL',
  'ERROR',
  'WARNING',
  'NOTICE',
  'INFO',
  'DEBUG',
];

class LogEntry {
  /// `YYYY-MM-DDTHH:MM:SS`, or empty when the line had no readable time.
  final String time;
  final String level;
  final String channel;
  final String message;
  final LogException? exception;

  /// The rest of the Monolog context as compact JSON text, or null.
  final String? context;

  const LogEntry({
    required this.time,
    required this.level,
    required this.channel,
    required this.message,
    this.exception,
    this.context,
  });

  factory LogEntry.fromJson(Map<String, dynamic> json) {
    final exception = json['exception'];
    final context = _string(json['context']);
    final level = _string(json['level']).toUpperCase();
    return LogEntry(
      time: _string(json['time']),
      level: level.isEmpty ? '?' : level,
      channel: _string(json['channel']),
      message: _string(json['message']),
      exception: exception is Map<String, dynamic>
          ? LogException.fromJson(exception)
          : null,
      context: context.isEmpty ? null : context,
    );
  }

  /// 0 for EMERGENCY … 7 for DEBUG, 8 for unknown levels.
  int get severity {
    final index = logLevels.indexOf(level);
    return index < 0 ? logLevels.length : index;
  }

  /// The entry as one plain text block, for copying.
  String get plainText => [
        '[$time] ${channel.isEmpty ? '' : '$channel.'}$level: $message',
        if (exception case final e?) e.summary,
        if (context case final c?) 'Context: $c',
      ].join('\n');
}

class LogException {
  final String className;
  final int? code;
  final String message;

  /// `path:line` as Monolog reports it.
  final String file;

  const LogException({
    required this.className,
    required this.code,
    required this.message,
    required this.file,
  });

  factory LogException.fromJson(Map<String, dynamic> json) => LogException(
        className: _string(json['class']),
        code: json['code'] is int ? json['code'] as int : null,
        message: _string(json['message']),
        file: _string(json['file']),
      );

  String get summary => [
        if (className.isNotEmpty)
          '$className${code == null ? '' : ' (code $code)'}',
        if (message.isNotEmpty) message,
        if (file.isNotEmpty) 'at $file',
      ].join(': ').replaceFirst(': at ', ' at ');
}

List<Object?> _list(Object? value) => value is List ? value : const [];

String _string(Object? value) => value is String ? value : '';
