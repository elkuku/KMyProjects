# KMyProjects

[![Dart](https://github.com/elkuku/KMyProjects/actions/workflows/dart.yml/badge.svg)](https://github.com/elkuku/KMyProjects/actions/workflows/dart.yml)

Your Symfony sites at a glance: the PHP and Symfony versions of every site, and what is not yet
committed, pushed or deployed in its local repository. Shows the uncommitted changes with their
diffs, deploys with one click, and opens a project in the browser, the file manager, a terminal,
PhpStorm or VS Code. It can also show the read-only status report of a KMyServer or a Plesk server,
and runs a read-only version/security check of that server and the local Composer projects on
startup, including outdated AssetMapper packages and Symfony Flex recipes. The results are badges and full details in the project list, with a server summary in the left pane; shared values such as Plesk version and OS are not repeated.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/01_sites-dark.png">
  <img src="docs/screenshots/01_sites-light.png" alt="The site list" width="480">
</picture>

**Documentation:** https://elkuku.github.io/KMyProjects/

## Quick start

```bash
flutter build linux --release \
  --dart-define=KUKU_BUILT_AT="$(date '+%Y-%m-%d %H:%M')"
linux/packaging/install-desktop-entry.sh
```

The header shows the `pubspec.yaml` version and its build time. Without `KUKU_BUILT_AT`, the
app falls back to the executable's modification time.

Made with Dart and Flutter.
