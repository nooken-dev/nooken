import { animate, cancelFrame, frame, inView, scroll } from 'motion'
import { advanceTour, chapterFrame, highlights, launcherTime, tourFrame, type TourMode } from '../lib/tour'
import { builder as setupBuilder } from './builder'
import { tideBrowser } from './tide-browser'
import { moon } from './moon'
import { launcher as setupLauncher } from './launcher'
import { reduced, rise, whenMatched } from './motion'

function show(node: HTMLElement, visible: boolean) {
  if (node.hidden === visible) node.hidden = !visible
}

function reveal(layer: HTMLElement, panel: HTMLElement, amount: number) {
  show(layer, amount > 0)
  if (!amount) return
  layer.style.opacity = String(amount)
  // Keep glyphs and the many rounded controls at their final pixel size.
  // Scaling the whole HUD forces a fresh raster pass during the scroll.
  panel.style.transform = amount === 1 ? '' : 'translateY(' + Math.round((1 - amount) * 40) + 'px)'
}

export function walkthrough(root: HTMLElement) {
  const chapters = [...root.querySelectorAll<HTMLElement>('.chapter')]
  const controls = root.querySelector<HTMLElement>('.chapter-switch')!
  const buttons = [...controls.querySelectorAll('button')]
  const play = root.querySelector<HTMLButtonElement>('[data-play]')!
  const stage = root.querySelector<HTMLElement>('.moon-stage')!
  const result = stage.querySelector<HTMLButtonElement>('.agent-result')!
  const layer = stage.querySelector<HTMLElement>('.app-layer')!
  const browser = layer.querySelector<HTMLElement>('.browser-window')!
  const back = layer.querySelector<HTMLButtonElement>('.to-moon')!
  const launcher = stage.querySelector<HTMLElement>('.launcher')!
  const tray = stage.querySelector<HTMLElement>('.build-tray')!
  const hud = stage.querySelector<HTMLElement>('.game-hud')!
  const orbit = stage.querySelector<HTMLElement>('[data-orbit]')!
  const entry = root.querySelector<HTMLElement>('.scene-stage')!
  const copy = root.querySelector<HTMLElement>('.tour-copy')!
  const scene = moon(stage)
  let run: { mode: TourMode, from: number, target: number, startY: number, endY: number } | undefined
  let current = -1
  let time = 0
  let reading = false
  let alignedTop: number | undefined
  function pause() {
    if (run) stop()
  }
  const restoreWindow = tideBrowser(browser, pause)
  const palette = setupLauncher(launcher, pause, app => {
    browser.toggleAttribute('data-terminal', app === 'terminal')
    const step = app === 'build' ? 1 : 0
    move(highlights[step])
    buttons[step].focus({ preventScroll: true })
  }, () => {
    move(0)
    buttons[0].focus({ preventScroll: true })
  })

  function label() {
    const state = run && run.mode !== 'scroll' ? 'pause' : time >= .999 ? 'replay' : 'play'
    play.dataset.state = state
    play.querySelector('span')!.textContent = state === 'play' ? play.dataset.start! : play.dataset[state]!
  }
  function answer(open: boolean) {
    reading = open
    layer.querySelectorAll<HTMLElement>('[data-answer]').forEach(item => show(item, open))
    layer.querySelectorAll<HTMLElement>('[data-working]').forEach(item => show(item, !open))
  }
  function paint(value: number) {
    time = Math.max(0, Math.min(1, value))
    const state = run?.mode === 'navigate' ? chapterFrame(time, run.from, run.target) : tourFrame(time)
    const { step, progress, poster, ready, builder } = state
    if (step !== current) {
      chapters.forEach((item, i) => item.setAttribute('aria-hidden', String(i !== step)))
      buttons.forEach((button, i) => {
        button.setAttribute('aria-pressed', String(i === step))
        button.style.setProperty('--progress', i < step ? '1' : '0')
      })
      if (current !== -1) rise([...chapters[step].children], Math.sign(step - current) * 22)
      current = step
    }
    buttons[step].style.setProperty('--progress', String(reduced() ? 1 : Math.max(.06, progress)))
    if (!ready && reading) answer(false)
    const open = reading ? 1 : state.open
    const inApp = !!(open || state.launcher)
    if (orbit.inert !== inApp) orbit.inert = inApp
    show(hud, !inApp && !builder)
    show(result, ready && !reading)
    if (!time) browser.removeAttribute('data-terminal')
    palette.update(!!state.launcher, state.query)
    reveal(launcher, palette.panel, state.launcher)
    if (!open && !layer.hidden) restoreWindow()
    reveal(layer, browser, open)
    reveal(tray, tray, builder)
    scene.seek(time, poster)
    if (!run && play.dataset.state !== (time >= .999 ? 'replay' : 'play')) label()
  }

  function stop() {
    cancelFrame(advance)
    run = undefined
    label()
  }

  // A single interruptible clock owns the camera, DOM and pinned scroll
  // position. On phones changing the scene never moves the document.
  function advance({ delta }: { delta: number }) {
    if (!run) return
    const { mode, from, target, startY, endY } = run
    const next = advanceTour(time, target, delta, mode)
    if (startY !== endY) {
      const ratio = (next - from) / (target - from)
      const y = startY + (endY - startY) * ratio
      window.scrollTo({ top: y, behavior: 'instant' })
      alignedTop = window.scrollY
    }
    paint(next)
    if (next === target) stop()
  }
  function move(target: number, mode: TourMode = 'navigate') {
    if (run?.mode === mode && run.target === target) return
    if (mode === 'scroll' && run?.mode === 'scroll') {
      run.target = target
      return
    }
    stop()
    if (mode !== 'scroll') answer(false)
    if (target === time || reduced()) {
      paint(target)
      return
    }
    const startY = window.scrollY
    let endY = startY
    if (mode !== 'scroll' && root.classList.contains('is-live')) {
      const top = startY + root.parentElement!.getBoundingClientRect().top
      endY = top + target * (root.offsetHeight - entry.offsetHeight)
    }
    run = { mode, from: time, target, startY, endY }
    frame.update(advance, true)
    label()
  }
  controls.hidden = false
  root.classList.add('enhanced', 'is-rest')
  buttons.forEach((button, i) => button.addEventListener('click', () => move(highlights[i])))
  paint(0)

  function replay() {
    if (root.classList.contains('is-live')) {
      const top = window.scrollY + root.parentElement!.getBoundingClientRect().top
      window.scrollTo({ top, behavior: 'instant' })
      alignedTop = window.scrollY
    }
    paint(0)
    move(1, 'play')
  }
  play.addEventListener('click', () => {
    if (run && run.mode !== 'scroll') return stop()
    if (time < .999) return move(1, 'play')
    // Reset the scroll thumb with the scene, dissolving the two wide shots.
    if (document.startViewTransition) document.startViewTransition(replay)
    else replay()
  })
  const navigate = (selector: string, target: number, focus: number) =>
    stage.querySelectorAll<HTMLElement>(selector).forEach(item => item.addEventListener('click', () => {
      move(target)
      buttons[focus].focus({ preventScroll: true })
    }))
  navigate('.open-desk, [data-launch]', launcherTime, 0)
  navigate('[data-build]', highlights[1], 1)
  navigate('[data-done]', highlights[2], 2)
  stage.querySelectorAll('[data-browse]').forEach(item => item.addEventListener('click', () => {
    browser.removeAttribute('data-terminal')
    if (!result.hidden) return result.click()
    move(highlights[0])
    buttons[0].focus({ preventScroll: true })
  }))
  setupBuilder(tray, pause, index => {
    stop()
    scene.build(index)
    if (time < .6 || time > .7) move(highlights[1])
  })
  result.addEventListener('click', () => {
    stop()
    answer(true)
    paint(time)
    rise([browser])
    back.focus({ preventScroll: true })
  })
  stage.querySelectorAll('[data-return]').forEach(item => item.addEventListener('click', () => {
    if (reading) {
      answer(false)
      paint(time)
      result.focus({ preventScroll: true })
    } else {
      move(highlights[1])
      buttons[1].focus({ preventScroll: true })
    }
  }))
  root.addEventListener('keydown', event => {
    if (event.altKey || event.metaKey || event.ctrlKey || event.isComposing) return
    if (event.target instanceof HTMLInputElement && event.key !== 'Escape') return
    if (event.key === 'Escape') {
      if (!layer.hidden) back.click()
      else if (!launcher.hidden) move(0)
      else if (!tray.hidden) move(highlights[2])
    }
    if (event.key.toLowerCase() === 'e' && !result.hidden) result.click()
    if (event.key.toLowerCase() === 'b' && !hud.hidden) move(highlights[1])
  })
  inView(stage, () => () => stop())
  document.addEventListener('visibilitychange', () => { if (document.hidden) stop() })

  whenMatched('(prefers-reduced-motion: no-preference)', () => {
    const sky = root.querySelector<HTMLElement>('.sky-fade')!
    const fade = scroll(animate(sky, { scaleY: [1, 0] }, { ease: 'linear' }),
      { target: root.parentElement!, offset: ['start 42%', 'start start'] })
    play.hidden = false
    label()
    return () => { fade(); stop(); play.hidden = true }
  })

  // Keep the interactive scene in the page flow on touch screens. Chapter
  // controls and replay still work without moving the document's scroll position.
  whenMatched('(min-width: 980px) and (min-height: 690px) and (min-aspect-ratio: 6/5) and (hover: hover) and (pointer: fine) and (prefers-reduced-motion: no-preference)', () => {
    root.classList.replace('is-rest', 'is-live')
    let entered = false
    const entrance = scroll(value => {
      const amount = value * value * (3 - 2 * value)
      entry.style.setProperty('--tour-entry', String(amount))
      scene.enter(amount)
      if (amount < .35) {
        entered = false
        copy.style.opacity = '0'
      } else if (amount >= .53 && !entered) {
        entered = true
        copy.style.removeProperty('opacity')
        rise([...chapters[current].children, controls], 42)
      }
    }, { target: root, offset: ['start end', 'start 10%'] })
    const layouts = document.getElementById('layouts')!
    const transition = scroll(value => {
      const amount = value * value * (3 - 2 * value)
      if (value > 0 && reading) { answer(false); paint(time) }
      entry.style.setProperty('--tour-ui', String(Math.max(0, 1 - value * 7)))
      entry.style.setProperty('--overlap', String(Math.min(1, amount * 1.65)))
      entry.inert = value >= .15
      scene.pullBack(amount)
    }, { target: layouts, offset: ['start end', 'start start'] })
    let prior = -1
    const off = scroll(value => {
      if (value === prior) return
      const first = prior === -1
      prior = value
      // Ignore only the scroll event we generated. Direct input can take
      // over mid-transition without running two competing animations.
      if (alignedTop !== undefined && Math.abs(window.scrollY - alignedTop) < 1) return
      alignedTop = undefined
      if (first || entry.inert) {
        stop()
        paint(value)
      } else move(value, 'scroll')
    }, { target: root, offset: ['start start', 'end end'] })
    return () => {
      stop()
      off()
      transition()
      entrance()
      alignedTop = undefined
      copy.style.removeProperty('opacity')
      scene.enter(1)
      entry.inert = false
      entry.style.removeProperty('--tour-entry')
      entry.style.removeProperty('--tour-ui')
      entry.style.removeProperty('--overlap')
      scene.pullBack(0)
      root.classList.replace('is-live', 'is-rest')
    }
  })
}
