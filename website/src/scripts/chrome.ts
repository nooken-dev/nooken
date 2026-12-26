import { animate, inView, scroll } from 'motion'
import { ease, reduced, rise, whenMatched } from './motion'

const toggle = document.querySelector<HTMLButtonElement>('[data-theme-toggle]')
if (toggle) {
  const label = () => toggle.setAttribute('aria-label',
    document.documentElement.dataset.theme === 'dark' ? toggle.dataset.light! : toggle.dataset.dark!)
  label()
  toggle.hidden = false
  document.addEventListener('landside:theme', label)
  toggle.addEventListener('click', () => {
    document.dispatchEvent(new Event('landside:toggle'))
    if (!reduced()) animate(toggle, { rotate: [-40, 0] }, { duration: .35, ease })
  })
}

const weather = document.querySelector<HTMLFieldSetElement>('.weather')
if (weather) {
  const options = weather.querySelectorAll<HTMLInputElement>('input')
  const sync = () => {
    for (const option of options) option.checked = option.value === document.documentElement.dataset.weather
  }
  sync()
  weather.hidden = false
  document.addEventListener('landside:theme', sync)
  weather.addEventListener('change', event => {
    if (event.target instanceof HTMLInputElement) {
      document.dispatchEvent(new CustomEvent('landside:toggle', { detail: event.target.value }))
    }
  })
}

for (const menu of document.querySelectorAll<HTMLDetailsElement>('.menu, .downloads')) {
  document.addEventListener('keydown', event => {
    if (event.key === 'Escape' && menu.open) {
      menu.open = false
      menu.querySelector('summary')!.focus()
    }
  })
  document.addEventListener('click', event => {
    if (event.target instanceof Element && (event.target.closest('a') || !menu.contains(event.target))) menu.open = false
  })
  document.addEventListener('focusin', event => {
    if (event.target instanceof Element && !menu.contains(event.target)) menu.open = false
  })
}

for (const link of document.querySelectorAll<HTMLAnchorElement>('[data-language]')) {
  link.addEventListener('click', () => { link.hash = location.hash })
}

whenMatched('(prefers-reduced-motion: no-preference)', () => {
  const stopBlocks = inView('[data-rise]', block => rise([...block.children]), { margin: '0px 0px -4% 0px' })
  const stopItems = inView('[data-stagger] > *, [data-enter]', item => rise([item], 36), { margin: '0px 0px -4% 0px' })
  const footer = document.querySelector<HTMLElement>('.close')!
  const name = footer.querySelector<HTMLElement>('[data-name]')!
  const stopFooter = scroll(animate(name, { transform: ['translateY(18%)', 'translateY(0%)'] }, { ease: 'linear' }), {
    target: footer, offset: ['start end', 'end end'],
  })
  return () => { stopBlocks(); stopItems(); stopFooter(); name.style.removeProperty('transform') }
})
