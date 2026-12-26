import { animate } from 'motion'
import { ease, reduced, rise } from './motion'
import { present } from './viewer'

// Both shots have the same framing. Keep the last decoded one behind the
// new picture so a slow image request never flashes the page background.
function changePicture(previous: HTMLImageElement, next: HTMLImageElement) {
  const frame = next.parentElement!
  if (previous.naturalWidth) frame.style.backgroundImage = 'url("' + previous.currentSrc + '")'
  if (reduced()) return
  animate(next, { opacity: [0, 1], scale: [1.03, 1] }, { duration: .45, ease }).then(() => {
    if (next.naturalWidth && !next.hidden) frame.style.removeProperty('background-image')
  })
}

function bindPhotos(view: HTMLElement) {
  const photos = [...view.querySelectorAll('img')]
  const group = view.querySelector<HTMLElement>('.captions')!
  const buttons = [...group.querySelectorAll('button')]
  const frame = view.querySelector<HTMLElement>('.photos')!
  const open = view.querySelector<HTMLButtonElement>('.enlarge')!
  view.querySelector('figcaption')!.hidden = open.hidden = false
  open.addEventListener('click', () => present(view, open, view.getAttribute('aria-label')!))
  let index = 0
  function show(next: number) {
    next = (next + photos.length) % photos.length
    if (next === index) return
    const photo = photos[next]
    const previous = photos[index]
    previous.hidden = true
    buttons[index].setAttribute('aria-pressed', 'false')
    index = next
    photo.hidden = false
    buttons[index].setAttribute('aria-pressed', 'true')
    changePicture(previous, photo)
  }
  buttons.forEach((button, i) => button.addEventListener('click', () => show(i)))
  view.querySelectorAll('.sequence').forEach((button, i) => button.addEventListener('click', () => show(index + (i ? 1 : -1))))
  view.addEventListener('keydown', event => {
    if (!['ArrowLeft', 'ArrowRight'].includes(event.key)) return
    event.preventDefault()
    show(index + (event.key === 'ArrowRight' ? 1 : -1))
    if (group.contains(event.target as Element)) buttons[index].focus({ preventScroll: true })
  })
  // A visitor can swipe through an image and still scroll up or down the page.
  let start: { x: number, y: number } | undefined
  frame.addEventListener('pointerdown', event => {
    start = event.pointerType === 'touch' ? { x: event.clientX, y: event.clientY } : undefined
  })
  frame.addEventListener('pointercancel', () => { start = undefined })
  frame.addEventListener('pointerup', event => {
    if (!start) return
    const dx = event.clientX - start.x, dy = event.clientY - start.y
    start = undefined
    if (Math.abs(dx) < 45 || Math.abs(dy) > Math.abs(dx)) return
    show(index + (dx > 0 ? -1 : 1))
    const ignore = (click: Event) => click.stopImmediatePropagation()
    open.addEventListener('click', ignore, { capture: true, once: true })
    setTimeout(() => open.removeEventListener('click', ignore, true), 0)
  })
}

export function gallery(root: HTMLElement) {
  const entries = [...root.querySelectorAll<HTMLElement>('.entry')]
  const buttons = [...root.querySelectorAll<HTMLButtonElement>('[data-topic]')]
  let current = 0

  function select(index: number) {
    if (current === index) return
    const button = buttons[index]
    const before = button.getBoundingClientRect().top
    const previous = entries[current].querySelector<HTMLImageElement>('img:not([hidden])')!
    entries[current].hidden = true
    buttons[current].setAttribute('aria-expanded', 'false')
    buttons[current].setAttribute('aria-disabled', 'false')
    current = index
    const entry = entries[index]
    entry.hidden = false
    button.setAttribute('aria-expanded', 'true')
    button.setAttribute('aria-disabled', 'true')
    // Keep the pressed heading under a thumb if a tall item above it closed.
    const after = button.getBoundingClientRect().top
    if (after < 0 && before > 0) button.scrollIntoView({ block: 'start', behavior: 'instant' })
    changePicture(previous, entry.querySelector<HTMLImageElement>('img:not([hidden])')!)
    rise([entry.querySelector('.explanation')!], 14)
  }
  entries.forEach((entry, index) => {
    entry.hidden = index !== current
    bindPhotos(entry.querySelector('figure')!)
    const button = buttons[index]
    button.hidden = false
    button.previousElementSibling!.setAttribute('hidden', '')
    button.addEventListener('click', () => select(index))
    button.addEventListener('keydown', event => {
      if (event.key !== 'ArrowUp' && event.key !== 'ArrowDown') return
      event.preventDefault()
      const offset = event.key === 'ArrowUp' ? -1 : 1
      buttons[(index + offset + buttons.length) % buttons.length].focus()
    })
  })
  root.dataset.ready = ''
}
