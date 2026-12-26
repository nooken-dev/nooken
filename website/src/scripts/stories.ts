import { animate, inView, scroll, type AnimationPlaybackControls } from 'motion'
import { ease, reduced, whenMatched } from './motion'
import { imageReady, present } from './viewer'

function bindPhotos(view: HTMLElement) {
  const photos = [...view.querySelectorAll('img')]
  const group = view.querySelector<HTMLElement>('.view-switch')!
  const buttons = [...group.querySelectorAll('button')]
  const content = view.querySelector<HTMLElement>('.views')!
  const open = view.querySelector<HTMLButtonElement>('.enlarge')!
  let selected = 0
  let displayed = 0

  group.hidden = open.hidden = false
  const sizes = photos[0].sizes
  open.addEventListener('click', () => {
    photos.forEach(photo => { photo.sizes = '94vw' })
    present(content, open, group.getAttribute('aria-label')!, () => {
      photos.forEach(photo => { photo.sizes = sizes })
    })
  })
  group.addEventListener('keydown', event => {
    if (!['ArrowLeft', 'ArrowRight'].includes(event.key)) return
    event.preventDefault()
    const step = event.key === 'ArrowRight' ? 1 : -1
    const next = (buttons.indexOf(event.target as HTMLButtonElement) + step + buttons.length) % buttons.length
    buttons[next].focus({ preventScroll: true })
    buttons[next].click()
  })

  function select(index: number) {
    selected = index
    buttons.forEach((button, i) => button.setAttribute('aria-pressed', String(i === index)))
  }
  buttons.forEach((button, index) => button.addEventListener('click', async () => {
    if (index === selected) return
    select(index)
    if (index === displayed) return
    const loaded = await imageReady(photos[index])
    if (index !== selected || index === displayed) return
    if (!loaded) return select(displayed)
    photos[displayed].hidden = true
    photos[index].hidden = false
    displayed = index
    if (!reduced()) animate(photos[index], { scale: [1.025, 1] }, { duration: .4, ease })
  }))
}

export function stories(section: HTMLElement) {
  const views = [...section.querySelectorAll<HTMLElement>('.story-view')]
  const frames = views.map(view => view.querySelector<HTMLElement>('.views')!)
  const copy = [...section.querySelectorAll<HTMLElement>('[data-story]')]
  for (const [i, block] of copy.entries()) {
    inView(block, () => { frames[i].querySelector('img')!.loading = 'eager' }, { margin: '0px 0px 75% 0px' })
    bindPhotos(views[i])
  }

  whenMatched('(min-width: 980px) and (min-height: 670px) and (min-aspect-ratio: 1/1) and (hover: hover) and (pointer: fine) and (prefers-reduced-motion: no-preference)', () => {
    let wipe: AnimationPlaybackControls | undefined
    let current = -1
    let requested = -1
    section.style.setProperty('--stories', String(views.length))
    section.classList.add('following')

    // Reveal one fully lit frame over another. Only the incoming frame owns a
    // clip. A direction change cancels it synchronously, without a pending
    // opacity animation that could dim the active photo after a fast reversal.
    function clearWipe() {
      wipe?.stop()
      if (current >= 0) frames[current].style.removeProperty('clip-path')
    }

    async function activate(next: number) {
      requested = next
      if (current === next) return
      if (current !== -1) {
        const image = frames[next].querySelector<HTMLImageElement>('img:not([hidden])')!
        const loaded = await imageReady(image)
        if (!loaded || requested !== next || current === next) return
      }
      clearWipe()
      const previous = views[current]
      const focused = previous?.contains(document.activeElement)
      const forward = next > current
      views.forEach((view, i) => {
        view.hidden = i !== next && i !== current
        view.inert = i !== next
        view.toggleAttribute('data-front', i === next)
        copy[i].toggleAttribute('data-current', i === next)
      })
      current = next
      if (focused) views[next].querySelector<HTMLButtonElement>('[aria-pressed=true]')?.focus({ preventScroll: true })
      if (!previous) return

      const frame = frames[next]
      function clip(percent: number) {
        frame.style.clipPath = forward ? 'inset(' + percent + '% 0 0)' : 'inset(0 0 ' + percent + '%)'
      }
      clip(100)
      wipe = animate(100, 0, {
        duration: .48, ease, onUpdate: clip,
        onComplete() {
          previous.hidden = true
          frame.style.removeProperty('clip-path')
        },
      })
    }

    const dispose = scroll(progress => {
      const next = Math.min(Math.floor(progress * views.length), views.length - 1)
      if (next !== requested) void activate(next)
    }, { target: section, offset: ['start center', 'end center'] })
    return () => {
      requested = -1
      dispose()
      clearWipe()
      section.classList.remove('following')
      section.style.removeProperty('--stories')
      views.forEach((view, i) => {
        view.hidden = view.inert = false
        view.removeAttribute('data-front')
        copy[i].removeAttribute('data-current')
      })
    }
  })
}
