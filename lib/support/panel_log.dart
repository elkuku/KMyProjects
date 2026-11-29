/// A line from a control panel log, split for readable display.
///
/// Plesk writes lines such as:
/// `[2026-11-29 04:25:08.761] ERR [panel] Failed login attempt with login 'admin'`
/// The raw line is kept for tooltips and tests; the parts are formatted separately.
class PanelLogEntry {
  final String timestamp;
  final String level;
  final String source;
  final String message;
  final String raw;

  const PanelLogEntry({
    this.timestamp = '',
    this.level = '',
    this.source = '',
    required this.message,
    required this.raw,
  });

  bool get isError => level.toUpperCase() == 'ERR' || level.toUpperCase() == 'ERROR';
  bool get isWarning => level.toUpperCase() == 'WARN' || level.toUpperCase() == 'WARNING';
}

final RegExp _panelLine = RegExp(
    r'^\s*\[(?<timestamp>[^\]]+)\]\s+(?<level>[A-Za-z]+)\s+(?:\[(?<source>[^\]]+)\]\s+)?(?<message>.*)$');

PanelLogEntry parsePanelError(String raw) {
  final match = _panelLine.firstMatch(raw);
  if (match == null) {
    return PanelLogEntry(message: raw.trim(), raw: raw);
  }
  return PanelLogEntry(
    timestamp: match.namedGroup('timestamp')?.trim() ?? '',
    level: match.namedGroup('level')?.trim() ?? '',
    source: match.namedGroup('source')?.trim() ?? '',
    message: match.namedGroup('message')?.trim() ?? '',
    raw: raw,
  );
}
