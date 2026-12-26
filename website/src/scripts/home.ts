import { animate, scroll, stagger } from 'motion'
import { ease, reduced, rise, whenMatched } from './motion'
import { film } from './film'
import { gallery } from './gallery'
import { workspace } from './workspace'

const hero = document.querySelector<HTMLElement>('.hero')!
const landscape = hero.querySelector<HTMLElement>('.landscape')!
const name = hero.querySelector<HTMLElement>('.hero-name')!

if (!reduced()) {
  // A transform on the actions group would also contain the mobile menu.
  rise([document.querySelector('.bar')!], -12)
  animate(name.firstElementChild!, { transform: ['translateY(97%)', 'translateY(0)'] }, {
    duration: .86, ease: [.15, .78, .25, 1],
  })
  animate('.hero-end .statement > *, .showreel', {
    opacity: [0, 1], transform: ['translateY(22px)', 'translateY(0px)'],
  }, { duration: .58, delay: stagger(.08, { startDelay: .16 }), ease })
}

whenMatched('(prefers-reduced-motion: no-preference) and (pointer: fine)', () => {
  const stop = scroll(animate(landscape, {
    transform: ['scale(1)', 'translateY(3.5%) scale(1.09)'],
  }, { ease: 'linear' }), { target: hero, offset: ['start start', 'end start'] })
  return () => { stop(); landscape.style.removeProperty('transform') }
})

film(hero)
workspace(document.querySelector('[data-frames]')!)
gallery(document.querySelector('[data-gallery]')!)
