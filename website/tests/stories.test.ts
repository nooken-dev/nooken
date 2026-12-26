// @vitest-environment jsdom
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { stories } from '../src/scripts/stories'

let seek: (value: number) => void
let finish: () => void
let stop: ReturnType<typeof vi.fn>

vi.mock('motion', () => ({
  inView: vi.fn(),
  scroll(fn: typeof seek) {
    seek = fn
    return vi.fn()
  },
  animate(start: number | Element, _to: unknown, options: { onUpdate: typeof seek, onComplete: () => void }) {
    if (typeof start === 'number') {
      options.onUpdate(50)
      finish = options.onComplete
      stop = vi.fn()
      return { stop }
    }
  },
}))

function deferred() {
  let resolve!: () => void
  const done = new Promise<void>(release => { resolve = release })
  return { done, resolve }
}

const flush = async () => { await Promise.resolve(); await Promise.resolve() }

describe('feature photos', () => {
  let photos: HTMLElement[]
  let query: MediaQueryList
  beforeEach(() => {
    query = Object.assign(new EventTarget(), { matches: true }) as MediaQueryList
    vi.stubGlobal('matchMedia', (text: string) => text.includes('min-width') ? query : { matches: false })
    document.body.innerHTML = '<section>' + [0, 1, 2].map(id => `
      <figure class="story-view">
        <div class="views">
          <img><img hidden>
          <button class="enlarge" hidden></button>
          <div class="view-switch" hidden>
            <button aria-pressed="true">First</button>
            <button aria-pressed="false">Second</button>
          </div>
        </div>
      </figure>
      <p data-story="${id}">Story</p>`).join('') + '</section>'
    for (const image of document.images) image.decode = vi.fn().mockResolvedValue(undefined)
    photos = [...document.querySelectorAll<HTMLElement>('.story-view')]
    stories(document.querySelector('section')!)
    seek(0)
  })

  afterEach(() => {
    vi.unstubAllGlobals()
    document.body.replaceChildren()
  })

  it('removes a half-finished wipe on reversal and transfers keyboard focus', async () => {
    photos[0].querySelector<HTMLButtonElement>('[aria-pressed=true]')!.focus()
    seek(.4)
    await flush()
    const midway = photos[1].querySelector<HTMLElement>('.views')!
    expect(midway.style.clipPath).toContain('50%')
    const interrupted = stop
    seek(0)
    await flush()
    expect(interrupted).toHaveBeenCalledOnce()
    expect(midway.style.clipPath).toBe('')
    finish()
    expect(photos[0].contains(document.activeElement)).toBe(true)
    expect(photos.filter(photo => !photo.hidden)).toEqual([photos[0]])
    const active = photos[0].querySelector<HTMLElement>('.views')!
    expect(active.style.clipPath).toBe('')
    expect(active.style.opacity).toBe('')
  })

  it('ignores late decodes after scrolling past a story or changing the layout', async () => {
    const late = deferred()
    photos[1].querySelector('img')!.decode = () => late.done
    seek(.4)
    expect(photos[0].hasAttribute('data-front')).toBe(true)
    seek(.9)
    await flush()
    finish()
    late.resolve()
    await flush()
    expect(photos.filter(photo => !photo.hidden)).toEqual([photos[2]])
    seek(0)
    Object.assign(query, { matches: false })
    query.dispatchEvent(new Event('change'))
    await flush()
    expect(photos.every(photo => !photo.hidden && !photo.inert && !photo.hasAttribute('data-front'))).toBe(true)
  })

  it('keeps the previous photo visible when an undecoded choice is cancelled or fails', async () => {
    const [first, second] = photos[0].querySelectorAll('img')
    const [a, b] = photos[0].querySelectorAll<HTMLButtonElement>('[aria-pressed]')
    const late = deferred()
    second.decode = () => late.done
    b.click()
    expect(first.hidden).toBe(false)
    a.click()
    late.resolve()
    await flush()
    expect(second.hidden).toBe(true)
    second.decode = vi.fn().mockRejectedValue(new Error('unavailable'))
    b.click()
    await flush()
    expect(a.getAttribute('aria-pressed')).toBe('true')
    expect(first.hidden).toBe(false)
    expect(second.hidden).toBe(true)
  })
})
