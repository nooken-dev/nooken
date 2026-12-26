// Plain Markdown and llms.txt views of the guides and catalog for agents.
// Everything is generated from the same data as the HTML pages, so the two never drift.
import { guideIds, guideNames, guides, playerIds, type GuideId } from './guides'
import { docsUrl, href, labels, type Locale } from './site'

export interface ListedPlugin { id: string; name: string; intro: string; version: string; kind: string; permissions: string[]; command: string; source: string }

const fence = (code: string, syntax = 'sh') => '```' + syntax + '\n' + code + '\n```'

export function guidePath(id: GuideId, locale: Locale = 'en', base?: string) {
  return href(locale, 'guides/' + id, base).replace(/\/$/, '') + '.md'
}

export function guideMarkdown(id: GuideId, locale: Locale = 'en') {
  const guide = guides(locale)[id]
  const c = labels(locale)
  const parts = [`# ${guideNames(locale)[id]}`, guide.intro]
  if (guide.links) parts.push(guide.links.map(([label, link]) => `[${label}](${link})`).join(' · '))
  for (const [heading, text, code, syntax] of guide.steps) {
    parts.push(`## ${heading}`, text)
    if (code) parts.push(fence(code, syntax))
  }
  parts.push(`## ${c.github}`, guide.sources.map(path => `- [${path}](${docsUrl(path)})`).join('\n'))
  return parts.join('\n\n') + '\n'
}

export function marketplaceMarkdown(items: ListedPlugin[], locale: Locale = 'en') {
  const c = labels(locale)
  const parts = [`# ${c.marketplace}`]
  for (const item of items) {
    parts.push(`## ${item.name}`,
      `${item.intro}\n\n- ID: \`${item.id}\`\n- Version: ${item.version}\n- Package: ${item.kind}\n- Permissions: ${item.permissions.length ? item.permissions.join(', ') : 'none listed'}\n- Source: ${item.source}`,
      fence(item.command))
  }
  return parts.join('\n\n') + '\n'
}

/** The llms.txt index (https://llmstxt.org): a title, a summary and links to clean Markdown. */
export function llmsIndex(site: string, base = '/') {
  const root = (path: string) => site.replace(/\/$/, '') + path
  const names = guideNames('en')
  const intro = guides('en')
  const line = (id: GuideId) => `- [${names[id]}](${root(guidePath(id, 'en', base))}): ${intro[id].intro}`
  return [
    '# Nooken',
    '> Nooken is an open-source Linux window manager and Wayland compositor inside a playable 3D island. Each desk has its own apps, window layouts and workspaces. The Mac, Windows and Web trials let you explore the island without native apps.',
    'Run commands from the repository root unless a guide says otherwise. Agents must follow AGENTS.md in the repository before changing the game.',
    '## Install and run',
    playerIds.map(line).join('\n'),
    '## Build for Nooken',
    guideIds.filter(id => !(playerIds as readonly string[]).includes(id)).map(line).join('\n'),
    '## Marketplace',
    `- [Plugin catalog](${root(href('en', 'marketplace', base).replace(/\/$/, '') + '.md')}): every listed plugin with its manifest ID, version, permissions and copy-paste install command.`,
    '## Optional',
    `- [Full text](${root(base.replace(/\/$/, '') + '/llms-full.txt')}): every guide in one file.`,
  ].join('\n\n') + '\n'
}

export function llmsFull() {
  return guideIds.map(id => guideMarkdown(id)).join('\n---\n\n')
}
