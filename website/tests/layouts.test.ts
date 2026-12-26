import { describe, expect, it } from 'vitest'
import { frames, layoutFrames } from '../src/lib/layouts'
import { columnFrames, neighbour, paneAt, resizeColumn, resizeEdges, resizeFrame, snapColumn, swap, translatePane } from '../src/lib/window-moves'

describe('arranging application windows', () => {
  it('reads the actual game layouts and rejects invalid frame data', () => {
    expect(frames.dwindle.at(-1)).toHaveLength(4)
    expect(frames.tiled.at(-1)).toHaveLength(4)
    expect(frames.floating.at(-1)).toHaveLength(3)
    expect(() => layoutFrames('const SCENES := []')).toThrow('No Settings')
    expect(() => layoutFrames('const SCENES := {\n"dwindle": [[[0,0,0,100]]]\n}')).toThrow('Invalid Settings')
  })

  it('bounds floating windows without resizing or mutating the starting frame', () => {
    const pane = frames.floating.at(-1)![0]
    const [, , w, h] = pane
    expect(translatePane(pane, [-112, 122])).toEqual([0, 100 - h, w, h])
    expect(translatePane(pane, [116, -102])).toEqual([100 - w, 0, w, h])
    expect(translatePane(pane, [0, 0])).toEqual(pane)
  })

  it('swaps the pointed tile or adjacent tile across unequal splits', () => {
    const frame = frames.dwindle.at(-1)!
    const corner = paneAt(frame, [92, 73])
    expect(corner).toBe(3)
    expect(neighbour(frame, corner, [0, -1])).toBe(1)
    expect(neighbour(frame, 1, [-1, 0])).toBe(0)
    expect(neighbour(frame, corner, [1, 0])).toBe(-1)
    expect(paneAt(frame, [50, 50])).toBe(2)
    const moved = swap(frame, corner, 0)
    expect(moved[0]).toEqual(frame[corner])
    expect(moved[corner]).toEqual(frame[0])
    expect(swap(moved, corner, 0)).toEqual(frame)
    expect(swap(frame, 2, -1)).toBe(frame)
  })

  it('keeps every Dwindle neighbour attached while moving a three-way divider', () => {
    const layout = frames.dwindle.at(-1)!
    const adjusted = resizeFrame(layout, 2, 'nw', [-15, 14], [18, 18], false)
    expect(adjusted).toEqual([
      [0, 0, 35, 100], [35, 0, 65, 64], [35, 64, 40, 36], [75, 64, 25, 36],
    ])
    expect(resizeFrame(layout, 0, 'e', [500, 0], [18, 18], false)[0][2]).toBe(57)
    expect(layout[0]).toEqual([0, 0, 50, 100])
    expect(resizeEdges('dwindle', layout[0])).toBe('e')
    expect(resizeEdges('dwindle', adjusted[3])).toBe('wn')
  })

  it('moves full grid dividers together, even after swapping panes', () => {
    const layout = swap(frames.tiled.at(-1)!, 0, 3)
    const adjusted = resizeFrame(layout, 0, 'nw', [20, -20], [18, 18], false)
    expect(adjusted).toEqual([
      [70, 30, 30, 70], [70, 0, 30, 30], [0, 30, 70, 70], [0, 0, 70, 30],
    ])
    expect(resizeFrame(layout, 0, 'se', [12, 7], [18, 18], false)).toEqual(layout)
  })

  it('lets a floating window resize from any corner without changing another window', () => {
    const layout = frames.floating.at(-1)!
    const adjusted = resizeFrame(layout, 0, 'se', [150, -100], [15, 20], true)
    expect(adjusted[0]).toEqual([7, 10, 93, 20])
    expect(adjusted.slice(1)).toEqual(layout.slice(1))
    expect(resizeFrame(layout, 0, 'nw', [-50, -50], [15, 20], true)[0]).toEqual([0, 0, 63, 76])
    expect(resizeEdges('floating', layout[0])).toBe('nesw')
  })

  it('keeps a resized Niri column centred and both ends reachable', () => {
    const original = frames.niri.slice(0, 3)
    expect(columnFrames([62, 62, 62])).toEqual(original)
    expect(resizeEdges('niri', original[0][0])).toBe('e')
    expect(resizeEdges('niri', original[2][2])).toBe('w')
    const resized = resizeColumn(original[1], 1, 'w', -7)
    expect(resized[1][1]).toEqual([12, 0, 76, 100])
    expect(resized[1][2][0]).toBe(88)
    expect(resized[2][2][0]).toBe(38)
    expect(resizeColumn(resized[0], 0, 'e', -65)[0][0]).toEqual([0, 0, 40, 100])
  })

  it('snaps Niri to the closest column after a long swipe and stays at the ends', () => {
    const offsets = frames.niri.slice(0, 3).map(f => f[0][0])
    expect(snapColumn(offsets, 0, -4)).toBe(0)
    expect(snapColumn(offsets, 0, 9)).toBe(0)
    expect(snapColumn(offsets, 0, -8)).toBe(1)
    expect(snapColumn(offsets, 0, -74)).toBe(2)
    expect(snapColumn(offsets, 2, -95)).toBe(2)
    expect(snapColumn(offsets, 2, -6)).toBe(0)
  })
})
