import { buildings } from '../lib/tour'

export function builder(tray: HTMLElement, pause: () => void, place: (index: number) => void) {
  const tiles = [...tray.querySelectorAll<HTMLButtonElement>('[data-item]')]
  const list = tray.querySelector<HTMLElement>('#moon-pieces')!
  const undo = tray.querySelector<HTMLButtonElement>('[data-undo]')!
  const redo = tray.querySelector<HTMLButtonElement>('[data-redo]')!
  const fold = tray.querySelector<HTMLButtonElement>('[data-fold]')!
  const find = tray.querySelector<HTMLButtonElement>('[data-find]')!
  const input = tray.querySelector('input')!
  const empty = list.querySelector<HTMLElement>('[role=status]')!
  const history = [0]
  let step = 0

  function choose(index: number) {
    if (!input.hidden) search(false)
    if (index !== history[step]) {
      history.splice(step + 1, history.length, index)
      step++
    }
    undo.disabled = step === 0
    redo.disabled = step === history.length - 1
    for (const tile of tiles) {
      const selected = tile.dataset.item === buildings[index]
      tile.setAttribute('aria-pressed', String(selected))
      if (selected && list.scrollWidth > list.clientWidth) {
        // Keep the active tile in view on phones without scrolling the tour itself.
        const offset = tile.getBoundingClientRect().left - list.getBoundingClientRect().left
        list.scrollLeft += offset - (list.clientWidth - tile.offsetWidth) / 2
      }
    }
    place(index)
  }

  function filter() {
    const query = input.value.trim().toLocaleLowerCase()
    for (const tile of tiles) tile.hidden = !tile.textContent?.trim().toLocaleLowerCase().includes(query)
    empty.hidden = tiles.some(tile => !tile.hidden)
    list.scrollLeft = 0
  }

  function search(show: boolean) {
    input.hidden = !show
    find.setAttribute('aria-pressed', String(show))
    input.value = ''
    filter()
    if (show) {
      list.hidden = false
      fold.setAttribute('aria-expanded', 'true')
      input.focus({ preventScroll: true })
    }
  }

  tray.addEventListener('pointerdown', pause)
  tiles.forEach(tile => tile.addEventListener('click', () => {
    const searching = !input.hidden
    choose(buildings.findIndex(id => id === tile.dataset.item))
    if (searching) tile.focus({ preventScroll: true })
  }))
  undo.addEventListener('click', () => choose(history[--step]))
  redo.addEventListener('click', () => choose(history[++step]))
  fold.addEventListener('click', () => {
    list.hidden = !list.hidden
    fold.setAttribute('aria-expanded', String(!list.hidden))
    if (list.hidden) search(false)
  })
  find.addEventListener('click', () => search(input.hidden))
  input.addEventListener('input', filter)
  input.addEventListener('keydown', event => {
    if (event.isComposing) return
    if (event.key === 'Enter') tiles.find(tile => !tile.hidden)?.click()
    if (event.key === 'Escape') {
      event.stopPropagation()
      search(false)
      find.focus({ preventScroll: true })
    }
  })
  tray.addEventListener('keydown', event => {
    if (event.target === input || !(event.ctrlKey || event.metaKey) || event.key.toLowerCase() !== 'z') return
    event.preventDefault()
    const action = event.shiftKey ? redo : undo
    action.click()
  })
}
