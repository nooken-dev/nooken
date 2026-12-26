import { animate, type AnimationPlaybackControls } from 'motion'
import { ease } from './motion'
import type { Mode, Pane, Storyboard } from '../lib/layouts'
import { columnFrames, neighbour, paneAt, resizeColumn, resizeEdges, resizeFrame, snapColumn, swap, translatePane, type Point } from '../lib/window-moves'

const arrows: Record<string, Point> = { ArrowUp: [0, -1], ArrowDown: [0, 1], ArrowRight: [1, 0], ArrowLeft: [-1, 0] }

export function setupDemo(root: HTMLElement) {
  const frames: Storyboard = JSON.parse(root.dataset.frames!)
  const choices = [...root.querySelectorAll<HTMLButtonElement>('[data-mode]')]
  const panes = [...root.querySelectorAll<HTMLElement>('.pane')]
  const controls = panes.map(pane => pane.querySelector<HTMLButtonElement>('.pane-control')!)
  const room = root.querySelector<HTMLElement>('.room')!
  const replay = root.querySelector<HTMLButtonElement>('[data-replay]')!
  const reduced = matchMedia('(prefers-reduced-motion: reduce)')
  // Positions belong to the current visitor, separate from the replay data.
  const saved = { dwindle: frames.dwindle.at(-1)!, tiled: frames.tiled.at(-1)!, floating: frames.floating.at(-1)! }
  // The last Niri replay keyframe returns to the middle column.
  const compact = matchMedia('(max-width: 600px)').matches
  const initialColumns = compact
    ? columnFrames(frames.niri[0].map(() => 76))
    : frames.niri.slice(0, frames.niri[0].length)
  let columns = initialColumns
  const replayLabel = replay.querySelector('span')!
  const title = replayLabel.textContent
  // Start narrow screens on one readable app. All four layouts stay available.
  let mode: Mode = compact ? 'niri' : 'dwindle'
  let focus = 0
  let timer: number | undefined
  let current = saved.dwindle
  let animation: AnimationPlaybackControls | undefined
  let grab: {
    id: number, pane: number, start: Point, frame: Pane[], bounds: DOMRect,
    moved: boolean, edge: string, horizontal: boolean,
  } | undefined
  const handles = panes.map(pane => [...pane.querySelectorAll<HTMLElement>('[data-edge]')])
  let stack = 1

  function raise(index: number) {
    focus = index
    controls.forEach((button, i) => button.setAttribute('aria-pressed', String(i === focus)))
    panes[index].style.zIndex = String(++stack)
  }

  function grips(frame: Pane[]) {
    handles.forEach((edges, i) => {
      const allowed = frame[i] && (mode !== 'niri' || focus === i) ? resizeEdges(mode, frame[i]) : ''
      for (const handle of edges) handle.hidden = ![...handle.dataset.edge!].every(edge => allowed.includes(edge))
    })
  }
  function draw(frame: Pane[]) {
    current = frame
    frame.forEach(([x, y, width, height], i) => {
      Object.assign(panes[i].style, { left: x + '%', top: y + '%', width: width + '%', height: height + '%' })
    })
  }

  // Reflow the actual applications as the split changes. A rapid second
  // selection continues from the last drawn coordinates without a jump.
  function paint(target: Pane[]) {
    animation?.stop()
    const start = current
    panes.forEach((pane, i) => {
      pane.hidden = i >= target.length
      pane.removeAttribute('data-drop')
      pane.removeAttribute('data-dragging')
    })
    if (reduced.matches || start === target) return draw(target)
    animation = animate(0, 1, {
      duration: .44, ease,
      onUpdate: t => draw(target.map((end, i) => {
        const from = start[i] ?? end
        return end.map((v, j) => from[j] + t * (v - from[j])) as Pane
      })),
      onComplete: () => draw(target),
    })
  }

  function select(value: Mode, index?: number) {
    window.clearTimeout(timer)
    grab = undefined
    // Rebuild stacking in launch order when changing modes. A previously
    // selected tile should never conceal the title of a new floating app.
    if (mode !== value || index === undefined) {
      stack = 1
      for (const pane of panes) pane.style.removeProperty('z-index')
    }
    mode = value
    root.dataset.layout = mode
    const last = frames[mode].at(-1)!
    raise(index ?? (mode === 'niri' ? 1 : mode === 'floating' ? last.length - 1 : 0))
    choices.forEach(button => button.setAttribute('aria-pressed', String(button.dataset.mode === mode)))
    root.querySelectorAll<HTMLElement>('[data-description]').forEach(copy => {
      copy.hidden = copy.dataset.description !== mode
    })
    const frame = mode === 'niri' ? columns[focus] : saved[mode]
    grips(frame)
    paint(frame)
  }

  function start(event: PointerEvent, index: number) {
    if (event.button !== 0 || !event.isPrimary || grab) return
    window.clearTimeout(timer)
    animation?.complete()
    const frame = mode === 'niri' ? columns[focus] : saved[mode]
    grips(frame)
    if (current !== frame) { panes.forEach((pane, i) => { pane.hidden = i >= frame.length }); draw(frame) }
    // Touch browsers may retarget taps to a nearby resize handle even
    // when the contact point is in the title bar.
    const hit = document.elementFromPoint(event.clientX, event.clientY)
    const edge = hit?.closest<HTMLElement>('[data-edge]')
    const side = edge && panes[index].contains(edge) ? edge.dataset.edge! : ''
    const grip = hit?.closest('[data-move-grip]')
    const horizontal = event.pointerType === 'touch' &&
      (!side || side === 'e' || side === 'w') && !grip
    if (!horizontal && mode !== 'niri') raise(index)
    grab = {
      id: event.pointerId, pane: index, start: [event.clientX, event.clientY],
      frame, bounds: room.getBoundingClientRect(), moved: false, edge: side, horizontal,
    }
    controls[index].setPointerCapture(event.pointerId)
  }

  function resize(frame: Pane[], index: number, edge: string, delta: Point, bounds: DOMRect) {
    if (mode === 'niri') return resizeColumn(frame, index, edge, delta[0])[index]
    const minimum: Point = [Math.min(21, 14400 / bounds.width), Math.min(29, 10600 / bounds.height)]
    return resizeFrame(frame, index, edge, delta, minimum, mode === 'floating')
  }

  function move(event: PointerEvent) {
    if (!grab || grab.id !== event.pointerId) return
    const { pane, start, frame, bounds } = grab
    const dx = event.clientX - start[0]
    const dy = event.clientY - start[1]
    if (!grab.moved) {
      // Let the browser take over a vertical swipe before moving the window.
      if (grab.horizontal ? Math.abs(dx) < 10 || Math.abs(dx) <= Math.abs(dy) : Math.hypot(dx, dy) < 4) return
      if (grab.horizontal && mode !== 'niri') raise(pane)
      grab.moved = true
    }
    const delta: Point = [dx * 100 / bounds.width, dy * 100 / bounds.height]
    if (grab.edge) return draw(resize(frame, pane, grab.edge, delta, bounds))
    panes[pane].setAttribute('data-dragging', '')
    if (mode === 'niri') {
      const shift = Math.max(columns.at(-1)![0][0], Math.min(0, frame[0][0] + delta[0]))
      draw(frame.map(rect => translatePane(rect, [shift - frame[0][0], 0], false)))
    } else {
      const target = paneAt(frame, [(event.clientX - bounds.left) * 100 / bounds.width, (event.clientY - bounds.top) * 100 / bounds.height])
      panes.forEach((other, i) => other.toggleAttribute('data-drop', mode !== 'floating' && i === target && i !== pane))
      draw(frame.map((rect, i) => i === pane ? translatePane(rect, delta, mode === 'floating') : rect))
    }
  }

  function finish(event: PointerEvent, cancel = false) {
    if (!grab || event.pointerId !== grab.id) return
    const { pane, moved, bounds, frame, edge } = grab
    grab = undefined
    if (cancel) {
      if (moved) select(mode, focus)
      return
    }
    if (edge) {
      if (mode === 'niri') columns = columnFrames(current.map(rect => rect[2]))
      else saved[mode] = current
      return select(mode, pane)
    }
    if (mode === 'niri') {
      const offsets = columns.map(column => column[0][0])
      return select(mode, moved ? snapColumn(offsets, focus, current[0][0]) : pane)
    }
    if (moved) {
      if (mode === 'floating') saved.floating = current
      else {
        const drop = paneAt(frame, [(event.clientX - bounds.left) * 100 / bounds.width, (event.clientY - bounds.top) * 100 / bounds.height])
        saved[mode] = swap(frame, pane, drop)
      }
    }
    select(mode, pane)
  }

  function key(event: KeyboardEvent, index: number) {
    if (event.key === 'Escape' && grab) { select(mode, focus); return }
    const direction = arrows[event.key]
    if (!direction || event.altKey || event.metaKey || grab) return
    event.preventDefault()
    if (event.ctrlKey) {
      const frame = mode === 'niri' ? columns[focus] : saved[mode]
      const allowed = resizeEdges(mode, frame[index])
      const edge = (direction[0] ? ['e', 'w'] : ['s', 'n']).find(side => allowed.includes(side))
      if (!edge) return
      const step = (edge === 'w' || edge === 'n') ? -4 : 4
      const delta: Point = [direction[0] * step, direction[1] * step]
      if (mode === 'niri') columns = resizeColumn(frame, index, edge, delta[0])
      else saved[mode] = resize(frame, index, edge, delta, room.getBoundingClientRect())
      return select(mode, index)
    }
    if (mode === 'floating') {
      const step = event.shiftKey ? 10 : 4
      const delta: Point = [direction[0] * step, direction[1] * step]
      saved.floating = saved.floating.map((rect, i) => i === index ? translatePane(rect, delta) : rect)
      select(mode, index)
    } else if (mode === 'niri') {
      controls[index + direction[0]]?.focus({ preventScroll: true })
    } else {
      const next = neighbour(saved[mode], index, direction)
      if (next < 0) return
      if (!event.shiftKey) return controls[next].focus({ preventScroll: true })
      saved[mode] = swap(saved[mode], index, next)
      select(mode, index)
    }
  }

  choices.forEach(button => button.addEventListener('click', () => {
    root.dataset.arranged = ''
    select(button.dataset.mode as Mode)
    if (!reduced.matches) animate(button, { scale: [.96, 1] }, { duration: .32, ease })
  }))
  controls.forEach((pane, i) => {
    pane.disabled = false
    pane.addEventListener('pointerdown', event => start(event, i))
    pane.addEventListener('pointermove', move)
    pane.addEventListener('pointerup', event => finish(event))
    pane.addEventListener('pointercancel', event => finish(event, true))
    pane.addEventListener('lostpointercapture', event => finish(event, true))
    pane.addEventListener('keydown', event => key(event, i))
    pane.addEventListener('click', event => { if (!event.detail) select(mode, i) })
    pane.addEventListener('focus', () => { if (!grab && pane.matches(':focus-visible')) select(mode, i) })
  })
  replay.addEventListener('click', () => {
    window.clearTimeout(timer)
    if (mode === 'niri') columns = initialColumns
    else saved[mode] = frames[mode].at(-1)!
    if (reduced.matches) return select(mode)
    function advance(index: number) {
      const step = frames[mode][index]
      if (index === frames[mode].length - 1) return select(mode)
      raise(mode === 'niri' ? index : step.length - 1)
      grips([])
      paint(step)
      timer = window.setTimeout(() => advance(index + 1), 820)
    }
    advance(0)
  })
  function preference() {
    replayLabel.textContent = reduced.matches ? replay.dataset.reset! : title
    select(mode, focus)
  }
  if (compact) {
    current = columns[0]
    root.dataset.arranged = ''
  }
  reduced.addEventListener('change', preference)
  preference()
  root.querySelectorAll<HTMLElement>('[data-interactive]').forEach(element => { element.hidden = false })
  // A transition to the island must settle any partial layout replay before
  // hiding the room. The same nodes and saved rectangles remain in place.
  return {
    leave() {
      if (grab || current !== (mode === 'niri' ? columns[focus] : saved[mode])) select(mode, focus)
      window.clearTimeout(timer)
      animation?.complete()
    },
    showAgent() {
      // Keep all sizes and positions, but make the conversation readable
      // even if it was in an offscreen Niri column or behind another app.
      if (mode === 'niri' || mode === 'floating') select(mode, 2)
    },
  }
}
