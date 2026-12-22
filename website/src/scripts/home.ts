// Home page: the live 3D island flown by scroll, plus the key wall.
import { gsap } from 'gsap'
import { ScrollTrigger } from 'gsap/ScrollTrigger'
import { SplitText } from 'gsap/SplitText'
import { reduced } from './chrome'
import type { Island, Shot } from './island/scene'

gsap.registerPlugin(ScrollTrigger, SplitText)

const $ = <T extends Element = HTMLElement>(selector: string, scope: ParentNode = document) => scope.querySelector<T>(selector)
const $$ = <T extends Element = HTMLElement>(selector: string, scope: ParentNode = document) => Array.from(scope.querySelectorAll<T>(selector))

// ---------- Camera shots, one per chapter ----------
// World units are metres on the game's starter island (game/runtime/seed.gd).
const WIDE: Record<string, Shot> = {
  hero: { pos: [16, 21, 46], target: [-9, -1, 4], night: 0 },
  desk: { pos: [9.8, 3.4, 8.6], target: [3.2, .9, 1.2], night: 0 },
  screen: { pos: [3.4, 1.7, 3.7], target: [4.15, 1.2, 1.05], night: .05 },
  apps: { pos: [3.92, 1.36, 1.95], target: [4.15, 1.2, 1.05], night: .05 },
  pip: { pos: [-.4, 2.1, 10.8], target: [-2.4, .7, 4], night: .15 },
  dusk: { pos: [-9, 3.6, 37], target: [3.5, .8, 22], night: .5 },
  night: { pos: [-26, 18, 34], target: [5, -2, 2], night: 1 },
}
// On a phone the cards sit at the bottom, so the subject sits higher and further back.
const NARROW: Record<string, Shot> = {
  hero: { pos: [20, 30, 62], target: [-1, 10, 4], night: 0 },
  desk: { pos: [8.6, 4.6, 10.2], target: [4.1, .3, 1.3], night: 0 },
  screen: { pos: [3.7, 1.9, 4.6], target: [4.0, .9, 1.0], night: .05 },
  apps: { pos: [3.92, 1.36, 1.95], target: [4.15, 1.2, 1.05], night: .05 },
  pip: { pos: [-3.1, 4.2, 10.5], target: [-3.1, -1.2, 3.4], night: .15 },
  dusk: { pos: [-7, 5, 40], target: [2.5, -.6, 22], night: .5 },
  night: { pos: [-30, 26, 44], target: [0, 4, 2], night: 1 },
}

const story = $('[data-story]')
const stage = story && $('[data-stage]', story)
const canvas = stage && $<HTMLCanvasElement>('[data-island]', stage)

function webgl() {
  try { return !!document.createElement('canvas').getContext('webgl2') } catch { return false }
}

function flat(s: Shot) {
  return { px: s.pos[0], py: s.pos[1], pz: s.pos[2], tx: s.target[0], ty: s.target[1], tz: s.target[2], night: s.night }
}

// Without WebGL the poster, a still of the same first shot, stays in place.
const still = () => stage?.querySelector('[data-loading]')?.remove()

if (story && stage && canvas && webgl()) {
  import('./island/scene').then(({ createIsland }) => {
    let island: Island
    try { island = createIsland(canvas, canvas.dataset.models!, canvas.dataset.screen!) } catch { still(); return }
    const narrow = matchMedia('(max-width: 760px)')
    const shots = () => narrow.matches ? NARROW : WIDE
    const order = $$('[data-chapter]', story).map(el => el.dataset.chapter!)
    const cam = flat(shots()[order[0]])
    const apply = () => island.set({ pos: [cam.px, cam.py, cam.pz], target: [cam.tx, cam.ty, cam.tz], night: cam.night })
    apply()

    island.ready.catch(still)
    island.ready.then(() => {
      stage.classList.add('live')
      if (matchMedia('(pointer: fine)').matches) $('[data-hint]', stage)!.hidden = false
    })

    // Scroll flies the camera from shot to shot. Each chapter holds briefly at its shot.
    let flight: gsap.core.Timeline | undefined
    const build = () => {
      flight?.scrollTrigger?.kill(); flight?.kill()
      Object.assign(cam, flat(shots()[order[0]])); apply()
      flight = gsap.timeline({
        defaults: { ease: 'sine.inOut', duration: 1 },
        onUpdate: apply,
        scrollTrigger: { trigger: story, start: 'top top', end: 'bottom bottom', scrub: reduced() ? true : .9 },
      })
      flight.to({}, { duration: .25 })
      order.slice(1).forEach(id => flight!.to(cam, { ...flat(shots()[id]) }).to({}, { duration: .35 }))
    }
    build()
    narrow.addEventListener('change', () => { island.resize(); build(); ScrollTrigger.refresh() })
    window.addEventListener('resize', () => island.resize())

    // Look around: drag to turn the camera, which settles back when let go.
    // With a mouse the view also leans gently toward the pointer.
    const hint = $('[data-hint]', stage)!
    let drag: { x: number; y: number; lx: number; ly: number } | null = null
    const view = { x: 0, y: 0 }
    const fine = matchMedia('(pointer: fine)').matches
    canvas.addEventListener('pointerdown', e => {
      if (e.pointerType !== 'mouse') return
      gsap.killTweensOf(view)
      drag = { x: e.clientX, y: e.clientY, lx: view.x, ly: view.y }
      canvas.setPointerCapture(e.pointerId)
      canvas.classList.add('dragging')
      hint.classList.add('gone')
    })
    canvas.addEventListener('pointermove', e => {
      if (drag) {
        view.x = gsap.utils.clamp(-2.2, 2.2, drag.lx - (e.clientX - drag.x) / 260)
        view.y = gsap.utils.clamp(-1, 1, drag.ly + (e.clientY - drag.y) / 300)
        island.look(view.x, view.y)
      } else if (fine && !reduced() && view.x === 0 && view.y === 0) {
        island.look(((e.clientX / innerWidth) - .5) * .3, ((e.clientY / innerHeight) - .5) * -.2)
      }
    })
    const release = () => {
      if (!drag) return
      drag = null
      canvas.classList.remove('dragging')
      gsap.to(view, { x: 0, y: 0, duration: 1.6, delay: 1.2, ease: 'power3.inOut', onUpdate: () => island.look(view.x, view.y) })
    }
    canvas.addEventListener('pointerup', release)
    canvas.addEventListener('pointercancel', release)

    // Name things under the pointer.
    const tip = $('[data-tip]', stage)!
    island.onHover((label, x, y) => {
      tip.hidden = !label || !!drag
      if (!label) return
      tip.textContent = label
      tip.style.transform = `translate(${x + 18}px, ${y + 14}px)`
    })
  })
} else still()

