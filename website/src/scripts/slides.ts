// A plugin's slides: images, videos and descriptions, one at a time, with arrows,
// dots, the keyboard, swipes and an enlarged view for pictures.
import { gsap } from 'gsap'

const still = () => matchMedia('(prefers-reduced-motion: reduce)').matches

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
    if (still()) { from.hidden = true; return }
    busy = true
    gsap.timeline({ onComplete: () => { from.hidden = true; gsap.set([from, to], { clearProps: 'all' }); busy = false } })
      .fromTo(to, { xPercent: 100 * direction, clipPath: direction > 0 ? 'inset(0 0 0 100%)' : 'inset(0 100% 0 0)' }, { xPercent: 0, clipPath: 'inset(0 0% 0 0%)', duration: 0.75, ease: 'expo.inOut' }, 0)
      .to(from, { xPercent: -30 * direction, scale: 0.94, duration: 0.75, ease: 'expo.inOut' }, 0)
      .from(to.children, { scale: 1.08, duration: 1, ease: 'power3.out' }, 0.1)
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
      if (!still()) gsap.from(copy, { scale: 0.9, autoAlpha: 0, duration: 0.5, ease: 'back.out(1.6)' })
    })
  }
  box?.addEventListener('click', event => { if (event.target === box) box.close() })
}
