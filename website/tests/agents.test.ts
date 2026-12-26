import { describe, expect, it } from 'vitest'
import { guideIds, guides, stepId } from '../src/lib/guides'
import { guideMarkdown, guidePath, llmsFull, llmsIndex, marketplaceMarkdown } from '../src/lib/markdown'
import { locales, trialFile, trialUrl } from '../src/lib/site'

describe('agent documentation', () => {
  it('keeps step targets unique and addressable across translations', () => {
    for (const id of guideIds) {
      const steps = guides('en')[id].steps
      const anchors = steps.map((_, index) => stepId(id, index))
      expect(new Set([...anchors, 'sources']).size).toBe(anchors.length + 1)
      for (const anchor of anchors) expect(anchor).toMatch(/^[a-z0-9]+(-[a-z0-9]+)*$/)
      for (const locale of locales) expect(guides(locale)[id].steps).toHaveLength(steps.length)
    }
  })

  it('labels configuration examples and Windows commands with the correct syntax', () => {
    for (const locale of locales) {
      expect(guideMarkdown('mcp', locale)).toContain('```toml\n[mcp_servers.puffin-bay]')
      expect(guideMarkdown('mcp', locale)).toContain('```powershell\nwsl.exe')
      expect(guideMarkdown('windows', locale)).toContain('```powershell\n.\\Landside-Trial.exe')
      expect(guideMarkdown('wsl', locale)).toContain('```powershell\nwsl --install')
      expect(guideMarkdown('utm', locale)).toContain('PUFFIN_RENDERER=gl')
      for (const id of ['wsl', 'utm'] as const) {
        expect(guideMarkdown(id, locale)).toContain('install.sh --mode alongside')
        expect(guideMarkdown(id, locale)).not.toContain('Landside-Trial.exe')
      }
      expect(guideMarkdown('assets', locale).match(/```json\n/g)).toHaveLength(2)
    }
  })

  it('renders every guide in every language as clean Markdown with its commands', () => {
    for (const locale of locales) for (const id of guideIds) {
      const text = guideMarkdown(id, locale)
      expect(text).not.toMatch(/<[a-z]/i)
      expect(text.match(/^# /gm)).toHaveLength(1)
      for (const [heading, , code, syntax = 'sh'] of guides(locale)[id].steps) {
        expect(text).toContain('## ' + heading)
        if (code) expect(text).toContain('```' + syntax + '\n' + code + '\n```')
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
    expect(text.startsWith('# Nooken\n\n> ')).toBe(true)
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
    expect(trialFile('trial/mac/Landside-Trial.zip', 'https://dl.example.com/builds')).toBe('https://dl.example.com/builds/trial/mac/Landside-Trial.zip')
    expect(trialUrl('en', 'windows', true, 'https://dl.example.com/')).toBe('https://dl.example.com/trial/windows/Landside-Trial.exe')
    expect(trialUrl('en', 'web', true, 'https://dl.example.com/')).toBe('/play/')
  })
})
