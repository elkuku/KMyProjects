# Servers and new sites

## Servers

A server is reached through a **git remote of the same name** in every site's local repository,
e.g. `elkuku.dev` for a Plesk server and `kmyserver` for a [KMyServer](https://github.com/elkuku/KMyServer)
server. Manage them with the server switch in the app bar → **Servers…**:

- **Name** — shown in the switch, e.g. `New server`.
- **Git remote** — the remote the sites use for this server, e.g. `kmyserver`.
- **SSH host** and **Port** — only for KMyServer servers, to create sites from a template
  (e.g. `new.example.com`, or `localhost` and `2222` for the local test VM).
- **Health check** — choose **Plesk** and its separate **Plesk SSH target** (e.g.
  `root@example.com`) to enable the read-only Plesk report. The two SSH targets are mutually
  exclusive: Plesk never gets KMyServer's site creation, backup or rollback actions. The app runs
  the installed `plesk-health` script from KMyServer over SSH; no password is stored in the app.
- **Local VM** — opt-in `isVm` flag with a local **VM script** path (default
  `~/repos/KMyServer/vm/vm.sh`). When enabled, **Start VM** asks for confirmation, runs only fixed
  `<vm script> start`, streams output and shows the exit code, then reloads health/version checks.
  The read-only `<vm script> status` probe switches the button to **Stop VM** when the VM is running;
  **Stop VM** asks for confirmation and runs only fixed `<vm script> stop`, then reloads. No VM name
  matching, `reset`, `ssh`, remote shell or arbitrary command is added.
- **Server base URL** — the one address every project on this server builds on, e.g.
  `https://vm.localhost:8443` for the test VM or `https://example.com` for Plesk. A project stores
  only a subdomain on each [environment](./settings#environments); the app derives
  `https://<subdomain>.<server host>` from it. Older settings with a domain suffix and site port keep
  working; editing the server converts them into this one field.

The servers are saved in `preferences.json`, next to the theme.

## Switching the server

The switch in the app bar picks the server whose status is shown beside the projects:

- **Own remotes** — no server status pane and no `/system/info/` requests: the project rows show only
  git status and the versions read from the local repository. Every project uses its own deploy
  remote.
- **A server** — the versions of a project with an environment on that server are compared with the
  address derived from the server's base URL and the project's subdomain. This works for a
  non-KMyServer such as Plesk too. A KMyServer or a Plesk server with a health target also shows its
  report beside the project list and matches its sites to the projects. Only KMyServer keeps the
  active server's **Releases** and **Roll back** buttons in the compact project rows; the Plesk
  report is read-only.

Switching servers shows a small spinner beside the server menu while the site URLs, health report
and cached version/security results are rebuilt. Each part that is still loading shows its own
spinner (status pane, affected rows, summary card); the rest of the window stays visible and usable.

A project's deploy remote comes from its [environments](./settings#environments): the target for
the active server wins, otherwise the first target is used. A target with **`-`** as remote never
deploys. The 🚀 button is greyed out when nothing can be deployed; add the remote to the repository
if needed.

**Roll back** is offered on a row when a KMyServer reports about one of its environments.

## Server status and actions

When a server with a health target is selected, its report always appears beside the project list;
the Linux window has a minimum width so both panes fit. The report feeds the project cards, not a
second site list in the status pane:

- A project that is on a server gets **HTTP**, **deploy** and **CRITICAL** badges for each matching
  environment (matched by server and address or site name). On a KMyServer its row has **Releases**
  and **Roll back** buttons; the expanded details add a **Logs** menu (deploy, app, PHP, Caddy) and **Remove site**. A Plesk
  match only shows the badges and the derived address.
- A KMyServer site without a local project appears at the end of the list as a temporary row,
  marked *not in the projects* when expanded. Nothing is saved for it; it disappears when another
  server is selected or the site is removed. Its buttons offer the same server actions.
- When a KMyServer is selected, a project that is **not on that server yet** gets a
  **Deploy to `<server>`…** button in its expanded details. It is not shown for other servers or
  for a project that already has an environment there. It asks which site name and subdomain to use,
  shows the address derived from that server's base URL, runs `site-add` as root **without a
  template**, adds the server remote locally and then uses the usual Deploy dialog to push the
  branch. No template is seeded; the local project is pushed. The chosen subdomain/name is saved
  back into the project's environment.

  If the project's local compose files or `.env` show a database, **Create PostgreSQL database**
  is preselected; you can override it. The dialog then lists the server's dated backup sets
  (`site-db-backups list`) and lets you pick one of the site's own backups (`pg-<site name>.dump`)
  to import into the new database before the push (`site-db-import`). Backups of other sites are
  never listed — they would give the new site a foreign schema and migration history; changing
  the site name switches the list to that name's backups. The newest one is selected by default;
  without any, **No backup (empty database)** is selected. The import first clears objects in the
  new empty database, so the dump's schema and data are restored, and it runs as the site's role,
  so the site owns every restored table. KMyServer only offers PostgreSQL — a MariaDB project needs
  a separate migration. A failed import stops the flow: the site and DB were created, but nothing
  is deployed and the error is shown. No database password is ever stored in the app.

  **Backups on this computer** are listed below the server's, under **On this computer**. They
  come from the app-wide **Local backup folder** (server menu → **Local backup folder…**, default
  `~/backups`), laid out as `pull-server-backup.sh` writes them: `<host>/db/<date>/pg-<name>.dump`.
  Only the project's own database is listed: its **Backup database name** (Edit project, e.g.
  `admin_atacames` for a Plesk database), or the site name when that is empty. A local backup is
  never preselected. When you pick one, it is uploaded with `rsync` as root to
  `/var/backups/site-import/<date>/` (root only) and imported from there; the upload is deleted
  after a successful import, and uploads left by a failed one after a day.

The status pane itself keeps only host-level information and actions. It never runs a free-form
command — every button sends a fixed argument list over SSH, shows the command, streams the output
and shows the exit code. A non-zero exit is always visible.

- **Server:** the status pane itself has no refresh button; use the global **Refresh** button in
  the top bar. A single project's **Refresh project** button rechecks that project and its own
  servers without rechecking every project. On a KMyServer you can also run a backup, send a test
  mail, or open the add-site
  wizard already switched to **New on KMyServer** with this server selected. The Plesk pane has no
  buttons: it shows the Plesk version, per-domain checks and recent panel log errors.
- **Each site:** the actions above, from the site's card in the project list. Plesk has none.

**Remove site** first shows a dry run that changes nothing. **Remove site** then removes it;
tick **Also drop the database and its role** to drop the database too. The final backup is made
by the server before anything is removed and stays there for 14 days.

After a successful removal the project's environment on that server is deleted too, so **Deploy
to …** is offered again. It is the environment on the same server with the same `project_id`, or
with exactly the removed site's domain there. A project's only environment is kept, detached from
the server, because every project needs one. The local repository and its git remotes are not
changed.

## Version and security check

The deeper check runs once on startup and again whenever the server or the **Refresh** button is
used. There is no separate version check screen: its server summary card sits in the left pane,
directly under the server title, while each project's result stays in its row. The card adds PHP
CLI/FPM versions and apt update candidates that the status panel does not show; a candidate whose
apt origin contains `security` is marked **URGENT**. Plesk version, OS and update count are shown
once, in the status panel below, so they are not duplicated. With a health target selected, the app
runs the installed `~/.local/bin/version-check --json` from
[KMyServer](https://github.com/elkuku/KMyServer) over SSH. That script sends a fixed read-only Bash
script to the host and changes nothing.

For every saved project the app then runs `composer outdated --locked --format=json` and
`composer audit --locked --format=json --ignore-unreachable` in its Composer folder. Composer exits 1
when advisories exist; that is treated as a result, not a failed check. When the project also has an
`importmap.php`, the app runs the read-only `php bin/console importmap:outdated --format=json`. When
Symfony Flex is in `composer.json`, it also runs
`composer --no-interaction --no-ansi recipes --outdated`. Compact badges in the row show urgent
advisories, outdated packages, outdated assets, outdated recipes, a newer Symfony version and failed
checks. The outdated-package badge and its collapsed list count only direct dependencies; transitive
updates are ignored there, while Symfony's newer version is still shown even when it is only
transitive. Those badges stay in the row header. Expanding the row opens with the live version badges
and action buttons, then the repository, PHP constraint and Symfony latest version, without repeating
the header badges. The security advisories, outdated packages, outdated assets and outdated recipes
are collapsed sections: open one to see every CVE ID, title and affected version, the aligned
package/version columns, the asset’s current and latest version, or the recipe name and status.
Projects without `composer.lock`, and failed checks, stay visible with their reason.

Counts are written out properly — `1 advisory`, `2 advisories`, `1 problem`, `2 problems` — and
panel log errors are collapsed to a count until you expand them. Only read commands are used:
nothing is installed, updated, pushed or committed, and the checks never add actions to the Plesk
pane. SSH still uses your key/agent — no password, database or SMTP secret is stored in the app.

## New site from a template

The single ＋ **Add site** button in the top bar opens one wizard with a switch: **Existing project**
registers a project you already have locally, **New on KMyServer** creates one on a server. The
server pane's **New site…** opens the same wizard on the template step. Creating a new site means:

1. **On the server** — `site-add <name> --domain <host> --template <template>` runs as root over
   SSH: user, database, PHP pool, Caddy site, and the template is deployed at once. `<host>` is the
   subdomain prefixed to this server's base URL host. Its steps show in the log.
2. **Locally** — the site's repository is cloned into `<folder>/<name>`, with the server's remote
   name (e.g. `kmyserver`) instead of `origin`.
3. **GitHub** — `gh repo create <name> --private|--public --source <folder>/<name> --remote origin --push`
   makes a repository with the GitHub CLI and pushes the code there. **Private repository** is
   checked by default; uncheck it to create a public repository. The project's full GitHub URL is
   entered in the wizard even when this step creates it.

Then **Add to the list** adds the site with its display name, local repository, GitHub URL and one
environment on the server.

- **Templates:** *Symfony starter* (github.com/elkuku/symfony-starter), or any public https git URL,
  optionally with a branch: `https://github.com/symfony/demo.git#main`.
- **Site address:** derived from the server's base URL and the subdomain, e.g.
  `https://shop.localhost:8443` on the test VM; the helper text below the field shows it.
- The local folder must not exist yet.

## Backups

The **Backups** view lists every project with its backups on this computer (the **Local backup
folder**) and on the selected KMyServer: database dumps, shared files and the archives of removed
sites. If the server uploads its dumps to Backblaze B2 (KMyServer's `server-b2`), the state of
that upload and its copies are shown too. Click a project to see each backup. It only reads;
nothing is changed.

- Backups are linked by exact name: the project's **Backup database name** and its site names on
  the servers (from the server report and the git remotes). The rest is listed under **Not linked
  to a project**.
- A warning marks a project whose newest database copy on this computer is more than two days old,
  or which only has one on the server.

::: info Local certificates
Sites on `localhost`, `*.localhost` or `127.x.x.x` (the test VM, the Symfony CLI) often use their
own certificate authority. The app accepts their certificates; for every other address the
certificate must be valid.
:::

::: tip Requirements
SSH access as **root** to the server (for `site-add`) and as the site user (for cloning; site-add
gives it the same keys as root). For the GitHub step the [GitHub CLI](https://cli.github.com) must be
installed and logged in (`gh auth login`).
:::
