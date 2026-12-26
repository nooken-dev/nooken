import { existsSync, readFileSync } from 'node:fs'
import { describe, expect, it } from 'vitest'
import { artifacts, externalLink, githubStars, href, locales, trialUrl, url } from '../src/lib/site'
import { communityPlugins, plugin, pluginIds } from '../src/lib/catalog'
import { guideIds, guides } from '../src/lib/guides'
import { pluginCommand } from '../src/lib/commands'
import { tourCopy, posters, tourFrame, highlights, buildings, launcherTime, stops } from '../src/lib/tour'
import { landing } from '../src/lib/landing'
import { type Slide } from '../src/lib/media'
import { sampleIds } from '../src/lib/samples'

describe('static addresses', () => {
  it('renders a genuine zero or a compact star count and handles missing metadata', () => {
    expect(githubStars('0')).toEqual({ number: 0, label: '0' })
    expect(githubStars('6138')).toEqual({ number: 6138, label: '6.1k' })
    expect(githubStars('798')).toEqual({ number: 798, label: '798' })
    for (const invalid of [undefined, '', '-1', 'nan', '1e4', '9007199254740992']) {
      expect(githubStars(invalid)).toBeUndefined()
    }
  })

  it('keeps language and nested destinations under a configured base', () => {
    expect(href('zh', 'marketplace/office')).toBe('/zh/marketplace/office/')
    expect(href('pt', 'guides/linux')).toBe('/pt/guides/linux/')
    expect(href('en')).toBe('/')
    expect(url('zh/play/', '/puffin-bay')).toBe('/puffin-bay/zh/play/')
    expect(url('/media/shore.webp', '/puffin-bay/')).toBe('/puffin-bay/media/shore.webp')
  })

  it('links only to platform guides or the Web landing page without trials', () => {
    expect(trialUrl('pt', 'mac', false)).toBe('/pt/guides/mac/')
    expect(trialUrl('zh', 'windows', false)).toBe('/zh/guides/windows/')
    expect(trialUrl('zh', 'web', false)).toBe('/zh/play/')
    expect(trialUrl('en', 'web', true)).toBe('/play/')
    expect(trialUrl('zh', 'windows', true)).toBe('/trial/windows/Landside-Trial.exe')
    expect(trialUrl('pt', 'mac', true)).toBe('/trial/mac/Landside-Trial.zip')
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
  expect(existsSync('public/media/' + slide.image + '.webp')).toBe(true)
  if (slide.type === 'video') expect(existsSync(`public/media/${slide.video}.mp4`)).toBe(true)
}

describe('content and the source repository', () => {
  it('keeps subtitles in every language in sync with the English narration', () => {
    const tracks = locales.map(locale => {
      const text = readFileSync('public/media/intro-' + locale + '.vtt', 'utf8')
      expect(text.match(/Nooken/g)).toHaveLength(2)
      const [header, ...cues] = text.trim().split(/\r?\n\r?\n/)
      expect(header).toBe('WEBVTT')
      let previous = '00:00:00.000'
      return cues.map(cue => {
        const [range, ...words] = cue.split(/\r?\n/)
        const [start, end] = range.split(' --> ')
        expect(range).toMatch(/^00:00:\d\d\.\d{3} --> 00:00:\d\d\.\d{3}$/)
        expect(previous <= start && start < end).toBe(true)
        expect(words.join('').trim()).toBeTruthy()
        previous = end
        return range
      })
    })
    for (const times of tracks) {
      expect(times).toHaveLength(18)
      expect(times.at(-1)!.split(' --> ')[1] <= '00:00:46.000').toBe(true)
      expect(times).toEqual(tracks[0])
    }
  })

  it('credits repository owners and falls back to English for community listings', () => {
    const item = { name: 'Ferry', repository: 'https://github.com/harbor/ferry', category: 'places' as const, description: { en: 'Ferry', zh: '渡轮' } }
    expect(communityPlugins('pt', [item])[0]).toMatchObject({ publisher: 'harbor', intro: 'Ferry', url: item.repository })
    expect(communityPlugins('zh', [item])[0].intro).toBe('渡轮')
    expect(() => communityPlugins('en', [{ ...item, repository: 'https://example.org/wrong' }])).toThrow()
  })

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
    const { hero, features } = landing(locale)
    for (const video of ['intro', 'intro-small', 'preview', 'preview-4k', 'film-hover']) {
      checkMedia({ type: 'video', image: 'intro', video, caption: hero.photo })
    }
    const tour = tourCopy(locale)
    for (const name of posters) {
      for (const suffix of ['', '-wide']) checkMedia({ type: 'image', image: 'moon-' + name + suffix, caption: tour.description })
    }
    for (const building of buildings) {
      checkMedia({ type: 'image', image: 'moon_' + building, caption: tour.description })
      if (building === buildings[0]) continue
      for (const scene of ['build', 'agent']) for (const suffix of ['', '-wide']) {
        checkMedia({ type: 'image', image: 'moon-' + scene + '-' + building + suffix, caption: tour.description })
      }
    }
    for (const item of ['hud-dock-', 'fox-']) {
      checkMedia({ type: 'image', image: item + locale, caption: tour.description })
    }
    expect(tour.steps).toHaveLength(highlights.length)
    expect(tour.objects).toHaveLength(buildings.length)
    for (const { route } of features.rows) {
      expect(['marketplace', ...guideIds.map(id => 'guides/' + id)]).toContain(route)
    }
    for (const item of features.rows.flatMap(row => row.views)) {
      expect(item.alt.trim()).toBeTruthy()
      expect(existsSync('src/assets/gallery/' + item.image + '.webp')).toBe(true)
    }
  })

  it('never treats source packages as installable ZIPs', () => {
    const samples = pluginIds.filter(id => plugin(id, 'en').command.includes('--install-plugin'))
    expect(samples).toEqual(sampleIds)
    for (const id of sampleIds) {
      expect(pluginCommand(id)).toBe(`~/.local/bin/landside-mcp --install-plugin './${id}.zip'`)
      expect(pluginCommand(id, true)).toBe(`bash platform/linux/mcp/launch.sh --install-plugin './${id}.zip'`)
    }
    expect(plugin('office', 'en').command).toBe('PUFFIN_EXTERNAL_PLUGINS=office bash scripts/launch/linux.sh')
  })
})

describe('the Moon tour', () => {
  it('opens the simulated app, returns to the world, then lets the user read the result', () => {
    const [work, build, done] = highlights.map(tourFrame)
    expect(tourFrame(launcherTime)).toMatchObject({ step: 0, launcher: 1, query: '' })
    expect(tourFrame(.194)).toMatchObject({ step: 0, launcher: 1, query: 'chrome' })
    expect(work).toMatchObject({ step: 0, open: 1, ready: false, poster: 1 })
    expect(build).toMatchObject({ step: 1, open: 0, ready: false, builder: 1, poster: 2 })
    expect(done).toMatchObject({ step: 2, open: 0, ready: true, poster: 3 })
    expect(tourFrame(0)).toMatchObject({ progress: 0, open: 0, ready: false, poster: 0 })
    expect(tourFrame(1).progress).toBe(1)
  })

  it('can rewind and clamps progress while crossing the pin boundaries', () => {
    expect(tourFrame(-.15)).toEqual(tourFrame(0))
    expect(tourFrame(1.1)).toEqual(tourFrame(1))
    for (const t of stops) expect(tourFrame(t).progress).toBe(t === 1 ? 1 : 0)
    for (let i = 0; i <= 100; i++) {
      const state = tourFrame(i / 100)
      expect(state.poster).toBeLessThan(posters.length)
      expect(state.progress).toBeGreaterThanOrEqual(0)
      expect(state.progress).toBeLessThanOrEqual(1)
      if (state.open || state.launcher) expect(state.builder).toBe(0)
      if (state.ready) expect(state.open + state.builder + state.launcher).toBe(0)
    }
  })
})
