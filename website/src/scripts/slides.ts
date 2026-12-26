// A plugin's slides: images, videos and descriptions, one at a time, with arrows,
// dots, the keyboard, swipes and an enlarged view for pictures.
import { animate } from 'motion'
import { reduced, ease } from './motion'

export function setupSlides(root: HTMLElement) {
  const slides = Array.from(root.querySelectorAll<HTMLElement>('[data-slide]'))
  const stage = root.querySelector<HTMLElement>('[data-stage]')!
  const caption = root.querySelector<HTMLElement>('[data-slide-caption]')!
  const dots = Array.from(root.querySelectorAll<HTMLButtonElement>('[data-dot]'))
  const steps = Array.from(root.querySelectorAll<HTMLButtonElement>('[data-step]'))
  let current = 0
  let busy = false

  function show(index: number, direction = Math.sign(index - current) || 1) {
    const next = (index + slides.length) % slides.length
    if (next === current || busy) return
    const from = slides[current]
    const to = slides[next]
    from.querySelector('video')?.pause()
    current = next
    caption.textContent = to.dataset.caption ?? ''
    dots.forEach((dot, i) => dot.setAttribute('aria-current', String(i === next)))
    to.hidden = false
    if (reduced()) { from.hidden = true; return }
    busy = true
    const shift = (amount: number) => 'translateX(' + direction * amount + '%)'
    animate(from, { transform: [shift(0), shift(-22)], opacity: [1, 0] }, { duration: .46, ease })
    animate(to, { transform: [shift(100), shift(0)], opacity: [1, 1] }, {
      duration: .48, ease, onComplete() { from.hidden = true; busy = false },
    })
  }

  if (slides.length > 1) {
    for (const control of [...dots, ...steps]) control.hidden = false
    root.querySelector<HTMLElement>('[data-dots]')!.hidden = false
    steps.forEach(button => button.addEventListener('click', () => show(current + Number(button.dataset.step), Number(button.dataset.step))))
    dots.forEach((dot, i) => dot.addEventListener('click', () => show(i)))
    stage.addEventListener('keydown', event => {
      if (event.key !== 'ArrowLeft' && event.key !== 'ArrowRight') return
      event.preventDefault()
      const step = event.key === 'ArrowLeft' ? -1 : 1
      show(current + step, step)
    })
    let start = 0
    stage.addEventListener('pointerdown', event => { start = event.clientX })
    stage.addEventListener('pointerup', event => {
      const moved = event.clientX - start
      if (Math.abs(moved) > 48) show(current - Math.sign(moved), -Math.sign(moved))
    })
  }

  const box = document.querySelector<HTMLDialogElement>('[data-box]')
  for (const image of root.querySelectorAll<HTMLImageElement>('img[data-enlarge]')) {
    image.style.cursor = 'zoom-in'
    image.addEventListener('click', () => {
      if (!box?.showModal) return
      const copy = image.cloneNode() as HTMLImageElement
      copy.removeAttribute('data-enlarge')
      copy.style.cursor = ''
      box.querySelector('div')!.replaceChildren(copy)
      box.showModal()
      if (!reduced()) animate(copy, { scale: [.94, 1], opacity: [0, 1] }, { duration: .4, ease })
    })
  }
  box?.addEventListener('click', event => { if (event.target === box) box.close() })
}
