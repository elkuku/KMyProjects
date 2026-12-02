# The site list

Each project is one compact row: the name sits beside the icon-only badges, and the buttons you
need most follow. The site address is not shown in the list; it appears as a link in the expanded
details. The details also show the project's public `owner/repo` ID. Versions and repository details
are hidden until you click the row; a KMyServer's status always stays beside the list. With no
server selected, the app does not request `/system/info/` at all: the row shows only git status and
the versions read from the local repository.

![The site list](../screenshots/01_sites-dark.png){.theme-dark}
![The site list](../screenshots/01_sites-light.png){.theme-light}

![Compact rows](../screenshots/09_compact_rows-dark.png){.theme-dark}
![Compact rows](../screenshots/09_compact_rows-light.png){.theme-light}

Click the row (or its ▾ button) to see the versions, the repository status and the rest of the
actions. Click it again to hide them. The uncommitted changes are opened by their own button in the
row; see [Uncommitted changes](./changes). An old record lacking required project fields gets an
**Incomplete:** badge that names those fields; **Edit…** marks them and offers suggested values.

![Expanded row](../screenshots/10_expanded_row-dark.png){.theme-dark}
![Expanded row](../screenshots/10_expanded_row-light.png){.theme-light}

## Versions

- **PHP** and **Symfony**: the versions the site reports, see [Site requirements](./site-requirements).
- **Database** (🗄 MariaDB 12.3.4): the database server, if the site tells it.
- **Last deploy** (🚀 3h ago): when the site was last deployed, if it tells it. Orange if that deploy
  finished with errors, red if it didn't finish. Hover for the date.
- **Not reachable**: the site didn't answer, or it has no `/system/info/` endpoint.
- **Dev site** (🧪 dev 12m), if the site has a [dev site URL](./settings): when the dev site last
  deployed itself. Hover for its versions and dates.

| Dev badge | Meaning |
|---|---|
| 🧪 dev 12m | The last deploy went fine and is newer than the newest commit of the upstream branch (e.g. `origin/master`) |
| 🧪 dev behind (orange) | The upstream branch has a newer commit than the last deploy: the webhook didn't fire, or the deploy is still running |
| 🧪 dev errors (orange) / dev unfinished (red) | The last deploy finished with errors / didn't finish |
| 🧪 dev offline (red) | The dev site didn't answer |

The upstream branch is compared as of your last fetch or push, like the repository status below.

### Live and local versions

If a site has a local repository, the app compares its versions with the ones the project uses on
this machine. A badge that differs turns **orange** with ⇄; hover over it to see both versions.
With no server selected only the local side is shown. With a server selected, a project having an
environment there gets its live versions from the address derived from the server base URL and the
project's subdomain — Plesk works the same way as a KMyServer here.

| Badge | Local version from | Compared |
|---|---|---|
| PHP | the `php` on your PATH | major and minor, e.g. 8.5 |
| Symfony | `symfony/http-kernel` in `composer.lock` | the full version, so an update that is not deployed yet shows |
| Database | the database image in the docker compose files, e.g. `mariadb:12.3` or `postgres:16-alpine` | the platform, and the version as far as the image tag gives it: `16` matches 16.4 |

The Symfony project doesn't have to be at the top of the repository: if the repository has no
`composer.json`, the app uses the first folder directly inside it that has one, e.g. `web/` in a
repository that also holds an Android app. The compose files are read from both places. If there is
no compose database image but `.env` or `.env.local` contains a `DATABASE_URL`, the platform is
recognized from its scheme (without a version). No credential value is stored in the app.

### Version and security check

The read-only check runs once on startup, again on a server switch and whenever **Refresh** (⟳) is
pressed. Every project row also has a compact **Refresh project** (⟳) button: it rechecks server
health for that project's own servers and runs the read-only version/security check for only that
project, keeping other projects' cached results. Its result is part of this window, not a separate
screen:

- a summary card in the left pane shows the selected server's PHP CLI/FPM versions and apt update
  candidates; candidates from a `-security` origin are marked **URGENT**. Plesk version, OS and
  update count stay in the status panel there and are not repeated in the card;
