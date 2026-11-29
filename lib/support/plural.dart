/// Count labels with correct singular/plural forms.
///
/// Dart has no plural rules in the SDK, and `(s)`/`(ies)` reads badly in a UI.
/// Pass [plural] only for irregular words such as "advisory" → "advisories".
String countLabel(int count, String singular, [String? plural]) {
  final word = count == 1 ? singular : (plural ?? '${singular}s');
  return '$count $word';
}

/// Counts that describe advisories in Composer audit results.
String advisoryCount(int count) => countLabel(count, 'advisory', 'advisories');

/// Counts that describe Composer packages.
String packageCount(int count) => countLabel(count, 'package');
