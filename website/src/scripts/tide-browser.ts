import { animate } from 'motion'
import { ease, reduced } from './motion'

// The two views share a simulated test run. Neither the address bar nor
// the terminal sends input or makes a network request.
export function tideBrowser(win: HTMLElement, pause: () => void) {
  const get = (name: string) => win.querySelector<HTMLElement>(name)!
  const picker = get('[data-picker]')
  const menu = get('.tab-list')
  const output = get('[data-tab=tests]')
  const add = get('[data-new-tab]')
  const expand = get('[data-maximize]')
  const mark = get('[data-bookmark]')
  const refresh = get('[data-refresh]')
  const bookmarks = new Set<string>()

  function dropdown(open: boolean) {
    menu.hidden = !open
    picker.setAttribute('aria-expanded', String(open))
  }
  function page(log: boolean) {
    if (log) output.hidden = false
    add.hidden = !output.hidden
    get('[data-tab=forecast]').toggleAttribute('data-current', !log)
    output.toggleAttribute('data-current', log)
    win.toggleAttribute('data-log', log)
    get('.path').textContent = log ? '/tests' : '/forecast'
    mark.setAttribute('aria-pressed', String(bookmarks.has(get('.path').textContent!)))
    dropdown(false)
  }
  function maximize(on: boolean) {
    win.toggleAttribute('data-expanded', on)
    expand.setAttribute('aria-pressed', String(on))
  }
  win.addEventListener('pointerdown', pause)
  win.addEventListener('click', event => {
    if (event.target instanceof Element && !event.target.closest('[data-picker]')) dropdown(false)
  })
  win.addEventListener('keydown', event => {
    if (event.key !== 'Escape' || menu.hidden) return
    dropdown(false)
    picker.focus({ preventScroll: true })
    event.stopPropagation()
  })
  picker.addEventListener('click', () => dropdown(menu.hidden))
  win.querySelectorAll<HTMLElement>('[data-page]').forEach(link =>
    link.addEventListener('click', () => page(link.dataset.page === 'tests')))
  add.addEventListener('click', () => page(true))
  get('[data-close-tab]').addEventListener('click', () => {
    output.hidden = true
    page(false)
  })
  mark.addEventListener('click', () => {
    const path = get('.path').textContent!
    if (bookmarks.has(path)) bookmarks.delete(path)
    else bookmarks.add(path)
    mark.setAttribute('aria-pressed', String(bookmarks.has(path)))
  })
  expand.addEventListener('click', () => maximize(!win.hasAttribute('data-expanded')))
  refresh.addEventListener('click', () => {
    if (reduced()) return
    animate(refresh.querySelector('svg')!, { rotate: [0, -360] }, { duration: .52, ease })
    animate(get(win.hasAttribute('data-log') ? '.terminal-output' : '.forecast'),
      { opacity: [.2, 1] }, { duration: .45, ease })
  })
  page(false)
  return () => { dropdown(false); maximize(false) }
}
