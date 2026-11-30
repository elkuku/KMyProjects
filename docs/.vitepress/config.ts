import { defineConfig } from 'vitepress'

export default defineConfig({
  title: 'KMyProjects',
  description: 'Keep an eye on your Symfony sites and their local git repositories',
  base: '/KMyProjects/',

  head: [['link', { rel: 'icon', href: '/KMyProjects/logo.svg' }]],

  // The screenshot generator lives next to the images; it is not a page.
  srcExclude: ['screenshots/**'],

  themeConfig: {
    logo: '/logo.svg',

    nav: [
      { text: 'Guide', link: '/guide/getting-started' },
      { text: 'Site requirements', link: '/guide/site-requirements' },
      { text: 'Development', link: '/development' },
    ],

    sidebar: [
      {
        text: 'Getting Started',
        items: [
          { text: 'Overview', link: '/' },
          { text: 'Installation', link: '/guide/getting-started' },
          { text: 'Site requirements', link: '/guide/site-requirements' },
        ],
      },
      {
        text: 'Using the app',
        items: [
          { text: 'The site list', link: '/guide/site-list' },
          { text: 'Managing sites', link: '/guide/settings' },
          { text: 'Open in …', link: '/guide/open-in' },
          { text: 'Uncommitted changes', link: '/guide/changes' },
          { text: 'Deploying', link: '/guide/deploy' },
          { text: 'Servers and new sites', link: '/guide/servers' },
        ],
      },
      {
        text: 'Development',
        items: [{ text: 'Development guide', link: '/development' }],
      },
    ],

    socialLinks: [
      { icon: 'github', link: 'https://github.com/elkuku/KMyProjects' },
    ],

    editLink: {
      pattern: 'https://github.com/elkuku/KMyProjects/edit/master/docs/:path',
    },

    footer: {
      message: 'Made with Dart and Flutter.',
    },

    search: {
      provider: 'local',
    },
  },
})
