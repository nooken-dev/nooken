// Shared behaviour on every page: appearance toggle, menu, language links and the
// motion every page gets (section entrances, button feedback, the footer name).
import { gsap } from 'gsap'
import { ScrollTrigger } from 'gsap/ScrollTrigger'

gsap.registerPlugin(ScrollTrigger)
gsap.defaults({ ease: 'power3.out', duration: 0.8 })

const root = document.documentElement
const toggle = document.querySelector<HTMLButtonElement>('[data-theme-toggle]')
const setLabel = () => toggle?.setAttribute('aria-label', root.dataset.theme === 'dark' ? toggle.dataset.light! : toggle.dataset.dark!)
setLabel()
document.addEventListener('puffin:theme', setLabel)
toggle?.addEventListener('click', () => {
  const next = root.dataset.theme === 'dark' ? 'light' : 'dark'
  ;(window as unknown as { puffinTheme: (theme: string) => void }).puffinTheme(next)
  gsap.fromTo(toggle, { rotate: -90, scale: 0.6 }, { rotate: 0, scale: 1, duration: 0.6, ease: 'back.out(2.2)' })
})

const menu = document.querySelector<HTMLDetailsElement>('.menu')
document.addEventListener('keydown', event => {
  if (event.key === 'Escape' && menu?.open) {
    menu.open = false
    menu.querySelector('summary')!.focus()
  }
})
menu?.addEventListener('toggle', () => {
  if (menu.open && !reduced()) gsap.from(menu.querySelectorAll('nav > *'), { y: 24, autoAlpha: 0, stagger: 0.05, duration: 0.45 })
})
for (const link of document.querySelectorAll<HTMLAnchorElement>('[data-language]')) {
  link.addEventListener('click', () => { link.hash = location.hash })
}

export const reduced = () => matchMedia('(prefers-reduced-motion: reduce)').matches

const mm = gsap.matchMedia()
mm.add('(prefers-reduced-motion: no-preference)', () => {
  // Every block marked data-rise brings its children in one after another as it enters.
  ScrollTrigger.batch('[data-rise]', {
    start: 'top 86%',
    once: true,
    onEnter: blocks => blocks.forEach(block => gsap.from(block.children, { y: 28, autoAlpha: 0, stagger: 0.075, duration: 0.7 })),
  })
  // Lists marked data-stagger bring their items in as a cascade.
  ScrollTrigger.batch('[data-stagger] > *', {
    start: 'top 92%',
    once: true,
    onEnter: items => gsap.from(items, { y: 24, autoAlpha: 0, stagger: 0.05, duration: 0.6 }),
  })
  // The footer's name climbs out of the bottom edge as the page closes.
  const name = document.querySelector('[data-name]')
  if (name) gsap.fromTo(name, { yPercent: 60 }, { yPercent: 18, ease: 'none', scrollTrigger: { trigger: '.close', start: 'top bottom', end: 'bottom bottom', scrub: 0.6 } })

  // Buttons lean toward the pointer a little.
  const fine = matchMedia('(pointer: fine)').matches
  if (fine) for (const button of document.querySelectorAll<HTMLElement>('.btn')) {
    const x = gsap.quickTo(button, 'x', { duration: 0.4, ease: 'power3' })
    const y = gsap.quickTo(button, 'y', { duration: 0.4, ease: 'power3' })
    button.addEventListener('pointermove', event => {
      const box = button.getBoundingClientRect()
      x((event.clientX - box.left - box.width / 2) * 0.18)
      y((event.clientY - box.top - box.height / 2) * 0.3)
    })
    button.addEventListener('pointerleave', () => { x(0); y(0) })
  }
})

document.fonts?.ready.then(() => ScrollTrigger.refresh())
