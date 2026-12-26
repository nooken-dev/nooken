import { describe, expect, it } from 'vitest'
import { advanceTour, chapterFrame, duration, highlights, launcherTime, tourFrame, type TourMode } from '../src/lib/tour'

function frames(mode: TourMode, start: number, target: number, hz = 60) {
  let time = start
  const samples = [time]
  while (time !== target && samples.length < (duration + 1) * hz) {
    time = advanceTour(time, target, 1000 / hz, mode)
    samples.push(time)
  }
  expect(time).toBe(target)
  return samples
}

describe('Moon playback', () => {
  it.each([30, 60, 120])('preserves the arrival and the complete running time at %i Hz', hz => {
    const play = frames('play', 0, 1, hz)
    expect(Math.abs(play.length - 1 - hz * duration)).toBeLessThanOrEqual(1)
    const toFox = frames('navigate', highlights[1], highlights[2], hz)
    const arrival = toFox.filter(t => t >= .745 && t < .801)
    expect(Math.abs(arrival.length / hz - 1.12)).toBeLessThanOrEqual(1 / hz)
  })

  it('never catches up in a single jump after a stall, flick or reversal', () => {
    for (const mode of ['scroll', 'navigate'] as const) {
      const first = advanceTour(.2, 1, 430, mode)
      expect(first).toBeGreaterThan(.2)
      expect(first - .2).toBeLessThan(.025)
      const back = frames(mode, first, 0)
      expect(back.every((t, i) => i === 0 || back[i - 1] > t)).toBe(true)
      expect(back.length).toBeGreaterThan(12)
    }
  })

  it('keeps unrelated panels closed while crossing chapters in either direction', () => {
    const [work, build, done] = highlights
    expect(chapterFrame(launcherTime, 0, work).launcher).toBe(0)
    expect(chapterFrame(work, launcherTime, build).open).toBe(0)
    expect(chapterFrame(build, done, work).builder).toBe(0)
    expect(chapterFrame(work, done, work).open).toBe(1)
    expect(chapterFrame(launcherTime, 0, launcherTime)).toEqual(tourFrame(launcherTime))
    expect(chapterFrame(build, work, build)).toEqual(tourFrame(build))
  })
})
