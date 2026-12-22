import { existsSync } from 'node:fs'
import { describe, expect, it } from 'vitest'
import { artifacts, externalLink, href, locales, trialUrl, url } from '../src/lib/site'
import { plugin, pluginIds } from '../src/lib/catalog'
import { guideIds, guides } from '../src/lib/guides'
import { pluginCommand } from '../src/lib/commands'
import { tour, type Slide } from '../src/lib/media'
import { sampleIds } from '../src/lib/samples'
import { GET as guideImage } from '../src/pages/media/[id].webp'

describe('static addresses', () => {
  it('keeps language and nested destinations under a configured base', () => {
    expect(href('zh', 'marketplace/phone')).toBe('/zh/marketplace/phone/')
    expect(href('pt', 'guides/linux')).toBe('/pt/guides/linux/')
    expect(href('en')).toBe('/')
    expect(url('zh/play/', '/puffin-bay')).toBe('/puffin-bay/zh/play/')
    expect(url('/media/day.webp', '/puffin-bay/')).toBe('/puffin-bay/media/day.webp')
  })

  it('links only to platform guides or the Web landing page without trials', () => {
    expect(trialUrl('pt', 'mac', false)).toBe('/pt/guides/mac/')
    expect(trialUrl('zh', 'windows', false)).toBe('/zh/guides/windows/')
    expect(trialUrl('zh', 'web', false)).toBe('/zh/play/')
    expect(trialUrl('en', 'web', true)).toBe('/play/')
    expect(trialUrl('zh', 'windows', true)).toBe('/trial/windows/PuffinBay-Trial.exe')
    expect(trialUrl('pt', 'mac', true)).toBe('/trial/mac/PuffinBay-Trial.zip')
    expect(url(artifacts.web, '/site/')).toBe('/site/trial/web/island.html')
  })

  it('exposes only configured HTTPS social links', () => {
    expect(externalLink('https://github.com/milewski/puffin-bay')).toBe('https://github.com/milewski/puffin-bay')
    expect(externalLink('javascript:alert(1)')).toBeUndefined()
    expect(externalLink('https://a:b@github.com')).toBeUndefined()
    expect(externalLink()).toBeUndefined()
  })
})

function checkMedia(slide: Slide) {
  expect(slide.caption.trim()).toBeTruthy()
  if (slide.type === 'description') return
  if (!existsSync(`public/media/${slide.image}.webp`)) {
    const response = guideImage({ params: { id: slide.image } })
    expect(response.ok).toBe(true)
    expect(response.headers.get('Content-Type')).toBe('image/webp')
  }
  if (slide.type === 'video') expect(existsSync(`public/media/${slide.video}.mp4`)).toBe(true)
}

describe('content and the source repository', () => {
  it.each(locales)('has guides, media and manifest-backed details in %s', locale => {
    const pages = guides(locale)
    for (const id of guideIds) {
      expect(pages[id].steps.length).toBeGreaterThan(2)
      expect(pages[id].intro).toBeTruthy()
      expect(pages[id].sources.length).toBeGreaterThan(0)
    }
    expect(pages.plugins.steps.some(step => step[2] === pluginCommand('harbor-notes'))).toBe(true)
    expect(pages.plugins.steps.some(step => step[2] === pluginCommand('harbor-notes', true))).toBe(true)
    for (const id of pluginIds) {
      const item = plugin(id, locale)
      expect(item.version).toMatch(/^\d+\.\d+\.\d+$/)
      expect(item.manifest).toMatch(/^(example|puffin)\./)
      expect(item.slides.some(slide => slide.type === 'description')).toBe(true)
      for (const slide of item.slides) checkMedia(slide)
      expect(item.source).toMatch(/^https:\/\/github\.com\/milewski\/puffin-bay\/tree\/main\//)
    }
    tour(locale).forEach(item => checkMedia(item.media))
  })

  it('never treats source or bundled packages as installable ZIPs', () => {
    const samples = pluginIds.filter(id => plugin(id, 'en').command.includes('--install-plugin'))
    expect(samples).toEqual(sampleIds)
    for (const id of sampleIds) {
      expect(pluginCommand(id)).toBe(`~/.local/bin/puffin-bay-mcp --install-plugin './${id}.zip'`)
      expect(pluginCommand(id, true)).toBe(`bash platform/linux/mcp/launch.sh --install-plugin './${id}.zip'`)
    }
    expect(plugin('office', 'en').command).toBe('PUFFIN_EXTERNAL_PLUGINS=office bash scripts/launch/linux.sh')
    expect(plugin('phone', 'en').kind).toBe('bundled')
  })
})