// ---------- Into the computer: the game's real desktop, then back out ----------
// As the camera reaches the monitor, the screen opens to fill the page with real
// captures of the desktop manager, steps through them, then shrinks back into the world.
const desktop = $('[data-desktop]')
const apps = $('[data-chapter=apps]')
if (desktop && apps) {
  const frames = $$('img', desktop)
  gsap.set(frames.slice(1), { autoAlpha: 0 })
  const dive = gsap.timeline({
    defaults: { ease: 'none' },
    scrollTrigger: { trigger: apps, start: 'top 60%', end: 'bottom 40%', scrub: reduced() ? true : .6 },
  })
  dive.fromTo(desktop, { autoAlpha: 0, scale: .16, borderRadius: 48 }, { autoAlpha: 1, scale: 1, borderRadius: 0, duration: 1, ease: 'power2.in' })
  frames.slice(1).forEach(frame => dive.to(frame, { autoAlpha: 1, duration: .5 }, '+=.6'))
  dive.to({}, { duration: .6 })
    .to(desktop, { autoAlpha: 0, scale: .16, borderRadius: 48, duration: 1, ease: 'power2.out' })
}

// ---------- Keys: press one on the keyboard ----------
const tiles = new Map($$('[data-key]').map(tile => [tile.dataset.key!, tile]))
function hit(tile: HTMLElement) {
  tile.classList.add('hit')
  gsap.fromTo($('.k', tile), { scale: 0.82, rotate: -6 }, { scale: 1, rotate: 0, duration: reduced() ? 0 : 0.6, ease: 'back.out(3)' })
  window.setTimeout(() => tile.classList.remove('hit'), 700)
}
document.addEventListener('keydown', event => {
  const target = event.target as HTMLElement
  if (target.closest('input, textarea, select, [contenteditable]') || event.metaKey || event.altKey) return
  const name = event.key === 'Escape' ? 'esc' : event.ctrlKey ? (event.key.toLowerCase() === 'j' ? 'ctrl j' : '') : event.key.toLowerCase()
  const tile = tiles.get(name)
  if (tile) hit(tile)
})
for (const tile of tiles.values()) tile.addEventListener('pointerdown', () => hit(tile))

// ---------- Videos play only while they are on screen ----------
for (const video of $$<HTMLVideoElement>('video[data-autoplay]')) {
  ScrollTrigger.create({
    trigger: video,
    start: 'top bottom',
    end: 'bottom top',
    onToggle: self => {
      if (self.isActive && !reduced()) { video.preload = 'auto'; video.play().catch(() => {}) }
      else video.pause()
    },
  })
}

// ---------- Motion ----------
gsap.matchMedia().add('(prefers-reduced-motion: no-preference)', () => {
  // The headline rises letter by letter, then the rest of the card follows.
  SplitText.create('[data-chapter=hero] h1', {
    type: 'lines, chars',
    mask: 'lines',
    autoSplit: true,
    onSplit: self => gsap.from(self.chars, { yPercent: 110, rotate: 6, stagger: .025, duration: .9, ease: 'power4.out', delay: .1 }),
  })
  gsap.from('[data-chapter=hero] .card > :not(h1)', { y: 24, autoAlpha: 0, stagger: .08, duration: .7, delay: .5, ease: 'power3.out' })
  // Each chapter card slides in as its shot arrives.
  for (const card of $$('[data-chapter]:not([data-chapter=hero]) .card')) {
    gsap.from(card, { y: 60, rotate: card.closest('.right') ? 2 : -2, autoAlpha: 0, duration: .8, ease: 'back.out(1.4)', scrollTrigger: { trigger: card, start: 'top 85%' } })
  }
  // The wall of keys pops in tile by tile.
  ScrollTrigger.batch('.tile', {
    start: 'top 92%',
    once: true,
    onEnter: batch => gsap.from(batch, { scale: 0.86, autoAlpha: 0, rotate: () => gsap.utils.random(-5, 5), stagger: { each: 0.03, from: 'random' }, duration: 0.55, ease: 'back.out(1.8)' }),
  })
})
