import { animate } from 'motion'
import { ease, reduced } from './motion'

// Hidden slides are lazy. Keep the previous photo on screen until the browser
// has pixels for the next one, even on a cold connection.
export async function imageReady(image: HTMLImageElement) {
  image.loading = 'eager'
  try {
    await image.decode()
    return true
  } catch {
    return image.complete && image.naturalWidth > 0
  }
}

// Keep a single video, caption track and set of gallery controls. Moving the
// existing node also keeps the open view in sync with the original selection.
export function present(content: HTMLElement, trigger: HTMLElement, title: string, onClose?: () => void) {
  const viewer = document.querySelector<HTMLDialogElement>('[data-viewer]')!
  const slot = viewer.querySelector<HTMLElement>('[data-media]')!
  if (viewer.open) return
  const home = content.parentElement!
  const from = (home.hidden ? trigger : content).getBoundingClientRect()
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
