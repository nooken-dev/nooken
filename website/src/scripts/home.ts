// Landing page motion and the one live thing: the island light dial.
import { gsap } from 'gsap'
import { ScrollTrigger } from 'gsap/ScrollTrigger'
import { SplitText } from 'gsap/SplitText'
import { reduced } from './chrome'

gsap.registerPlugin(ScrollTrigger, SplitText)

const $ = <T extends Element = HTMLElement>(selector: string, scope: ParentNode = document) => scope.querySelector<T>(selector)
const $$ = <T extends Element = HTMLElement>(selector: string, scope: ParentNode = document) => Array.from(scope.querySelectorAll<T>(selector))

// ---------- The light dial ----------
const section = $('[data-light-section]')!
const dial = $('.dial', section)!
const thumb = $('[data-thumb]', dial)!
const word = $('[data-light-word]', section)!
const caption = $('[data-caption]', section)!
const buttons = $$<HTMLButtonElement>('[data-pick]', dial)
const scenes = $$<HTMLImageElement>('[data-scene]', section)

function place(button: HTMLButtonElement, instant = false) {
  gsap.to(thumb, { x: button.offsetLeft - thumb.offsetLeft, width: button.offsetWidth, duration: instant || reduced() ? 0 : 0.55, ease: 'back.out(1.4)' })
}
function pick(button: HTMLButtonElement) {
  const light = button.dataset.pick!
  if (section.dataset.light === light) return
  section.dataset.light = light
  for (const other of buttons) other.setAttribute('aria-pressed', String(other === button))
  place(button)
  caption.textContent = button.dataset.caption!
  for (const image of scenes) {
    if (image.dataset.scene === light) image.loading = 'eager'
    gsap.to(image, { opacity: image.dataset.scene === light ? 1 : 0, duration: reduced() ? 0 : 0.7, ease: 'power2.inOut' })
  }
  if (reduced()) { word.textContent = button.dataset.word!; return }
  gsap.timeline()
    .to(word, { yPercent: -60, autoAlpha: 0, duration: 0.22, ease: 'power2.in' })
    .call(() => { word.textContent = button.dataset.word! })
    .fromTo(word, { yPercent: 70, autoAlpha: 0 }, { yPercent: 0, autoAlpha: 1, duration: 0.5, ease: 'back.out(2)' })
  gsap.fromTo(button, { scale: 0.9 }, { scale: 1, duration: 0.5, ease: 'back.out(3)' })
}
for (const button of buttons) button.addEventListener('click', () => pick(button))
dial.addEventListener('keydown', event => {
  const index = buttons.indexOf(document.activeElement as HTMLButtonElement)
  if (index < 0 || (event.key !== 'ArrowLeft' && event.key !== 'ArrowRight')) return
  event.preventDefault()
  const next = buttons[(index + (event.key === 'ArrowRight' ? 1 : buttons.length - 1)) % buttons.length]
  next.focus()
  pick(next)
})
const settle = () => place(buttons.find(button => button.getAttribute('aria-pressed') === 'true')!, true)
gsap.set(thumb, { width: buttons[0].offsetWidth })
settle()
window.addEventListener('resize', settle)
document.fonts?.ready.then(settle)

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
const mm = gsap.matchMedia()
mm.add({ motion: '(prefers-reduced-motion: no-preference)', wide: '(min-width: 1025px)' }, context => {
  const { motion, wide } = context.conditions as { motion: boolean; wide: boolean }
  if (!motion) return

  // Hero: the headline rises out of its lines, then the photograph opens like a shutter.
  const title = $('[data-hero-title]')!
  const arch = $('[data-arch]')!
  const intro = gsap.timeline({ defaults: { ease: 'power4.out' } })
  SplitText.create(title, {
    type: 'lines, chars',
    mask: 'lines',
    autoSplit: true,
    // Returned on its own so a re-split (resize, fonts) restarts it rather than leaving the letters hidden.
    onSplit: self => gsap.from(self.chars, { yPercent: 110, rotate: 6, stagger: 0.025, duration: 0.9, ease: 'power4.out' }),
  })
  intro
    .fromTo(arch, { clipPath: 'inset(100% 0% 0% 0% round 999px 999px 0 0)' }, { clipPath: 'inset(0% 0% 0% 0% round 999px 999px 0 0)', duration: 1.1, ease: 'expo.inOut' }, 0.15)
    .from($$('img', arch), { scale: 1.12, duration: 1.4, ease: 'power3.out' }, 0.15)
    .from('[data-band]', { yPercent: 100, duration: 0.8 }, 0.45)
    .from('[data-band] > *', { y: 20, autoAlpha: 0, stagger: 0.08, duration: 0.6 }, 0.7)

  // The photograph drifts and turns as the hero scrolls away.
  gsap.to(arch, { yPercent: wide ? 18 : 8, rotate: 9, ease: 'none', scrollTrigger: { trigger: '.hero', start: 'top top', end: 'bottom top', scrub: 0.5 } })
  gsap.to(title, { yPercent: -12, ease: 'none', scrollTrigger: { trigger: '.hero', start: 'top top', end: 'bottom top', scrub: 0.5 } })

  // The light section: the dial slides in from the right edge, the frame tilts in.
  gsap.from(dial, { xPercent: 30, rotate: -4, ease: 'none', scrollTrigger: { trigger: section, start: 'top bottom', end: 'top 30%', scrub: 0.6 } })
  gsap.from('[data-shot]', { yPercent: 25, rotate: -9, ease: 'none', scrollTrigger: { trigger: section, start: 'top bottom', end: 'top 25%', scrub: 0.6 } })
  gsap.from($$('h2, p', $('.frame', section)!), { y: 32, autoAlpha: 0, stagger: 0.08, scrollTrigger: { trigger: section, start: 'top 70%' } })

  // Steps walk down the staircase as the page scrolls.
  for (const step of $$('[data-step]')) {
    gsap.from(step.children, { x: wide ? -90 : 0, y: wide ? 0 : 24, autoAlpha: 0, stagger: 0.08, ease: 'power3.out', scrollTrigger: { trigger: step, start: 'top 88%', end: 'top 55%', scrub: 0.7 } })
  }
  gsap.from('[data-clip]', { scale: 0.75, rotate: 8, autoAlpha: 0, duration: 0.9, ease: 'back.out(1.6)', scrollTrigger: { trigger: '[data-clip]', start: 'top 90%' } })

  // The wall of keys pops in tile by tile.
  ScrollTrigger.batch('.tile', {
    start: 'top 92%',
    once: true,
    onEnter: batch => gsap.from(batch, { scale: 0.86, autoAlpha: 0, rotate: () => gsap.utils.random(-5, 5), stagger: { each: 0.03, from: 'random' }, duration: 0.55, ease: 'back.out(1.8)' }),
  })

  // The invitation to try rises word by word.
  SplitText.create('[data-try-title]', {
    type: 'words',
    mask: 'words',
    autoSplit: true,
    onSplit: self => gsap.from(self.words, { yPercent: 110, stagger: 0.07, duration: 0.9, ease: 'power4.out', scrollTrigger: { trigger: '#try', start: 'top 70%' } }),
  })
})
