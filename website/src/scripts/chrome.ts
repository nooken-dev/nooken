import { animate, inView, scroll } from 'motion'
import { ease, reduced, rise, whenMatched } from './motion'

const toggle = document.querySelector<HTMLButtonElement>('[data-theme-toggle]')
if (toggle) {
  const label = () => toggle.setAttribute('aria-label',
    document.documentElement.dataset.theme === 'dark' ? toggle.dataset.light! : toggle.dataset.dark!)
  label()
  toggle.hidden = false
  document.addEventListener('nooken:theme', label)
  toggle.addEventListener('click', () => {
    document.dispatchEvent(new Event('nooken:toggle'))
    if (!reduced()) animate(toggle, { rotate: [-40, 0] }, { duration: .35, ease })
  })
}

const weather = document.querySelector<HTMLDetailsElement>('.weather')
if (weather) {
  const summary = weather.querySelector('summary')!
  const options = [...weather.querySelectorAll('button')]
  // Warm only the current crop. CSS owns the asset URLs and remains a no-script fallback.
  const paintings = new Map<string, HTMLImageElement>()
  let request = 0
  function preload() {
    const css = getComputedStyle(document.body)
    for (const { value } of options) {
      const src = css.getPropertyValue('--art-' + value).match(/url\(["']?([^"')]+)["']?\)/)?.[1]
      if (!src) continue
      const image = new Image()
      image.fetchPriority = value === document.documentElement.dataset.weather ? 'high' : 'low'
      image.src = src
      paintings.set(value, image)
      void image.decode().catch(() => {})
    }
  }
  preload()
  matchMedia('(max-aspect-ratio: 9/10)').addEventListener('change', preload)
  const sync = () => {
    for (const option of options) {
      const active = option.value === document.documentElement.dataset.weather
      option.setAttribute('aria-pressed', String(active))
      if (active) {
        summary.replaceChildren(option.querySelector('svg')!.cloneNode(true))
        summary.setAttribute('aria-label', [summary.title, option.textContent.trim()].join(', '))
      }
    }
  }
  sync()
  weather.hidden = false
  document.addEventListener('nooken:theme', sync)
  for (const option of options) option.addEventListener('click', async () => {
    const current = ++request
    weather.open = false
    summary.focus({ preventScroll: true })
    const image = paintings.get(option.value)
    if (image) {
      image.fetchPriority = 'high'
      try { await image.decode() } catch { return }
    }
    if (current === request) document.dispatchEvent(new CustomEvent('nooken:toggle', { detail: option.value }))
  })
  weather.addEventListener('keydown', event => {
    if (event.key !== 'ArrowDown' && event.key !== 'ArrowUp') return
    event.preventDefault()
    weather.open = true
    const current = options.findIndex(option => option === document.activeElement)
    const next = event.key === 'ArrowDown' ? current + 1 : (current < 0 ? -1 : current - 1)
    options[(next + options.length) % options.length].focus()
  })
}

for (const menu of document.querySelectorAll<HTMLDetailsElement>('.menu, .downloads, .weather, .guide-menus > details')) {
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
