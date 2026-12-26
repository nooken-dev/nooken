import { inView } from 'motion'
import { present } from './viewer'

const clock = (t: number) => Math.floor(t / 60) + ':' + String(Math.floor(t % 60)).padStart(2, '0')

export function film(cinema: HTMLElement) {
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
  const motion = matchMedia('(prefers-reduced-motion: reduce)')
  const connection = (navigator as Navigator & { connection?: { saveData?: boolean } }).connection
  const automaticPreview = matchMedia('(hover: hover) and (pointer: fine)')
  const shouldPause = () => motion.matches || !!connection?.saveData || !automaticPreview.matches
  let paused = shouldPause()
  let visible = false
  let enlarged = false

  // Reuse the responsive image, including when orientation changes. Both
  // players can show a frame before their video has finished buffering.
  const poster = cinema.querySelector<HTMLImageElement>('.film-poster img')!
  function syncPoster() {
    if (poster.currentSrc) preview.poster = video.poster = poster.currentSrc
  }
  poster.addEventListener('load', syncPoster)
  syncPoster()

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
    if (!preview.src) {
      const uhd = cinema.clientWidth * devicePixelRatio > 1920
      preview.src = (uhd ? preview.dataset.uhd : preview.dataset.preview)!
    }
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
}