- each project row gets compact badges for advisories, outdated packages, outdated assets, outdated
  recipes, a newer Symfony version and failed checks. The outdated-package badge and list count only
  direct dependencies; transitive updates are intentionally left out. The badges stay in the header
  and are not repeated in the expanded details. The details open with the action buttons: deploy
  and fix actions first, a server's four logs in one **Logs** menu, and the destructive actions
  (**Remove site on …**, **Remove**) apart at the right. Below them two groups sit side by side
  (stacked in a narrow window): **Project** (project ID, address, local repo, PHP constraint,
  branch status, local dev server) and **Versions & checks** (live version badges and the
  version/security check badges). Then **Server status**, and **Updates**: security advisories,
  outdated packages, outdated assets and outdated recipes as collapsed sections, each headed by its
  count badge (e.g. **URGENT: 1 advisory**, **3 outdated packages**), which is therefore not
  repeated among the check badges; opening one shows
  every CVE ID, title and affected version, the aligned package/version columns, the asset’s
  current and latest version, or the recipe name and status. Nothing is truncated.

Counts are singular or plural as appropriate (`1 advisory`, `2 advisories`). Projects without
`composer.lock` and failed checks stay visible with their reason. The server summary is skipped when
no health target is selected; local projects are still checked. Project checks run independently, so
each row's spinner disappears as soon as that project is done; the summary waits for all of them.
Nothing is installed, updated, pushed or committed, and no password is stored. See
[Servers](./servers#version-and-security-check) for the server-side script.

![Version details in the list](../screenshots/13_version_check-dark.png){.theme-dark}
![Version details in the list](../screenshots/13_version_check-light.png){.theme-light}

## Local dev server

Symfony projects that ship the usual `bin/start` and `bin/stop` scripts get **Start local server**
or **Stop local server** in the action bar of their expanded details, plus **Open local site** while
it runs. The app reads the current state with `symfony server:status` and starts or stops the
server with the project's own script. While it runs, the **Project** group shows **Running locally**
with its address; a stopped server shows no badge there. Projects without those scripts get no
buttons.

When a project is running locally, its collapsed row gets a small play badge. Clicking that badge
opens the local site in the default browser.

## Repository status

The line in the **Project** group shows the branch of the local repository and what is pending:

| Shown | Meaning |
|---|---|
| ✅ `clean, deployed` | Everything is committed, pushed and deployed. |
| ✅ `clean` | Everything is committed and pushed; the repository has no deploy remote. |
| `3 uncommitted` | Modified, new or deleted files. Tap the card to see them, see [Uncommitted changes](./changes). |
| `1 unpushed` | Commits that are not on the upstream branch yet (e.g. GitHub). |
| `2 not deployed (production)` | Commits that are not on the deploy remote yet. |
| `no upstream` | The branch doesn't track a remote branch. |
| `not on production` | The branch was never pushed to the deploy remote. |

The **deploy remote** comes from the project's [environment](./settings#environments) for the
selected server (or the first environment). Blank uses the automatic choice: the first remote that
is not `origin`, not an HTTP(S) address and not on a code host like GitHub, e.g. a Plesk or Dokku
git remote. See [Deploying](./deploy).

## Each project

- **⋮⋮** on the left: drag the project to another place in the list.
- **Click the row** or **▾ / ▴**: show or hide the details (versions, repository status and the
  remaining actions).
- **✏️ Edit…** and **▤ Environments…**: manage the project and its environments
  ([Managing sites](./settings), [Servers](./servers)).
- **▾ Open in…**: only open actions — the site or repository in the browser and other apps,
  see [Open in …](./open-in). Management actions are buttons, never menu entries.
- When a KMyServer knows the project, **Releases** and **Roll back** are buttons in the row too;
  logs, removal and the actions of other servers are in the expanded details.

## Buttons

Every project with a local repository has two buttons. They show the number of files or commits
pending, and are greyed out when there is nothing to do:

- **Changes** (📄 3): the uncommitted files, see [Uncommitted changes](./changes).
- **Deploy** (🚀 2): pushes the commits to the deploy remote, see [Deploying](./deploy).

Collapsed rows show only their icons and numbers; hover over them for the full text. Expanded
details use labeled buttons.

::: info Nothing is fetched
The app never contacts the remotes, so it never asks for an SSH passphrase. "Unpushed" and
"not deployed" compare with what this machine fetched or pushed last. A push from another machine
shows only after a `git fetch`.
:::

## The app bar

| Icon | |
|---|---|
| ＋ | Adds a site, see [Managing sites](./settings). |
| ☀️ 🌙 Ⓐ | The theme: light, dark or following the system. Each click switches to the next one. |
| ⟳ | Reads all versions and repositories again. |
| ↻ | Runs the [version and security check](#version-and-security-check). |

::: tip
The screenshots in this documentation follow its theme: switch it with the toggle at the top.
:::
