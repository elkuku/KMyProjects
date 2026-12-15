# Development guide

## Run and test

```bash
flutter run -d linux
flutter test
flutter analyze
```

The tests that check the repository status and the changes create throwaway git repositories,
so they need `git`.

## Code overview

| Folder | |
|---|---|
| `lib/main.dart` | The app, the project list (including temporary server-only sites) and the theme. |
| `lib/screens/` | The uncommitted changes and the diff, and the server status panel (beside the project list when a KMyServer or Plesk health target is selected). It hosts the version/security summary card in the main window; the standalone screen leaves it out. |
| `lib/widgets/` | The compact project rows (including the full in-row version/security details), the server summary card, server-only site rows, their action buttons and **Open in…** dropdown, the environments/deploy dialogs and the repository status line. `add_site_dialog.dart` is the one add-site wizard; it embeds the reusable environment editor from `environments_dialog.dart`. |
| `lib/support/app_services.dart` | Everything the app reads from outside: settings, sites, repositories, installed apps, server health and the version/security check. Tests and the screenshots replace it with sample data. |
| `lib/support/server.dart` | A server: its git remote, optional KMyServer SSH host/port, optional Plesk health target, and one base URL for all its sites; saved in preferences.json. `siteUrl()`/`siteDomain()` prepend a project's subdomain. |
| `lib/support/site.dart` | A project with required display name, local repository and GitHub URL; its named environments (`SiteTarget`: subdomain/address, server, deploy remote). |
| `lib/support/single_instance.dart` | Per-user startup lock (a Unix socket) as fallback; GTK's own uniqueness raises the existing window before Dart starts. |
| `lib/support/server_api.dart` | Runs the installed `server-health --json` over SSH on KMyServer or the workstation's read-only `plesk-health --json <target>` on Plesk, with fixed commands. |
| `lib/support/server_health.dart` | The typed v1 health report for both sources; flattens its warnings for the status page. |
| `lib/support/backup_overview.dart` | Lists all local backups and links them, and the selected KMyServer's dumps, to projects by exact name; shown by `lib/screens/backups_screen.dart`. |
| `lib/support/panel_log.dart` | Splits a panel log line into timestamp, level, source and message for the collapsed error list. |
| `lib/support/plural.dart` | Shared singular/plural count labels (`1 advisory`, `2 advisories`). |
| `lib/support/version_check.dart` | Runs the read-only workstation `version-check --json`, local Composer `outdated`/`audit`, `importmap:outdated` and `composer recipes --outdated` commands; typed report with urgent security flags, direct-only outdated warnings, AssetMapper packages and Symfony Flex recipes. |
| `lib/support/site_creator.dart` | New site from a template: site-add over SSH, clone, GitHub repo. |
| `lib/support/kmyserver.dart` | Recognizes KMyServer site remotes; the ssh arguments for `site-deploy` (rollback). |
| `lib/support/repo_status.dart` | Branch, uncommitted, unpushed and undeployed counts, from local git data only. |
| `lib/support/repo_changes.dart` | The uncommitted files and their diffs. |
| `lib/support/open_in.dart` | The apps of the Open in … menu. |
| `linux/packaging/` | The icon and the menu entry installer. |

## Documentation

The documentation is built with [VitePress](https://vitepress.dev/):

```bash
npm install
npm run docs:dev      # http://localhost:5173/KMyProjects/
npm run docs:build
```

### Screenshots

The screenshots are rendered by a Flutter test from sample data, with real fonts, in both themes
(`…-dark.png` and `…-light.png`). The pages show the one matching the reader's theme; use both in
Markdown like this:

```md
![The site list](./screenshots/01_sites-dark.png){.theme-dark}
![The site list](./screenshots/01_sites-light.png){.theme-light}
```

To regenerate them:

```bash
flutter test --update-goldens docs/screenshots/screenshots_test.dart
```

Run it after changing the app's look, and commit the new images. It needs the Noto Sans Mono or
DejaVu Sans Mono font for the diff. The script is not part of `flutter test`.
