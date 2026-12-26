import { animate, frame, motionValue, springValue } from 'motion'
import { ease, reduced } from './motion'

const clamp = (n: number, min: number, max: number) => Math.max(min, Math.min(max, n))

// Keep the page in charge of vertical scrolling. A horizontal swipe or a
// mouse drag orbits the real camera, even while the actors are walking.
function camera(stage: HTMLElement, send: () => void) {
  const control = stage.querySelector<HTMLElement>('[data-orbit]')!
  const root = stage.closest<HTMLElement>('[data-frames]')!
  const reset = root.querySelector<HTMLButtonElement>('[data-recenter]')!
  const hint = root.querySelector<HTMLElement>('[data-camera-tip]')!
  const yaw = springValue<number>(0, { stiffness: 480, damping: 40 })
  const tilt = springValue<number>(0, { stiffness: 480, damping: 40 })
  let active = false
  let start: { id: number, x: number, y: number, angle: number, pitch: number, dragging: boolean } | undefined

  function redraw() {
    const moved = Math.abs(yaw.get()) + Math.abs(tilt.get()) > .2
    hint.hidden = !active || moved
    reset.hidden = !active || !moved
    control.setAttribute('aria-valuenow', String(Math.round(yaw.get())))
    send()
  }
  yaw.on('change', () => frame.render(redraw))
  tilt.on('change', () => frame.render(redraw))
  function adjust(angle: number, pitch: number) {
    yaw.set(clamp(angle, -22, 22))
    tilt.set(clamp(pitch, -4, 10))
  }
  function center() {
    if (reset.matches(':focus-visible')) control.focus({ preventScroll: true })
    adjust(0, 0)
  }
  reset.addEventListener('click', center)
  control.addEventListener('pointerdown', event => {
    if (event.button || !event.isPrimary) return
    start = {
      id: event.pointerId, x: event.clientX, y: event.clientY,
      angle: yaw.get(), pitch: tilt.get(), dragging: event.pointerType !== 'touch',
    }
    if (start.dragging) control.setPointerCapture(event.pointerId)
  })
  control.addEventListener('pointermove', event => {
    if (!start || start.id !== event.pointerId) return
    const dx = event.clientX - start.x
    const dy = event.clientY - start.y
    if (!start.dragging) {
      if (Math.abs(dx) < 10 || Math.abs(dx) <= Math.abs(dy)) return
      start.dragging = true
      control.setPointerCapture(event.pointerId)
    }
    const width = Math.min(1200, stage.clientWidth)
    const vertical = event.pointerType === 'touch' ? 0 : dy * 44 / stage.clientHeight
    adjust(start.angle - dx * 115 / width, start.pitch + vertical)
  })
  function end(event: PointerEvent) {
    if (start?.id === event.pointerId) start = undefined
  }
  control.addEventListener('pointerup', end)
  control.addEventListener('pointercancel', end)
  control.addEventListener('lostpointercapture', end)
  control.addEventListener('dblclick', center)
  control.addEventListener('keydown', event => {
    if (event.altKey || event.ctrlKey || event.metaKey) return
    switch (event.key) {
      case 'ArrowLeft': case 'ArrowDown': adjust(yaw.get() - 8, tilt.get()); break
      case 'ArrowRight': case 'ArrowUp': adjust(yaw.get() + 8, tilt.get()); break
      case 'End': adjust(22, tilt.get()); break
      case 'Home': adjust(-22, tilt.get()); break
      case 'Escape': center(); break
      default: return
    }
    event.preventDefault()
  })
  return {
    yaw, tilt,
    reset() { yaw.jump(0); tilt.jump(0) },
    enable(on: boolean) {
      if (active === on) return
      active = on
      control.hidden = !on
      redraw()
    },
  }
}

