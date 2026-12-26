import { present } from './viewer'

const clock = (t: number) => Math.floor(t / 60) + ':' + String(Math.floor(t % 60)).padStart(2, '0')

export function film(cinema: HTMLElement) {
  const trigger = document.querySelector<HTMLAnchorElement>('[data-watch]')!
  const video = cinema.querySelector<HTMLVideoElement>('[data-film]')!
  const watch = cinema.querySelector<HTMLButtonElement>('[data-video-toggle]')!
  const toggle = cinema.querySelector<HTMLButtonElement>('[data-motion]')!
  const expand = cinema.querySelector<HTMLButtonElement>('[data-expand]')!
  const sound = cinema.querySelector<HTMLButtonElement>('[data-sound]')!
  const captions = cinema.querySelector<HTMLButtonElement>('[data-captions]')!
  const seek = cinema.querySelector('input')!
  const timer = cinema.querySelector<HTMLElement>('[data-time]')!
  document.addEventListener('visibilitychange', () => { if (document.hidden) video.pause() })

  function label() {
    const state = video.ended ? 'replay' : video.paused ? 'resume' : 'pause'
    toggle.dataset.state = state
    toggle.title = toggle.dataset[state]!
    toggle.setAttribute('aria-label', toggle.title)
    watch.setAttribute('aria-label', toggle.title)
    watch.toggleAttribute('data-playing', !video.paused)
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
  toggle.addEventListener('click', () => video.paused ? play() : video.pause())
  watch.addEventListener('click', () => toggle.click())
  trigger.addEventListener('click', event => {
    if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return
    event.preventDefault()
    present(cinema, trigger, video.getAttribute('aria-label')!, () => video.pause())
    if (!video.poster) video.poster = video.dataset.poster!
    video.currentTime = 0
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
  label()

  expand.hidden = !document.fullscreenEnabled
  expand.addEventListener('click', () => video.requestFullscreen())
  document.addEventListener('fullscreenchange', () => { video.controls = document.fullscreenElement === video })
}
