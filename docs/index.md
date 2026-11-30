---
layout: home

hero:
  name: KMyProjects
  text: Your Symfony sites at a glance
  tagline: PHP and Symfony versions of every site, and what is not yet committed, pushed or deployed in its local repository.
  image:
    src: /logo.svg
    alt: KMyProjects
  actions:
    - theme: brand
      text: Get started
      link: /guide/getting-started
    - theme: alt
      text: View on GitHub
      link: https://github.com/elkuku/KMyProjects

features:
  - icon: 🌐
    title: Versions of every site
    details: Reads the PHP and Symfony versions from each site's /system/info/ endpoint and flags sites that are not reachable.
  - icon: 🌿
    title: Local repository status
    details: Shows the branch and how many files are uncommitted, how many commits are unpushed and how many are not yet deployed.
  - icon: 🔍
    title: Changes and diffs
    details: Lists the uncommitted files of a project and shows the diff of each file, colored.
  - icon: 🚀
    title: Deploy with one click
    details: Pushes the new commits to the deploy remote, e.g. Plesk, after showing what the push includes; the deploy log streams into the dialog live, with a raw-output toggle.
  - icon: 🖥️
    title: Server status
    details: Shows a KMyServer or Plesk health report beside the project list when that server is selected. KMyServer reports drive server-side badges, temporary entries for server-only sites, one-click creation and the allowlisted actions; Plesk reports are read-only. Host actions (backup, test mail) stay in the KMyServer status pane, all with confirmations and streamed output.
  - icon: 🛡️
    title: Version and security check
    details: Runs read-only checks on startup; the active server's PHP versions plus apt security candidates, and every local project's Composer versions, direct outdated packages, advisories, outdated AssetMapper packages and outdated Symfony Flex recipes. Results are badges and full details in the project list, with a server summary card in the left pane beside the status report; Plesk version, OS and update count are not repeated there. Refresh checks again. Counts are properly singular or plural, and panel log errors collapse until opened. Nothing is installed or updated.
  - icon: 🧭
    title: Open in …
    details: Opens a project in the browser, the file manager, a terminal, PhpStorm, VS Code, Kate or gitk.
---

<div class="screens">

![The site list](./screenshots/01_sites-dark.png){.theme-dark}
![The site list](./screenshots/01_sites-light.png){.theme-light}
![The diff of a file](./screenshots/04_diff-dark.png){.theme-dark}
![The diff of a file](./screenshots/04_diff-light.png){.theme-light}
![The server status](./screenshots/08_server_status-dark.png){.theme-dark}
![The server status](./screenshots/08_server_status-light.png){.theme-light}
![The read-only Plesk status](./screenshots/12_plesk_status-dark.png){.theme-dark}
![The read-only Plesk status](./screenshots/12_plesk_status-light.png){.theme-light}
![Version details in the list](./screenshots/13_version_check-dark.png){.theme-dark}
![Version details in the list](./screenshots/13_version_check-light.png){.theme-light}

</div>
