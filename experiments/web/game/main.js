import { play } from './play.js'
import { openSpace } from './storage.js'
import { film } from './film.js'
import * as T from 'three'
import { clamp } from './land.js'
import { terrain, water, atmosphere, stoneBridge } from './valley.js'
import { time, night } from './palette.js'
import { traveller, village, lamplight } from './rover.js'
import { meadow, woods, banks, motes } from './garden.js'

async function start() {
  const scene = new T.Scene(),
    camera = new T.PerspectiveCamera(49, 1, 0.068, 189)
  const canvas = document.querySelector('#world')
  const renderer = new T.WebGLRenderer({ canvas, antialias: true, powerPreference: 'high-performance' })
  renderer.shadowMap.enabled = true
  renderer.shadowMap.type = T.PCFShadowMap
  const pipeline = film(renderer, scene, camera)
  function resize() {
    camera.aspect = innerWidth / innerHeight
    camera.updateProjectionMatrix()
    renderer.setPixelRatio(Math.min(1.5, devicePixelRatio))
    renderer.setSize(innerWidth, innerHeight, false)
    pipeline.resize()
  }
  window.addEventListener('resize', resize)
  resize()
  const load = Promise.all([traveller(scene), village(scene), atmosphere(scene), openSpace()])
  const land = terrain(scene)
  stoneBridge(scene)
  const flow = water(scene)
  woods(scene, land.blockers)
  meadow(scene)
  banks(scene)
  motes(scene)
  const [player, spin, lighting, vault] = await load
  const control = play(scene, camera, player, land, vault)
  const lamps = lamplight(scene, player)
  let lite = localStorage.getItem('mossfall-mode') === 'lite'
  addEventListener('keydown', (event) => {
    if (event.code === 'KeyP' && !event.repeat && !document.querySelector('dialog[open]') && !event.ctrlKey) {
      lite = !lite
      localStorage.setItem('mossfall-mode', lite ? 'lite' : 'full')
    }
  })
  let previous = performance.now()
  function frame(now) {
    const dt = clamp((now - previous) * 0.001, 0.00001, 0.06)
    previous = now
    time.value += dt
    lamps(time.value)
    lighting(night.value)
    spin(time.value)
    flow(time.value)
    player.animate(time.value, dt, control(dt))
    if (lite) renderer.render(scene, camera)
    else pipeline.render()
    requestAnimationFrame(frame)
  }
  frame(previous)
  document.getElementById('loading').remove()
}
start().catch((e) => {
  console.error(e)
  document.getElementById('loading').textContent = 'Could not start Mossfall. ' + e.message
})
