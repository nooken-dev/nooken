import { animate, inView, scroll, springValue, type AnimationPlaybackControls } from 'motion'
import { duration, highlights, launcherTime, tourFrame } from '../lib/tour'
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
  const stills = [...stage.querySelectorAll<HTMLPictureElement>('[data-still]')]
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
  const position = springValue<number>(0, { stiffness: 155, damping: 25, restDelta: .0001, restSpeed: .0001 })
  let animation: AnimationPlaybackControls | undefined
  let current = -1
  let time = 0
  let reading = false
  let alignedTop: number | undefined
  function pause() {
    if (animation) { stop(); align(time) }
  }
  const restoreWindow = tideBrowser(browser, pause)
  const palette = setupLauncher(launcher, pause, app => {
    browser.toggleAttribute('data-terminal', app === 'terminal')
    const step = app === 'build' ? 1 : 0
    jump(highlights[step])
    buttons[step].focus({ preventScroll: true })
  }, () => {
    jump(0)
    buttons[0].focus({ preventScroll: true })
  })

  function label() {
    const state = animation ? 'pause' : time >= .999 ? 'replay' : 'play'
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
    const state = tourFrame(time)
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
    stills.forEach((image, i) => show(image, i === poster))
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
    scene.seek(time)
    if (!animation && play.dataset.state !== (time >= .999 ? 'replay' : 'play')) label()
  }

  function stop() {
    animation?.stop()
    animation = undefined
    label()
  }
  function align(destination: number) {
    if (!root.classList.contains('is-live')) return
    const top = window.scrollY + root.parentElement!.getBoundingClientRect().top
    const target = top + destination * (root.offsetHeight - entry.offsetHeight)
    if (Math.abs(target - window.scrollY) < 1) return
    window.scrollTo({ top: target, behavior: 'instant' })
    alignedTop = window.scrollY
  }
  function jump(destination: number) {
    stop()
    answer(false)
    // A chapter button selects its scene directly. Playing every beat between
    // the current and selected chapter makes the launcher and HUD flash past.
    if (position.get() === destination) paint(destination)
    else position.jump(destination)
    align(destination)
  }
  controls.hidden = false
  root.classList.add('enhanced', 'is-rest')
  buttons.forEach((button, i) => button.addEventListener('click', () => jump(highlights[i])))
  position.on('change', paint)
  paint(0)

  play.addEventListener('click', () => {
    if (animation) {
      stop()
      align(time)
      return
    }
    answer(false)
    const start = time >= .999 ? 0 : time
    position.jump(start)
    animation = animate(start, 1, {
      ease: 'linear', duration: duration * (1 - start), onUpdate: value => position.jump(value),
      onComplete() { stop(); align(1) },
    })
    label()
  })
  const navigate = (selector: string, target: number, focus: number) =>
    stage.querySelectorAll<HTMLElement>(selector).forEach(item => item.addEventListener('click', () => {
      jump(target)
      buttons[focus].focus({ preventScroll: true })
    }))
  navigate('.open-desk, [data-launch]', launcherTime, 0)
  navigate('[data-build]', highlights[1], 1)
  navigate('[data-done]', highlights[2], 2)
  stage.querySelectorAll('[data-browse]').forEach(item => item.addEventListener('click', () => {
    browser.removeAttribute('data-terminal')
    if (!result.hidden) return result.click()
    jump(highlights[0])
    buttons[0].focus({ preventScroll: true })
  }))
  setupBuilder(tray, pause, index => {
    stop()
    scene.build(index)
    if (time < .6 || time > .7) jump(highlights[1])
    else align(time)
  })
  result.addEventListener('click', () => {
    stop()
    align(time)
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
      jump(highlights[1])
      buttons[1].focus({ preventScroll: true })
    }
  }))
  root.addEventListener('keydown', event => {
    if (event.altKey || event.metaKey || event.ctrlKey || event.isComposing) return
    if (event.target instanceof HTMLInputElement && event.key !== 'Escape') return
    if (event.key === 'Escape') {
      if (!layer.hidden) back.click()
      else if (!launcher.hidden) jump(0)
      else if (!tray.hidden) jump(highlights[2])
    }
    if (event.key.toLowerCase() === 'e' && !result.hidden) result.click()
    if (event.key.toLowerCase() === 'b' && !hud.hidden) jump(highlights[1])
  })
  inView(stage, () => () => stop())
  document.addEventListener('visibilitychange', () => { if (document.hidden) stop() })

  whenMatched('(prefers-reduced-motion: no-preference)', () => {
    play.hidden = false
    label()
    return () => { stop(); play.hidden = true }
  })

  // Keep the interactive scene in the page flow on touch screens. Chapter
  // controls and replay still work without moving the document's scroll position.
  whenMatched('(min-width: 980px) and (min-height: 690px) and (min-aspect-ratio: 6/5) and (hover: hover) and (pointer: fine) and (prefers-reduced-motion: no-preference)', () => {
    root.classList.replace('is-rest', 'is-live')
    let entered = false
    const entrance = scroll(value => {
      const amount = value * value * (3 - 2 * value)
      entry.style.opacity = String(amount)
      entry.style.transform = amount === 1 ? '' : 'scale(' + (.96 + .04 * amount) + ')'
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
      prior = value
      // Ignore the scroll event generated by a chapter change or replay.
      // The next wheel or trackpad movement hands control back to scroll.
      if (alignedTop !== undefined && Math.abs(window.scrollY - alignedTop) < 1) return
      alignedTop = undefined
      stop()
      if (Math.abs(value - time) > .16) position.jump(value)
      else position.set(value)
    }, { target: root, offset: ['start start', 'end end'] })
    return () => {
      off()
      transition()
      entrance()
      alignedTop = undefined
      entry.style.removeProperty('opacity')
      entry.style.removeProperty('transform')
      copy.style.removeProperty('opacity')
      scene.enter(1)
      entry.inert = false
      entry.style.removeProperty('--tour-ui')
      entry.style.removeProperty('--overlap')
      scene.pullBack(0)
      root.classList.replace('is-live', 'is-rest')
    }
  })
}
