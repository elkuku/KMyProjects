import 'dart:io';

/// The app version shown in the header. Builds can override it with
/// `--dart-define=KUKU_VERSION=...`; the default matches pubspec.yaml.
const appVersion = String.fromEnvironment(
  'KUKU_VERSION',
  defaultValue: '1.0.0+1',
);

/// Builds stamp the time with `--dart-define=KUKU_BUILT_AT=...`. Without one,
/// the app uses the executable's own modification time.
const configuredBuildStamp = String.fromEnvironment('KUKU_BUILT_AT');

String formatBuildTime(DateTime value) {
  String two(int number) => number.toString().padLeft(2, '0');
  return '${value.year}-${two(value.month)}-${two(value.day)} '
      '${two(value.hour)}:${two(value.minute)}';
}

/// Local build stamp for the header. Kept injectable so tests and screenshots
/// can show a fixed time.
String appBuildStamp() {
  if (configuredBuildStamp.isNotEmpty) return configuredBuildStamp;
  try {
    return formatBuildTime(
        File(Platform.resolvedExecutable).statSync().modified.toLocal());
  } catch (_) {
    return 'unknown';
  }
}

String appVersionLabel(String? stamp) =>
    'v$appVersion · built ${stamp ?? appBuildStamp()}';
