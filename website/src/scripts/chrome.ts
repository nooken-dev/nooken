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

const menu = document.querySelector<HTMLDetailsElement>('.menu')
if (menu) {
  menu.addEventListener('toggle', () => {
    if (menu.open && !reduced()) animate(menu.querySelector('nav')!, {
      opacity: [0, 1], transform: ['translateY(-6px)', 'translateY(0)'],
    }, { duration: .2 })
  })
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
  const stopFooter = scroll(animate(name, { transform: ['translateY(14%)', 'translateY(0%)'] }, { ease: 'linear' }), {
    target: footer, offset: ['start end', 'end end'],
  })
  return () => { stopBlocks(); stopItems(); stopFooter(); name.style.removeProperty('transform') }
})
