import { describe, expect, it } from 'vitest'
import { guideIds, guides } from '../src/lib/guides'
import { guideMarkdown, guidePath, llmsFull, llmsIndex, marketplaceMarkdown } from '../src/lib/markdown'
import { locales, trialFile, trialUrl } from '../src/lib/site'

describe('agent documentation', () => {
  it('renders every guide in every language as clean Markdown with its commands', () => {
    for (const locale of locales) for (const id of guideIds) {
      const text = guideMarkdown(id, locale)
      expect(text).not.toMatch(/<[a-z]/i)
      expect(text.match(/^# /gm)).toHaveLength(1)
      for (const [heading, , code] of guides(locale)[id].steps) {
        expect(text).toContain('## ' + heading)
        if (code) expect(text).toContain('```sh\n' + code + '\n```')
      }
    }
  })

  it('addresses the Markdown beside each localized page', () => {
    expect(guidePath('mcp')).toBe('/guides/mcp.md')
    expect(guidePath('plugins', 'zh')).toBe('/zh/guides/plugins.md')
    expect(guidePath('linux', 'pt', '/puffin-bay/')).toBe('/puffin-bay/pt/guides/linux.md')
  })

  it('follows the llms.txt layout and links every guide', () => {
    const text = llmsIndex('https://example.com', '/site/')
    expect(text.startsWith('# Puffin Bay\n\n> ')).toBe(true)
    for (const id of guideIds) expect(text).toContain(`(https://example.com/site/guides/${id}.md)`)
    expect(text).toContain('(https://example.com/site/marketplace.md)')
    expect(text).toContain('(https://example.com/site/llms-full.txt)')
    expect(llmsIndex('', '/')).toContain('](/guides/linux.md)')
    expect(llmsFull().match(/^# /gm)).toHaveLength(guideIds.length)
  })

  it('lists plugins with a copy-paste install command', () => {
    const text = marketplaceMarkdown([{ id: 'puffin.hermes', name: 'Hermes', intro: 'Visitor.', version: '1.3.0', kind: 'Source', permissions: [], command: 'run me', source: 'https://github.com/x/y' }])
    expect(text).toContain('## Hermes')
    expect(text).toContain('- Permissions: none listed')
    expect(text).toContain('```sh\nrun me\n```')
  })
})

describe('trial downloads', () => {
  it('serves files from a separate download host when configured', () => {
    expect(trialFile('trial/mac/PuffinBay-Trial.zip', 'https://dl.example.com/builds')).toBe('https://dl.example.com/builds/trial/mac/PuffinBay-Trial.zip')
    expect(trialUrl('en', 'windows', true, 'https://dl.example.com/')).toBe('https://dl.example.com/trial/windows/PuffinBay-Trial.exe')
    expect(trialUrl('en', 'web', true, 'https://dl.example.com/')).toBe('/play/')
  })
})
