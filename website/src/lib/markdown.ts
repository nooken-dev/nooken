// Plain Markdown and llms.txt views of the guides and catalog for agents.
// Everything is generated from the same data as the HTML pages, so the two never drift.
import { guideIds, guideNames, guides, playerIds, type GuideId } from './guides'
import { docsUrl, href, labels, type Locale } from './site'

export interface ListedPlugin { id: string; name: string; intro: string; version: string; kind: string; permissions: string[]; command: string; source: string }

const fence = (code: string) => '```sh\n' + code + '\n```'

export function guidePath(id: GuideId, locale: Locale = 'en', base?: string) {
  return href(locale, 'guides/' + id, base).replace(/\/$/, '') + '.md'
}

export function guideMarkdown(id: GuideId, locale: Locale = 'en') {
  const guide = guides(locale)[id]
  const c = labels(locale)
  const parts = [`# ${guideNames(locale)[id]}`, guide.intro, `> ${c.private}`]
  for (const [heading, text, code] of guide.steps) {
    parts.push(`## ${heading}`, text)
    if (code) parts.push(fence(code))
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
    '# Puffin Bay',
    '> A third-person 3D island desktop built with Godot 4.8 and Rust. On Linux it is a full Wayland desktop: real apps run as windows at desks you build by the sea, extended by ZIP plugins and driven by agents over a local MCP server. Mac, Windows and Web trials open a sample island only.',
    'Source access is private. Commands assume a checkout of the repository root unless a guide says otherwise. Agents must follow AGENTS.md in the repository before changing the game.',
    '## Install and run',
    playerIds.map(line).join('\n'),
    '## Build for Puffin Bay',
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
