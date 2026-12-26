import { animate, frame, inView, springValue } from 'motion'
import { buildings } from '../lib/tour'
import { reduced } from './motion'
import { imageReady } from './viewer'

const clamp = (n: number, min: number, max: number) => Math.max(min, Math.min(max, n))

// Keep the page in charge of vertical scrolling. A horizontal swipe or a
// mouse drag orbits the real camera, even while the actors are walking.
function camera(stage: HTMLElement, send: () => void) {
  const control = stage.querySelector<HTMLElement>('[data-orbit]')!
  const figure = stage.closest('figure')!
  const hint = figure.querySelector<HTMLElement>('.orbit-info')!
  const reset = figure.querySelector<HTMLButtonElement>('[data-recenter]')!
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
    yaw.set(clamp(angle, -40, 40))
    tilt.set(clamp(pitch, -6, 16))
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
      case 'End': adjust(40, tilt.get()); break
      case 'Home': adjust(-40, tilt.get()); break
      case 'Escape': center(); break
      default: return
    }
    event.preventDefault()
  })
  return {
    yaw, tilt,
    enable(on: boolean) {
      active = on
      control.hidden = !on
      redraw()
    },
  }
}

// Run the export on its own OffscreenCanvas. The fallback photo and app
// controls stay usable while WebAssembly loads or if acceleration is absent.
export function moon(stage: HTMLElement) {
  const player = stage.querySelector<HTMLCanvasElement>('[data-player]')
  const stills = [...stage.querySelectorAll<HTMLPictureElement>('[data-still]')]
  const loading = stage.closest('figure')!.querySelector<HTMLElement>('[data-loading]')!
  const wide = matchMedia('(min-width: 980px) and (min-aspect-ratio: 6/5)')
  const desktop = matchMedia('(hover: hover) and (pointer: fine)')
  const view = camera(stage, send)
  const desk = stage.querySelector<HTMLButtonElement>('.open-desk')!
  let worker: Worker | undefined
  let ready = false
  let visible = false
  let progress = 0
  let poster = 0
  let item = 0
  let entry = 1
  let distance = 0
  let paused = reduced()
  let width = 0, height = 0

  function state() {
    return {
      progress, entry, distance, item, wide: wide.matches, yaw: view.yaw.get() * Math.PI / 180,
      tilt: view.tilt.get(), running: visible && !document.hidden && !paused,
    }
  }
  function publish() {
    if (ready) worker?.postMessage(state())
  }
  function send() {
    frame.render(publish)
  }
  function resize() {
    // Render desktop at the display's pixel density. Keep the smaller
    // backing store on touch devices to reduce GPU work during a swipe.
    const w = stage.clientWidth, h = stage.clientHeight
    if (!w || !h) return
    const scale = desktop.matches ? devicePixelRatio : Math.min(devicePixelRatio, Math.sqrt(2_100_000 / (w * h)))
    width = Math.round(w * scale)
    height = Math.round(h * scale)
    if (ready) worker?.postMessage({ ...state(), width, height })
  }
  // Avoid fetching 4K stills behind the live scene. While it starts, keep
  // the last frame visible if a scroll overtakes a network request.
  async function swapStill(index: number) {
    const next = stills[index]
    if (!next.hidden || !await imageReady(next.querySelector('img')!)) return
    if (index !== poster || (ready && !paused)) return
    for (const still of stills) still.hidden = still !== next
  }
  function updateStills() {
    const suffix = item ? '-' + buildings[item] : ''
    for (const name of ['build', 'agent']) {
      const pic = stage.querySelector<HTMLPictureElement>('[data-still="' + name + '"]')!
      const base = 'moon-' + name + suffix
      const image = pic.querySelector('img')!
      if (image.src.endsWith(base + '.webp')) continue
      const directory = image.src.slice(0, image.src.lastIndexOf('/') + 1)
      pic.querySelector('source')!.srcset = directory + base + '-wide.webp'
      image.src = directory + base + '.webp'
    }
    void swapStill(poster)
  }
  function show() {
    const active = ready && !paused
    loading.hidden = true
    if (player) player.hidden = !active
    view.enable(active)
    if (!active) {
      updateStills()
      desk.hidden = true
      stage.style.removeProperty('--fox-x')
      stage.style.removeProperty('--fox-y')
    }
  }
  function fallback() {
    ready = false
    worker?.terminate()
    player?.removeAttribute('data-ready')
    show()
  }

  if (player) {
    const connection = (navigator as Navigator & { connection?: { saveData?: boolean, effectiveType?: string } }).connection
    function load() {
      if (!player || worker || document.hidden || paused || connection?.saveData) return
      if (connection?.effectiveType === 'slow-2g' || connection?.effectiveType === '2g') return
      if (!window.WebAssembly || !window.WebGL2RenderingContext || !player.transferControlToOffscreen || !window.Worker) return
      try {
        worker = new Worker(player.dataset.player!, { name: 'Landside Moon' })
        loading.hidden = false
        worker.onerror = fallback
        worker.onmessage = ({ data }) => {
          if (data.type === 'moon-ready') {
            ready = true
            resize()
            show()
            player.setAttribute('data-ready', '')
            if (!paused) animate(player, { opacity: [0, 1] }, { duration: .35 })
          } else if (data.type === 'moon-anchor' && ready && !paused) {
            const target = data.target === 'desk' ? 'desk' : 'fox'
            stage.style.setProperty('--' + target + '-x', data.x * 100 + '%')
            stage.style.setProperty('--' + target + '-y', data.y * 100 + '%')
            if (target === 'desk') desk.hidden = progress >= .122 || data.x < .07 || data.x > .95
          } else if (data.type === 'moon-error') fallback()
        }
        resize()
        const canvas = player.transferControlToOffscreen()
        worker.postMessage({ ...state(), width, height, canvas }, [canvas])
      } catch {
        fallback()
      }
    }
    new ResizeObserver(resize).observe(stage)
    // A visit to the film alone should never download Godot. Start warming
    // on the way down, while the stills already let the visitor interact.
    inView(stage, () => {
      if (window.scrollY) load()
      else window.addEventListener('scroll', load, { passive: true, once: true })
      return () => window.removeEventListener('scroll', load)
    }, { margin: '0px 0px 40% 0px' })
    inView(stage, () => {
      visible = true
      if (window.scrollY) load()
      send()
      return () => { visible = false; publish() }
    })
    wide.addEventListener('change', send)
    desktop.addEventListener('change', resize)
    document.addEventListener('visibilitychange', () => {
      if (visible && window.scrollY) load()
      publish()
    })
    matchMedia('(prefers-reduced-motion: reduce)').addEventListener('change', event => {
      paused = event.matches
      if (!paused && visible && window.scrollY) load()
      show()
      publish()
    })
  }

  return {
    seek(time: number, next: number) {
      progress = time
      if (poster !== next) {
        poster = next
        if (!ready || paused) void swapStill(next)
      }
      if (time >= .122) desk.hidden = true
      send()
    },
    enter(amount: number) { entry = amount; send() },
    pullBack(amount: number) { distance = amount; send() },
    build(index: number) {
      item = index
      if (!ready || paused) updateStills()
      send()
    },
  }
}
