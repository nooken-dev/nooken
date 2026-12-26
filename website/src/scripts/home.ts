import { film } from './film'
import { animate, stagger } from 'motion'
import { ease, reduced, rise } from './motion'
import { stories } from './stories'
import { walkthrough } from './walkthrough'

if (!reduced() && matchMedia('(min-width: 901px) and (pointer: fine)').matches) {
  // The line masks let each line rise without changing the headline's flow.
  rise([...document.querySelectorAll('.bar')], -12)
  animate('.statement h1 > span > span', {
    transform: ['translateY(102%)', 'translateY(0%)'], opacity: [0, 1],
  }, { duration: .77, delay: stagger(.115), ease: [.16, .83, .23, 1] })
  animate('.statement .lead', {
    transform: ['translateY(24px)', 'translateY(0px)'], opacity: [0, 1],
  }, { duration: .67, delay: .26, ease })
  animate('.showreel', {
    transform: ['translateY(32px) scale(.97)', 'translateY(0px) scale(1)'], opacity: [.3, 1],
  }, { duration: .74, delay: .28, ease })
  rise([...document.querySelectorAll('.hero .tour-link')], 12)
}
stories(document.querySelector<HTMLElement>('[data-stories]')!)

const tour = document.querySelector<HTMLElement>('#tour')
if (tour) walkthrough(tour)

const cinema = document.querySelector<HTMLElement>('[data-cinema]')!
film(cinema)
