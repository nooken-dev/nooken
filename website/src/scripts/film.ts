import { present } from './viewer'
import { whenMatched } from './motion'

const clock = (t: number) => Math.floor(t / 60) + ':' + String(Math.floor(t % 60)).padStart(2, '0')

function hoverPreview(trigger: HTMLAnchorElement, clip: HTMLVideoElement) {
  const face = trigger.querySelector<HTMLElement>('.btn')!
  whenMatched('(hover: hover) and (pointer: fine) and (prefers-reduced-motion: no-preference)', () => {
    const controller = new AbortController()
    const options = { signal: controller.signal }
    let hovering = false
    function hide() {
      if (!hovering) return
      hovering = false
      face.style.translate = ''
      delete clip.dataset.visible
      clip.pause()
    }
    function follow(event: PointerEvent) {
      if (event.pointerType !== 'mouse' || event.buttons) return
      // Move only the face so the link's hit area and the pointer never chase each other.
      const box = trigger.getBoundingClientRect()
      const dx = (event.clientX - box.left) / box.width - .5
      const dy = (event.clientY - box.top) / box.height - .5
      face.style.translate = (dx * 18) + 'px ' + (dy * 12) + 'px'
      const width = clip.offsetWidth, height = clip.offsetHeight
      const x = Math.min(innerWidth - width - 12, event.clientX + 20)
      const y = box.bottom + height + 20 < innerHeight ? box.bottom + 16 : box.top - height - 16
      clip.style.translate = x + 'px ' + Math.max(8, y + dy * 12) + 'px'
      if (hovering) return
      hovering = true
      if (!clip.src) {
        clip.poster = clip.dataset.poster!
        clip.src = clip.dataset.preview!
      }
      clip.muted = true
      void clip.play().then(() => {
        if (hovering) clip.dataset.visible = ''
      }).catch(() => { /* A blocked preview leaves the normal film link usable. */ })
    }
    trigger.addEventListener('pointerenter', follow, options)
    trigger.addEventListener('pointermove', follow, options)
    for (const type of ['pointerleave', 'pointercancel', 'click']) trigger.addEventListener(type, hide, options)
    for (const type of ['blur', 'scroll', 'resize', 'pagehide']) window.addEventListener(type, hide, options)
    document.addEventListener('keydown', hide, options)
    return () => { hide(); controller.abort() }
  })
}

export function film(cinema: HTMLElement) {
  const trigger = document.querySelector<HTMLAnchorElement>('[data-watch]')!
  hoverPreview(trigger, document.querySelector<HTMLVideoElement>('[data-preview]')!)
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
