import { animate, stagger } from 'motion'

export const ease = [.22, .74, .2, 1] as const
export const reduced = () => matchMedia('(prefers-reduced-motion: reduce)').matches

// Let the page work without animation. Re-read the preference when users
// change it while the page is open, and tear down scroll listeners with it.
export function whenMatched(query: string, start: () => () => void) {
  const media = matchMedia(query)
  let stop: (() => void) | undefined
  function update() {
    stop?.()
    stop = media.matches ? start() : undefined
  }
  update()
  media.addEventListener('change', update)
}

export function rise(items: Element[], distance = 18) {
  if (!items.length || reduced()) return
  animate(items, {
    transform: ['translateY(' + distance + 'px)', 'translateY(0px)'],
    opacity: [0, 1],
  }, { ease, duration: .48, delay: stagger(.055) })
}
