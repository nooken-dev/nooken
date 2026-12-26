import { animate, inView, type AnimationPlaybackControls } from 'motion'
import { setupDemo } from './layouts'
import { coast } from './coast'
import { ease } from './motion'

// The agent has a clock of its own. A click switches between the desktop
// and the island without changing the task's speed or the window layout.
export function workspace(root: HTMLElement) {
  const layouts = setupDemo(root)
  const stage = root.querySelector<HTMLElement>('.monitor')!
  const room = stage.querySelector<HTMLElement>('.room')!
  const scene = coast(stage, refresh)
  const action = root.querySelector<HTMLButtonElement>('[data-task]')!
  const pause = root.querySelector<HTMLButtonElement>('[data-pause]')!
  const result = root.querySelector<HTMLButtonElement>('[data-result]')!
  const replay = root.querySelector<HTMLButtonElement>('[data-replay]')!
  const motion = matchMedia('(prefers-reduced-motion: reduce)')
  let phase: 'desk' | 'running' | 'ready' | 'returned' = 'desk'
  let outside = false
  let report = false
  let paused = false
  let visible = false
  let task: AnimationPlaybackControls | undefined
  let transition: AnimationPlaybackControls | undefined
  let progress = 0

  function playback() {
    const hold = paused || !visible || document.hidden
    if (task && phase === 'running') {
      if (hold) task.pause()
      else task.play()
    }
    scene.update(outside, hold, visible && !document.hidden, progress)
  }

  function refresh() {
    root.dataset.phase = phase
    root.toggleAttribute('data-away', outside)
    room.inert = outside
    result.hidden = !outside || phase !== 'ready'
    replay.hidden = outside
    pause.hidden = motion.matches || (phase !== 'running' && !(outside && scene.live))
    pause.toggleAttribute('data-paused', paused)
    pause.title = (paused ? pause.dataset.resume : pause.dataset.stop)!
    pause.setAttribute('aria-label', pause.title)
    const label = outside ? (phase === 'ready' ? 'read' : 'back')
      : phase === 'desk' ? 'start' : phase === 'returned' ? 'again' : 'island'
    action.querySelector('span')!.textContent = action.dataset[label]!
    root.querySelector<HTMLElement>('[data-running]')!.hidden = phase !== 'running'
    root.querySelector<HTMLElement>('[data-done]')!.hidden = phase !== 'ready'
    root.querySelector<HTMLElement>('[data-returned]')!.hidden = !report
    playback()
  }

  function complete() {
    task = undefined
    progress = 1
    phase = outside ? 'ready' : 'returned'
    report = !outside
    refresh()
    if (outside && !motion.matches) {
      animate(result, { opacity: [0, 1], scale: [.76, 1] }, { duration: .4, ease })
    }
  }

  function renderRoom(immediate = false) {
    // Preserve the interpolated pose on quick reversals. A change of motion
    // preference must also settle the room if the user is already outside.
    transition?.stop()
    const pose = { transform: outside ? 'scale(.18)' : 'scale(1)', opacity: outside ? 0 : 1 }
    if (immediate || motion.matches) {
      transition = undefined
      Object.assign(room.style, pose)
    } else transition = animate(room, pose, { duration: .62, ease })
  }

  function switchView(away: boolean, readResult = true) {
    if (outside === away) return
    report = !away && phase === 'ready' && readResult
    if (away) layouts.leave()
    else if (phase === 'ready') {
      phase = 'returned'
      if (readResult) layouts.showAgent()
    }
    if (stage.contains(document.activeElement)) action.focus({ preventScroll: true })
    outside = away
    paused = false
    renderRoom()
    refresh()
  }

  action.addEventListener('click', () => {
    if (outside) return switchView(false)
    const bounds = root.getBoundingClientRect()
    if (bounds.top < 0 || bounds.bottom > window.innerHeight) {
      root.scrollIntoView({
        block: bounds.height <= window.innerHeight ? 'center' : 'start',
        behavior: motion.matches ? 'instant' : 'smooth',
      })
    }
    if (phase === 'running') return switchView(true)
    progress = 0
    phase = 'running'
    if (!motion.matches) {
      task = animate(0, 1, {
        duration: 6.4, ease: 'linear',
        onUpdate: time => { progress = time; scene.seek(time) },
        onComplete: complete,
      })
    }
    switchView(true)
    if (motion.matches) complete()
  })
  result.addEventListener('click', () => switchView(false))
  for (const button of root.querySelectorAll<HTMLButtonElement>('[data-mode]')) {
    button.addEventListener('click', () => {
      if (outside) switchView(false, false)
      else if (report) {
        report = false
        refresh()
      }
    })
  }
  pause.addEventListener('click', () => { paused = !paused; refresh() })
  document.addEventListener('visibilitychange', playback)
  inView(stage, () => {
    visible = true
    playback()
    return () => { visible = false; playback() }
  })
  motion.addEventListener('change', () => {
    renderRoom(true)
    paused = false
    if (motion.matches && task) {
      task.stop()
      complete()
    } else refresh()
  })
  refresh()
}
