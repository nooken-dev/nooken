import { animate } from 'motion'
import { ease, reduced } from './motion'

// Keep a single video, caption track and set of gallery controls. Moving the
// existing node also keeps the open view in sync with the original selection.
export function present(content: HTMLElement, trigger: HTMLElement, title: string, onClose?: () => void) {
  const viewer = document.querySelector<HTMLDialogElement>('[data-viewer]')!
  const slot = viewer.querySelector<HTMLElement>('[data-media]')!
  if (viewer.open) return
  const home = content.parentElement!
  const from = content.getBoundingClientRect()
  const height = home.style.height
  home.style.height = home.offsetHeight + 'px'
  function move(into: HTMLElement) {
    if ('moveBefore' in into && typeof into.moveBefore === 'function') into.moveBefore(content, null)
    else into.append(content)
  }
  move(slot)
  viewer.setAttribute('aria-label', title)
  viewer.showModal()
  if (!reduced()) {
    const to = content.getBoundingClientRect()
    const dx = from.left + from.width / 2 - to.left - to.width / 2
    const dy = from.top + from.height / 2 - to.top - to.height / 2
    animate(slot, {
      transform: ['translate(' + dx + 'px,' + dy + 'px) scale(' + from.width / to.width + ')', 'translate(0px,0px) scale(1)'],
    }, { duration: .4, ease })
  }
  function outside(event: MouseEvent) {
    if (event.target === viewer) viewer.close()
  }
  viewer.addEventListener('click', outside)
  viewer.addEventListener('close', () => {
    viewer.removeEventListener('click', outside)
    move(home)
    home.style.height = height
    onClose?.()
    trigger.focus({ preventScroll: true })
  }, { once: true })
}
