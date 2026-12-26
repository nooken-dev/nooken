import { film } from './film'
import { stories } from './stories'
import { walkthrough } from './walkthrough'
import { weather } from './weather'

stories(document.querySelector<HTMLElement>('[data-stories]')!)

const tour = document.querySelector<HTMLElement>('#tour')
if (tour) walkthrough(tour)

const cinema = document.querySelector<HTMLElement>('[data-cinema]')!
film(cinema)
weather(document.querySelector<HTMLCanvasElement>('.island-effects')!)
