import { communityPlugins, marketText, plugin, pluginIds } from '../lib/catalog'
import { marketplaceMarkdown } from '../lib/markdown'

const m = marketText('en')
const items = pluginIds.map(id => {
  const item = plugin(id, 'en')
  return { id: item.manifest, name: item.name, intro: item.intro, version: item.version, kind: m[item.kind], permissions: item.permissions, command: item.command, source: item.source }
})
const community = communityPlugins('en').map(({ name, intro, url, publisher }) =>
  `- [${name}](${url}) by ${publisher}. ${intro}`)
const body = marketplaceMarkdown(items) + (community.length ? '\n## Community\n\n' + community.join('\n') + '\n' : '')
export const GET = () => new Response(body, { headers: { 'Content-Type': 'text/markdown; charset=utf-8' } })
