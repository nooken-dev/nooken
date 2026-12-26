import type { Mode, Pane } from './layouts'

export type Point = [number, number]
const clamp = (v: number, min: number, max: number) => Math.max(min, Math.min(max, v))

export function translatePane([x, y, w, h]: Pane, [dx, dy]: Point, bounded = true): Pane {
  const next = (v: number, size: number) => bounded ? Math.min(100 - size, Math.max(0, v)) : v
  return [next(x + dx, w), next(y + dy, h), w, h]
}

export function paneAt(frame: Pane[], [x, y]: Point) {
  return frame.findIndex(([left, top, w, h]) => x >= left && y >= top && x < left + w && y < top + h)
}

export function swap(frame: Pane[], from: number, to: number): Pane[] {
  if (from === to || !frame[to]) return frame
  return frame.map((pane, i) => i === from ? frame[to] : i === to ? frame[from] : pane)
}

// Use a point just past the requested edge. This works on the uneven splits
// in Dwindle as well as the four equal quadrants in Tiled.
export function neighbour(frame: Pane[], index: number, [dx, dy]: Point) {
  const [x, y, w, h] = frame[index]
  return paneAt(frame, [x + w / 2 + dx * (w / 2 + .1), y + h / 2 + dy * (h / 2 + .1)])
}

/** A short swipe advances one pane. A long drag may cross several. */
export function snapColumn(offsets: number[], focus: number, x: number) {
  const delta = x - offsets[focus]
  if (Math.abs(delta) < 7) return focus
  const closest = offsets.reduce((best, left, index) =>
    Math.abs(x - left) < Math.abs(x - offsets[best]) ? index : best, focus)
  if (closest !== focus) return closest
  return Math.max(0, Math.min(offsets.length - 1, focus - Math.sign(delta)))
}


// Only expose the edges the window manager can actually move. The outer
// border of a tiled workspace is fixed. Shared dividers move on either side.
export function resizeEdges(mode: Mode, [x, y, w, h]: Pane) {
  if (mode === 'floating') return 'nesw'
  if (mode === 'niri') return (x > .01 ? 'w' : '') + (x + w < 99.99 ? 'e' : '')
  return (x > .01 ? 'w' : '') + (x + w < 99.99 ? 'e' : '') +
    (y > .01 ? 'n' : '') + (y + h < 99.99 ? 's' : '')
}

export function resizeFrame(frame: Pane[], index: number, edge: string, delta: Point, minimum: Point, floating: boolean): Pane[] {
  const result = frame.map(pane => [...pane] as Pane)
  for (const axis of [0, 1] as const) {
    const near = edge.includes(axis === 0 ? 'w' : 'n')
    if (!near && !edge.includes(axis === 0 ? 'e' : 's')) continue
    const size = axis + 2
    const split = frame[index][axis] + (near ? 0 : frame[index][size])
    if (!floating && (split < .01 || split > 99.99)) continue
    const affected = floating ? [result[index]] : result
    const before = affected.filter(p => Math.abs(p[axis] + p[size] - split) < .01)
    const after = affected.filter(p => Math.abs(p[axis] - split) < .01)
    // A Dwindle divider can touch three panes of different sizes. Clamp
    // the whole group once so rounding cannot open a gap or create overlaps.
    const low = Math.max(-split, ...before.map(p => minimum[axis] - p[size]))
    const high = Math.min(100 - split, ...after.map(p => p[size] - minimum[axis]))
    const change = clamp(delta[axis], Math.min(0, low), Math.max(0, high))
    for (const rect of before) rect[size] += change
    for (const rect of after) { rect[axis] += change; rect[size] -= change }
  }
  return result
}

// Niri keeps the active column centred, unless it's the first or last.
// Rebuild every snap destination from the edited widths.
export function columnFrames(widths: number[]): Pane[][] {
  return widths.map((width, index) => {
    const anchor = index === 0 ? 0 : index === widths.length - 1 ? 100 - width : (100 - width) / 2
    let x = anchor - widths.slice(0, index).reduce((total, w) => total + w, 0)
    return widths.map(w => {
      const pane: Pane = [x, 0, w, 100]
      x += w
      return pane
    })
  })
}

export function resizeColumn(frame: Pane[], index: number, edge: string, dx: number) {
  const widths = frame.map(rect => rect[2])
  const centred = index > 0 && index < widths.length - 1
  widths[index] = clamp(widths[index] + (edge === 'w' ? -dx : dx) * (centred ? 2 : 1), 40, 92)
  return columnFrames(widths)
}
