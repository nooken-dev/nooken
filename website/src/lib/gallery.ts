export function setupGallery(root: HTMLElement) {
  const track = root.querySelector<HTMLElement>('[data-track]')!
  const slides = Array.from(track.children) as HTMLElement[]
  const controls = root.querySelector<HTMLElement>('.controls')!
  const [back, next] = controls.querySelectorAll('button')
  if (slides.length < 2) return
  controls.hidden = false
  const picker = root.querySelector<HTMLElement>('.thumbs')
  const thumbnails = root.querySelectorAll<HTMLButtonElement>('[data-pick]')
  if (picker) picker.hidden = false
  thumbnails.forEach((button, index) => button.addEventListener('click', () => show(index)))

  function sync() {
    back.disabled = track.scrollLeft <= 2
    next.disabled = track.scrollLeft >= track.scrollWidth - track.clientWidth - 2
    thumbnails.forEach((button, index) => {
      button.setAttribute('aria-pressed', String(index === current()))
    })
    for (const video of track.querySelectorAll('video')) {
      const bounds = video.getBoundingClientRect()
      const viewport = track.getBoundingClientRect()
      if (bounds.right <= viewport.left || bounds.left >= viewport.right) video.pause()
    }
  }

  function current() {
    return Math.round(track.scrollLeft / track.clientWidth)
  }
  function show(index: number) {
    track.scrollTo({ left: index * track.clientWidth })
  }
  function move(step: number) {
    show(current() + step)
  }

  back.addEventListener('click', () => move(-1))
  next.addEventListener('click', () => move(1))
  track.addEventListener('keydown', event => {
    if (event.target !== track) return
    if (event.key === 'ArrowLeft' || event.key === 'ArrowRight') {
      event.preventDefault()
      move(event.key === 'ArrowLeft' ? -1 : 1)
    }
  })
  track.addEventListener('scroll', sync, { passive: true })
  window.addEventListener('resize', sync)
  sync()
}
