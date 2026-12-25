import { animate, inView, scroll, type AnimationPlaybackControls } from 'motion'
import { ease, reduced, whenMatched } from './motion'
import { present } from './viewer'

export function stories(section: HTMLElement) {
  const views = [...section.querySelectorAll<HTMLElement>('.story-view')]
  const copy = [...section.querySelectorAll<HTMLElement>('[data-story]')]
  // Decode each cover shortly before its text arrives. Other photographs
  // stay lazy until the visitor asks for that view.
  for (const [i, block] of copy.entries()) {
    inView(block, () => { views[i].querySelector('img')!.loading = 'eager' }, { margin: '0px 0px 75% 0px' })
  }
  for (const view of views) {
    const photos = [...view.querySelectorAll('img')]
    const group = view.querySelector<HTMLElement>('.view-switch')!
    const buttons = [...group.querySelectorAll('button')]
    const content = view.querySelector<HTMLElement>('.views')!
    const open = view.querySelector<HTMLButtonElement>('.enlarge')!
    group.hidden = open.hidden = false
    open.addEventListener('click', () => {
      present(content, open, group.getAttribute('aria-label')!)
    })
    group.addEventListener('keydown', event => {
      if (!['ArrowLeft', 'ArrowRight'].includes(event.key)) return
      event.preventDefault()
      const step = event.key === 'ArrowRight' ? 1 : -1
      const next = (buttons.indexOf(event.target as HTMLButtonElement) + step + buttons.length) % buttons.length
      buttons[next].focus({ preventScroll: true })
      buttons[next].click()
    })
    buttons.forEach((button, index) => button.addEventListener('click', () => {
      if (button.getAttribute('aria-pressed') === 'true') return
      buttons.forEach((other, i) => other.setAttribute('aria-pressed', String(i === index)))
      photos.forEach((image, i) => { image.hidden = i !== index })
      if (!reduced()) animate(photos[index], {
        opacity: [.68, 1], transform: ['scale(1.028)', 'scale(1)'],
      }, { duration: .46, ease })
    }))
  }

  // The outgoing shot is still visible as the next one slides across it.
  // Neither the image nor the text traps scrolling.
  whenMatched('(min-width: 980px) and (min-height: 670px) and (min-aspect-ratio: 1/1) and (hover: hover) and (pointer: fine) and (prefers-reduced-motion: no-preference)', () => {
    const frames = views.map(view => view.querySelector<HTMLElement>('.views')!)
    const transitions: AnimationPlaybackControls[] = []
    let current = -1
    section.style.setProperty('--stories', String(views.length))
    section.classList.add('following')

    function finish() {
      transitions.splice(0).forEach(animation => animation.complete())
    }

    const dispose = scroll(progress => {
      const cursor = progress * views.length
      const next = Math.min(Math.floor(cursor), views.length - 1)
      if (next === current) return
      finish()
      const previous = views[current]
      const focused = previous?.contains(document.activeElement)
      const direction = next > current ? 1 : -1
      views.forEach((view, i) => {
        view.hidden = i !== next && i !== current
        view.inert = i !== next
        view.toggleAttribute('data-front', i === next)
        copy[i].toggleAttribute('data-current', i === next)
      })
      if (focused) views[next].querySelector<HTMLButtonElement>('[aria-pressed=true]')?.focus({ preventScroll: true })
      if (previous) {
        const origin = direction > 0 ? '100% 0% 0% 0%' : '0% 0% 100% 0%'
        const timing = { duration: .68, ease }
        transitions.push(animate(frames[current], {
          transform: ['translateY(0%) scale(1)', 'translateY(' + -direction * 6 + '%) scale(.955)'],
          opacity: [1, .32],
        }, { ...timing, onComplete: () => { if (previous.inert) previous.hidden = true } }))
        transitions.push(animate(frames[next], {
          transform: ['translateY(' + direction * 8 + '%) scale(.97)', 'translateY(0%) scale(1)'],
          clipPath: ['inset(' + origin + ' round 20px)', 'inset(0% 0% 0% 0% round 20px)'],
          opacity: [1, 1],
        }, timing))
      }
      current = next
    }, { target: section, offset: ['start center', 'end center'] })
    return () => {
      dispose()
      finish()
      section.classList.remove('following')
      section.style.removeProperty('--stories')
      views.forEach((view, i) => {
        view.hidden = view.inert = false
        view.removeAttribute('data-front')
        copy[i].removeAttribute('data-current')
        frames[i].style.removeProperty('transform')
        frames[i].style.removeProperty('opacity')
        frames[i].style.removeProperty('clip-path')
      })
    }
  })
}