// Native rendering and stills are interchangeable. The same clock drives
// the walk, the test output and the notification in both cases.
export function coast(stage: HTMLElement, onReadyChange: () => void) {
  const walk = stage.querySelector<HTMLVideoElement>('[data-walk]')
  const canvas = stage.querySelector<HTMLCanvasElement>('[data-player]')
  const stills = [...stage.querySelectorAll<HTMLPictureElement>('[data-still]')]
  const desktop = matchMedia('(hover: hover) and (pointer: fine)')
  const connection = (navigator as Navigator & {connection?: { saveData?: boolean, effectiveType?: string }}).connection
  const view = camera(stage, send)
  const portrait = matchMedia(walk?.querySelector('source')?.media || 'not all')
  const reveal = motionValue(0)
  reveal.on('change', send)
  let worker: Worker | undefined
  let phase: 'idle' | 'loading' | 'paint' | 'live' | 'failed' = 'idle'
  let blending = false
  let outdoors = false
  let paused = false
  let progress = 0
  let current = 0

  function useStills() {
    return reduced() || connection?.saveData ||
      connection?.effectiveType === 'slow-2g' || connection?.effectiveType === '2g'
  }
  function state() {
    return {
      progress: outdoors ? progress : 0,
      shot: portrait.matches ? .8 : 2, reveal: reveal.get(),
      running: outdoors && !paused && !reduced(),
      yaw: view.yaw.get() * Math.PI / 180, tilt: view.tilt.get(),
    }
  }
  function publish() {
    worker?.postMessage(state())
  }
  function send() {
    if (phase === 'live') frame.render(publish)
  }
  function size() {
    const w = stage.clientWidth, h = stage.clientHeight
    const scale = desktop.matches ? devicePixelRatio : Math.min(devicePixelRatio, Math.sqrt(2_100_000 / (w * h)))
    return { width: Math.round(w * scale), height: Math.round(h * scale) }
  }
  function resize() {
    if (phase === 'paint' || phase === 'live') worker?.postMessage({ ...state(), ...size() })
  }
  // On a cold GPU the first shader link may outlast the whole walk.
  // Until the live camera is ready, play the same path rendered by Godot.
  // Align on startup and resume, never seek continuously during playback.
  function alignWalk() {
    if (!walk || !Number.isFinite(walk.duration)) return
    const target = progress * walk.duration
    if (Math.abs(walk.currentTime - target) > .12) walk.currentTime = target
  }
  walk?.addEventListener('playing', () => {
    if (walk.paused || !outdoors || phase === 'live' || paused) return
    alignWalk()
    walk.hidden = false
  })
  walk?.addEventListener('error', () => { walk.hidden = true })
  function updateClip(live: boolean) {
    if (!walk) return
    const useClip = (!live || blending) && outdoors && progress < 1 && !useStills()
    if (!useClip || paused) {
      walk.pause()
      if (!useClip) walk.hidden = true
    } else if (walk.paused) {
      alignWalk()
      void walk.play().catch(() => { /* Stills follow the same clock. */ })
    }
  }
  function show() {
    // Send view and pause changes even before the first frame, or while
    // background tabs are suspending requestAnimationFrame callbacks.
    if (!outdoors) reveal.jump(0)
    publish()
    const live = phase === 'live' && outdoors && !reduced() && (!paused || !canvas?.hidden)
    if (canvas) {
      if (live && canvas.hidden) {
        // Keep the moving shot underneath during the fade. Dropping it
        // here would expose a static pose in the middle of a step.
        // First match the clip's crop, then ease the real lens out to the
        // available aspect ratio without resizing the WebGL backing store.
        blending = !!walk && !walk.hidden
        animate(reveal, 1, { duration: .8, delay: .22, ease })
        animate(canvas, { opacity: [0, 1] }, { duration: .22 }).then(() => {
          blending = false
          if (!canvas.hidden) updateClip(true)
        })
      }
      canvas.hidden = !live
    }
    updateClip(live)
    view.enable(live && !paused)
    if (!live) {
      for (const prop of ['--panda-x', '--panda-y', '--desk-x', '--desk-y']) stage.style.removeProperty(prop)
    }
  }
  function fail() {
    const wasLive = phase === 'live'
    phase = 'failed'
    worker?.terminate()
    worker = undefined
    canvas?.removeAttribute('data-ready')
    if (wasLive) onReadyChange()
  }
  function load() {
    if (!canvas || phase !== 'idle' || useStills()) return
    if (!window.WebAssembly || !window.WebGL2RenderingContext || !canvas.transferControlToOffscreen || !window.Worker) return
    phase = 'loading'
    try {
      worker = new Worker(canvas.dataset.player!, { name: 'Landside coast' })
      worker.onerror = fail
      worker.onmessage = ({ data }) => {
        if (data.type === 'coast-error') return fail()
        if (data.type === 'coast-ready') {
          // The worker can submit its first frame well before the browser
          // can composite it. Keep the camera inert until the next paint.
          phase = 'paint'
          resize()
          frame.render(() => {
            if (phase !== 'paint') return
            phase = 'live'
            canvas.dataset.ready = ''
            onReadyChange()
          })
        } else if (data.type === 'coast-anchor' && phase !== 'loading' && outdoors && !reduced()) {
          const name = data.target === 'desk' ? 'desk' : 'panda'
          stage.style.setProperty('--' + name + '-x', data.x * 100 + '%')
          stage.style.setProperty('--' + name + '-y', data.y * 100 + '%')
        }
      }
      const offscreen = canvas.transferControlToOffscreen()
      worker.postMessage({ ...state(), ...size(), canvas: offscreen }, [offscreen])
    } catch {
      fail()
    }
  }
  portrait.addEventListener('change', () => {
    // Video sources are selected on load, unlike responsive pictures.
    if (!walk?.currentSrc) return
    walk.hidden = true
    walk.load()
    show()
  })
  if (canvas) {
    new ResizeObserver(resize).observe(stage)
    desktop.addEventListener('change', resize)
  }

  function seek(time: number) {
    progress = time
    const next = !outdoors || time < .24 ? 0 : time < .82 ? 1 : 2
    if (current !== next) {
      stills[current].hidden = true
      current = next
      stills[current].hidden = false
      if (phase !== 'live' && !reduced() && (!walk || walk.hidden)) {
        animate(stills[current], { opacity: [.7, 1] }, { duration: .38 })
      }
    }
    send()
  }

  return {
    get live() { return phase === 'live' },
    seek,
    update(away: boolean, hold: boolean, visible: boolean, time: number) {
      outdoors = away
      paused = hold
      seek(time)
      if (!outdoors) view.reset()
      // Touch devices wait for an explicit trip outside.
      if (visible && (desktop.matches || outdoors)) load()
      show()
    },
  }
}
