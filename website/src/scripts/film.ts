import { frame, inView, springValue } from 'motion'
import { whenMatched } from './motion'
import { present } from './viewer'

const clock = (t: number) => Math.floor(t / 60) + ':' + String(Math.floor(t % 60)).padStart(2, '0')

export function film(cinema: HTMLElement) {
  const hero = cinema.closest<HTMLElement>('.hero')!
  const preview = cinema.querySelector<HTMLVideoElement>('[data-preview]')!
  const video = cinema.querySelector<HTMLVideoElement>('[data-film]')!
  const previewPlay = cinema.querySelector<HTMLButtonElement>('[data-preview-play]')!
  const watch = cinema.querySelector<HTMLButtonElement>('[data-watch]')!
  const controls = cinema.querySelector('figcaption')!
  const toggle = cinema.querySelector<HTMLButtonElement>('[data-motion]')!
  const expand = cinema.querySelector<HTMLButtonElement>('[data-expand]')!
  const sound = cinema.querySelector<HTMLButtonElement>('[data-sound]')!
  const captions = cinema.querySelector<HTMLButtonElement>('[data-captions]')!
  const seek = cinema.querySelector('input')!
  const timer = cinema.querySelector<HTMLElement>('[data-time]')!
  const light = cinema.querySelector('canvas')!
  const context = light.getContext('2d')
  const motion = matchMedia('(prefers-reduced-motion: reduce)')
  const connection = (navigator as Navigator & { connection?: { saveData?: boolean } }).connection
  const automaticPreview = matchMedia('(hover: hover) and (pointer: fine)')
  const shouldPause = () => motion.matches || !!connection?.saveData || !automaticPreview.matches
  let paused = shouldPause()
  let visible = false
  let enlarged = false

  // The preview is a silent take. Do not fetch the much larger, narrated cut
  // until the visitor explicitly starts it.
  function updatePreview() {
    previewPlay.hidden = enlarged || !automaticPreview.matches
    previewPlay.toggleAttribute('data-paused', paused)
    previewPlay.title = (paused ? previewPlay.dataset.resume : previewPlay.dataset.pause)!
    previewPlay.setAttribute('aria-label', previewPlay.title)
    if (!visible || document.hidden || paused || enlarged) {
      preview.pause()
      return
    }
    if (!preview.src) preview.src = preview.dataset.preview!
    void preview.play().catch(error => {
      if (error.name !== 'AbortError' && visible && preview.paused && !enlarged) {
        paused = true
        updatePreview()
      }
    })
  }
  preview.addEventListener('playing', () => { if (!enlarged) preview.hidden = false })
  previewPlay.addEventListener('click', () => { paused = !paused; updatePreview() })
  const resetPreview = () => { paused = shouldPause(); updatePreview() }
  motion.addEventListener('change', resetPreview)
  automaticPreview.addEventListener('change', resetPreview)
  inView(cinema, () => {
    visible = true
    updatePreview()
    return () => { visible = false; updatePreview() }
  })
  document.addEventListener('visibilitychange', () => {
    if (document.hidden && enlarged) video.pause()
    updatePreview()
  })

  function label() {
    const state = video.ended ? 'replay' : video.paused ? 'resume' : 'pause'
    toggle.dataset.state = state
    toggle.title = toggle.dataset[state]!
    toggle.setAttribute('aria-label', toggle.title)
    watch.setAttribute('aria-label', enlarged ? toggle.title : watch.dataset.label!)
    watch.toggleAttribute('data-playing', enlarged && !video.paused)
    watch.setAttribute('aria-haspopup', enlarged ? 'false' : 'dialog')
  }
  function updateSound() {
    sound.toggleAttribute('data-muted', video.muted)
    sound.title = (video.muted ? sound.dataset.unmute : sound.dataset.mute)!
    sound.setAttribute('aria-label', sound.title)
  }
  function updateTime() {
    if (!Number.isFinite(video.duration) || !video.duration) return
    seek.parentElement!.hidden = false
    timer.hidden = false
    const length = Math.round(video.duration)
    const time = clock(video.ended ? length : video.currentTime) + ' / ' + clock(length)
    if (timer.textContent !== time) {
      timer.textContent = time
      seek.setAttribute('aria-valuetext', time)
    }
    seek.max = String(video.duration)
    seek.value = String(video.currentTime)
    cinema.style.setProperty('--played', String(video.currentTime / video.duration))
  }
  function play() {
    if (video.ended) video.currentTime = 0
    void video.play().catch(label)
  }
  function setView(open: boolean) {
    enlarged = open
    preview.hidden = open || preview.readyState < 2
    video.hidden = controls.hidden = !open
    updatePreview()
    label()
  }
  toggle.addEventListener('click', () => video.paused ? play() : video.pause())
  watch.addEventListener('click', () => {
    if (enlarged) return toggle.click()
    present(cinema, watch, video.getAttribute('aria-label')!, () => {
      video.pause()
      setView(false)
    })
    setView(true)
    video.currentTime = 0
    video.muted = false
    updateSound()
    play()
    toggle.focus({ preventScroll: true })
  })
  sound.addEventListener('click', () => { video.muted = !video.muted })
  const track = video.textTracks[0]
  if (track) {
    const sync = () => captions.setAttribute('aria-pressed', String(track.mode === 'showing'))
    video.textTracks.addEventListener('change', sync)
    captions.hidden = false
    captions.addEventListener('click', () => {
      track.mode = track.mode === 'showing' ? 'disabled' : 'showing'
      sync()
    })
    sync()
  }
  seek.addEventListener('input', () => { video.currentTime = seek.valueAsNumber })
  video.addEventListener('timeupdate', updateTime)
  video.addEventListener('loadedmetadata', updateTime)
  video.addEventListener('volumechange', updateSound)
  for (const event of ['play', 'pause', 'ended']) video.addEventListener(event, label)
  video.controls = false
  watch.hidden = false
  setView(false)

  expand.hidden = !document.fullscreenEnabled
  expand.addEventListener('click', () => video.requestFullscreen())
  document.addEventListener('fullscreenchange', () => { video.controls = document.fullscreenElement === video })

  // Reflect the light of the shot without filtering a viewport-sized layer.
  preview.addEventListener('timeupdate', () => {
    if (!context || !visible || enlarged || motion.matches || preview.readyState < 2 || !('filter' in context)) return
    context.filter = 'blur(7px) saturate(1.2)'
    context.globalCompositeOperation = 'copy'
    context.drawImage(preview, 18, 10, 60, 34)
  })

  whenMatched('(prefers-reduced-motion: no-preference) and (pointer: fine)', () => {
    const x = springValue<number>(0, { stiffness: 55, damping: 18 })
    const y = springValue<number>(0, { stiffness: 55, damping: 18 })
    const draw = () => { light.style.translate = x.get() + '% ' + y.get() + '%' }
    x.on('change', () => frame.render(draw))
    y.on('change', () => frame.render(draw))
    function move(event: PointerEvent) {
      if (!visible || enlarged) return
      x.set((event.clientX / innerWidth - .5) * 8)
      y.set((event.clientY / innerHeight - .5) * 8)
    }
    function reset() { x.set(0); y.set(0) }
    hero.addEventListener('pointermove', move, { passive: true })
    hero.addEventListener('pointerleave', reset)
    return () => {
      x.destroy()
      y.destroy()
      hero.removeEventListener('pointermove', move)
      hero.removeEventListener('pointerleave', reset)
      light.style.removeProperty('translate')
    }
  })
}
