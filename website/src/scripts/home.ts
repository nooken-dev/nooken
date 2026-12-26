import { film } from './film'
import { animate, stagger } from 'motion'
import { ease, reduced, rise } from './motion'
import { stories } from './stories'
import { walkthrough } from './walkthrough'
import { weather } from './weather'

if (!reduced() && matchMedia('(min-width: 901px) and (pointer: fine)').matches) {
  // The line masks let each line rise without changing the headline's flow.
  rise([...document.querySelectorAll('.bar')], -12)
  animate('.statement h1 > span > span', {
    transform: ['translateY(102%)', 'translateY(0%)'], opacity: [0, 1],
  }, { duration: .77, delay: stagger(.115), ease: [.16, .83, .23, 1] })
  animate('.statement .lead, .hero-actions', {
    transform: ['translateY(24px)', 'translateY(0px)'], opacity: [0, 1],
  }, { duration: .67, delay: .26, ease })
}
stories(document.querySelector<HTMLElement>('[data-stories]')!)

const tour = document.querySelector<HTMLElement>('#tour')
if (tour) walkthrough(tour)

const cinema = document.querySelector<HTMLElement>('[data-cinema]')!
film(cinema)
weather(document.querySelector<HTMLCanvasElement>('.island-effects')!)
