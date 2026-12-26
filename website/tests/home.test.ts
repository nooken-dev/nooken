// @vitest-environment jsdom
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { frames, modes } from '../src/lib/layouts'
import { gallery } from '../src/scripts/gallery'
import { workspace } from '../src/scripts/workspace'

const get = (selector: string) => document.querySelector<HTMLElement>(selector)!
const press = (target: HTMLElement, key: string, ctrlKey = false) =>
  target.dispatchEvent(new KeyboardEvent('keydown', { key, ctrlKey, bubbles: true }))

beforeEach(() => {
  vi.stubGlobal('matchMedia', (query: string) => ({
    matches: query === '(prefers-reduced-motion: reduce)', addEventListener() {},
  }))
  vi.stubGlobal('IntersectionObserver', class { observe() {} })
})
afterEach(() => {
  document.body.replaceChildren()
  vi.unstubAllGlobals()
})

describe('coastal desktop without WebGL or animation', () => {
  beforeEach(() => {
    document.body.innerHTML = `<section data-frames>
      ${modes.map(mode => '<button data-mode="' + mode + '"></button>').join('')}
      <button data-task data-start="Run" data-read="Read" data-again="Again"><span></span></button>
      <div class="monitor">
        <div data-orbit hidden></div>
        ${['desk', 'shore', 'panda'].map(name => '<picture data-still="' + name + '"' + (name === 'desk' ? '' : ' hidden') + '></picture>').join('')}
        <button data-result hidden></button>
        <div class="room">${'<div class="pane"><button class="pane-control" disabled></button></div>'.repeat(4)}</div>
      </div>
      <button data-replay data-reset="Reset"><span>Replay</span></button>
      <span data-camera-tip hidden></span><button data-recenter hidden></button>
      <button data-pause hidden></button>
      <p data-running hidden></p><p data-done hidden></p><p data-returned hidden></p>
    </section>`
    const panel = get('section')
    panel.dataset.frames = JSON.stringify(frames)
    workspace(panel)
  })

  it('returns from the notification to the same resized and moved floating window', () => {
    get('[data-mode=floating]').click()
    const pane = get('.pane')
    const initial = [pane.style.width, pane.style.left]
    press(get('.pane-control'), 'ArrowRight', true)
    press(get('.pane-control'), 'ArrowRight')
    const changed = [pane.style.width, pane.style.left]
    expect(changed[0]).not.toEqual(initial[0])
    expect(changed[1]).not.toEqual(initial[1])
    get('[data-task]').click()
    expect(get('.room').inert).toBe(true)
    expect(get('[data-still]:not([hidden])').dataset.still).toBe('panda')
    expect(get('[data-result]').hidden).toBe(false)
    expect(get('[data-pause]').hidden).toBe(true)
    get('[data-result]').focus()
    get('[data-result]').click()
    expect(document.activeElement).toBe(get('[data-task]'))
    expect(get('.room').inert).toBe(false)
    expect(get('section').dataset.phase).toBe('returned')
    expect(get('[data-returned]').hidden).toBe(false)
    expect([pane.style.width, pane.style.left]).toEqual(changed)
    expect(document.querySelectorAll('.pane-control')[2].getAttribute('aria-pressed')).toBe('true')
    get('[data-replay]').click()
    expect([pane.style.width, pane.style.left]).toEqual(initial)
  })

  it('lets a layout choice restore the desk, then starts a fresh task', () => {
    get('[data-task]').click()
    get('[data-mode=tiled]').click()
    expect(get('[data-mode][aria-pressed=true]').dataset.mode).toBe('tiled')
    expect(get('[data-task]').textContent).toBe('Again')
    expect(get('[data-returned]').hidden).toBe(true)
    expect(get('[data-still]:not([hidden])').dataset.still).toBe('desk')
    get('[data-task]').click()
    expect(get('[data-task]').textContent).toBe('Read')
    expect(get('[data-returned]').hidden).toBe(true)
    expect(get('[data-done]').hidden).toBe(false)
  })
})

describe('island gallery', () => {
  beforeEach(() => {
    const topic = `<h3><span>Topic</span><button data-topic hidden></button></h3>
      <div class="entry"><p class="explanation"></p>
        <figure><div class="photos"><img><img hidden><button class="enlarge" hidden></button></div>
          <figcaption hidden><button class="sequence"></button>
            <div class="captions"><button aria-pressed="true"></button><button aria-pressed="false"></button></div>
            <button class="sequence"></button>
          </figcaption>
        </figure>
      </div>`
    document.body.innerHTML = '<section><article>' + topic + '</article><article>' + topic + '</article></section>'
    gallery(get('section'))
  })

  it('preserves each section’s selection and wraps with the keyboard and arrows', () => {
    const first = get('.captions button')
    press(first, 'ArrowLeft')
    expect(get('img').hidden).toBe(true)
    expect(document.activeElement).toBe(get('.captions button:last-child'))
    get('article:last-child [data-topic]').click()
    expect(get('.entry').hidden).toBe(true)
    expect(get('article:last-child img').hidden).toBe(false)
    get('[data-topic]').click()
    expect(get('[data-topic]').getAttribute('aria-expanded')).toBe('true')
    expect(get('img').hidden).toBe(true)
    get('.sequence:last-child').click()
    expect(first.getAttribute('aria-pressed')).toBe('true')
    expect(get('img').hidden).toBe(false)
  })

  it('moves keyboard focus between headings without changing the open entry', () => {
    const heading = get('[data-topic]')
    press(heading, 'ArrowUp')
    expect(document.activeElement).toBe(get('article:last-child [data-topic]'))
    expect(get('.entry').hidden).toBe(false)
    press(get('article:last-child [data-topic]'), 'ArrowDown')
    expect(document.activeElement).toBe(heading)
  })
})
