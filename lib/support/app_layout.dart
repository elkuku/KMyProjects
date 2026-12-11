import 'dart:io';

/// Where a project's app lives inside its repository, as KMyServer's `site-add` needs it:
/// the folder with `composer.json` (`--app-dir`), or a static site without one
/// (`--web-root .`, served from the repository root).
class AppLayout {
  /// The app folder relative to the repository root; `.` for the root itself.
  final String appDir;

  /// No `composer.json`, but an `index.html` at the root: nothing to build.
  final bool isStatic;

  const AppLayout({this.appDir = '.', this.isStatic = false});

  /// The folders checked for `composer.json`, in order.
  static const candidates = ['.', 'web'];

  /// Reads the repository at [repoPath] (already `~`-expanded). Nothing found means
  /// the default layout: a Symfony app at the root.
  static AppLayout detect(String repoPath) {
    for (final dir in candidates) {
      final file = dir == '.' ? 'composer.json' : '$dir/composer.json';
      if (File('$repoPath/$file').existsSync()) return AppLayout(appDir: dir);
    }
    if (File('$repoPath/index.html').existsSync()) {
      return const AppLayout(isStatic: true);
    }
    return const AppLayout();
  }

  /// An error for a user-entered app folder, or null: a relative folder without `..`.
  static String? appDirError(String text) {
    final value = text.trim();
    if (value.isEmpty) {
      return 'Enter the app folder (. for the repository root)';
    }
    if (value.startsWith('/') || value.split('/').contains('..')) {
      return 'A folder inside the repository';
    }
    if (!RegExp(r'^[A-Za-z0-9._/-]+$').hasMatch(value)) {
      return 'Letters, digits, . _ / - only';
    }
    return null;
  }
}
