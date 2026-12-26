// @vitest-environment jsdom
import { afterEach, describe, expect, it, vi } from 'vitest'
import { posters, tourFrame } from '../src/lib/tour'
import { moon } from '../src/scripts/moon'

function fallback() {
  vi.stubGlobal('matchMedia', () => ({ matches: false }))
  document.body.innerHTML = `<figure>
    <div class="moon-stage">
      ${posters.map((id, i) => `<picture data-still="${id}" ${i ? 'hidden' : ''}><source><img loading="lazy"></picture>`).join('')}
      <button class="open-desk"></button><div data-orbit></div>
    </div>
    <span class="orbit-info"></span><button data-recenter></button><span data-loading hidden></span>
  </figure>`
  const scene = moon(document.querySelector('.moon-stage')!)
  const shots = [...document.querySelectorAll('picture')]
  return {
    async seek(time: number) {
      scene.seek(time, tourFrame(time).poster)
      await Promise.resolve()
    },
    image: (id: string) => document.querySelector<HTMLImageElement>('[data-still="' + id + '"] img')!,
    visible: () => shots.filter(shot => !shot.hidden).map(shot => shot.dataset.still),
  }
}

afterEach(() => {
  vi.unstubAllGlobals()
  document.body.replaceChildren()
})

describe('Moon while the renderer is loading or unavailable', () => {
  it('keeps one frame visible when an older request finishes last', async () => {
    const { seek, image, visible } = fallback()
    let finish!: () => void
    const slow = new Promise<void>(resolve => { finish = resolve })
    image('desk').decode = () => slow
    image('build').decode = vi.fn().mockResolvedValue(undefined)
    await seek(.2)
    expect(visible()).toEqual(['arrival'])
    await seek(.58)
    await seek(.59)
    expect(image('build').decode).toHaveBeenCalledOnce()
    expect(visible()).toEqual(['build'])
    finish()
    await slow
    await Promise.resolve()
    expect(visible()).toEqual(['build'])
  })

  it('keeps the previous picture if the next one cannot be decoded', async () => {
    const { seek, image, visible } = fallback()
    image('desk').decode = vi.fn().mockRejectedValue(new Error('broken image'))
    await seek(.2)
    expect(visible()).toEqual(['arrival'])
  })
})
