// Godot 4.8's threadless export runs in this dedicated worker. Keep the
// renderer, scene construction and shader linking off the page's event loop.
// The scene doesn't accept DOM input, use audio, or persist a player profile.
const runtime = '$RUNTIME'

function configureDisplay(canvas) {
  // The stock Web template asks for these browser APIs even with keyboard,
  // clipboard, focus and audio disabled. All input lives in the host page.
  self.window = self
  self.HTMLCanvasElement = OffscreenCanvas
  self.devicePixelRatio = 1
  self.document = Object.assign(new EventTarget(), {
    activeElement: canvas,
    querySelector: selector => selector === '#coast' ? canvas : null,
    getElementById: () => null,
    head: { appendChild() {} },
    createElement(name) {
      if (name === 'canvas') return new OffscreenCanvas(1, 1)
      return Object.assign(new EventTarget(), {
        style: {}, focus() {}, blur() {}, remove() {}, setAttribute() {},
      })
    },
  })
  Object.assign(canvas, {
    id: 'coast', style: {}, parentElement: { appendChild() {} },
    focus() {}, insertAdjacentElement() {},
    getBoundingClientRect: () => ({ x: 0, y: 0, left: 0, top: 0, width: canvas.width, height: canvas.height }),
  })
  canvas.addEventListener('webglcontextlost', fail)
  const context = canvas.getContext.bind(canvas)
  canvas.getContext = (type, options) => {
    const gl = context(type, options)
    if (gl && type === 'webgl2') {
      canvas.getContext = context
      specialize(gl)
    }
    return gl
  }
}

function specialize(gl) {
  // Godot 4.8 eagerly links a direct-to-screen variant of every scene
  // material. This camera always uses postprocessing. Warm up its actual
  // daylight and depth variants instead so the driver can reuse them.
  // Match the exact template preamble and leave every other program alone.
  const preamble = flags => '#version 300 es\n' + flags.map(flag => '#define ' + flag + '\n').join('')
  const direct = preamble(['DISABLE_REFLECTION_PROBE', 'USE_RADIANCE_MAP', 'BASE_PASS', 'APPLY_TONEMAPPING'])
  const daylight = ['DISABLE_LIGHTMAP', 'DISABLE_LIGHT_OMNI', 'DISABLE_LIGHT_SPOT', 'DISABLE_LIGHT_AREA']
  const color = preamble([
    ...daylight, 'DISABLE_REFLECTION_PROBE', 'USE_DEPTH_FOG', 'USE_RADIANCE_MAP',
    'SHADOW_MODE_PCF_5', 'LIGHT_USE_PSSM2', 'LIGHT_USE_PSSM_BLEND', 'BASE_PASS', 'USE_ADDITIVE_LIGHTING',
  ])
  const depth = preamble([
    'DISABLE_LIGHTMAP', 'DISABLE_LIGHT_DIRECTIONAL', 'DISABLE_LIGHT_OMNI',
    'DISABLE_LIGHT_SPOT', 'DISABLE_LIGHT_AREA', 'DISABLE_FOG',
  ])
  const source = gl.shaderSource.bind(gl)
  gl.shaderSource = (shader, code) => {
    if (code.startsWith(direct) && code.includes('#define MAX_LIGHT_DATA_STRUCTS')) {
      const pass = code.includes('#define MODE_RENDER_DEPTH') ? depth : color
      code = pass + code.slice(direct.length)
    }
    source(shader, code)
  }
}

function fail() {
  postMessage({ type: 'coast-error' })
}

// JavaScriptBridge reads these fields from the worker's window alias.
const bridge = Object.assign(self, {
  coastProgress: 0,
  coastAspect: 0,
  coastYaw: 0,
  coastTilt: 0,
  coastRunning: true,
  coastReady: () => postMessage({ type: 'coast-ready' }),
  coastAnchor: (target, x, y) => postMessage({ type: 'coast-anchor', target, x, y }),
})

self.onmessage = ({ data }) => {
  if (data.width) {
    self.innerWidth = data.width
    self.innerHeight = data.height
    self.screen = { width: data.width, height: data.height }
  }
  if (data.progress != null) bridge.coastProgress = data.progress
  if (data.shot) bridge.coastAspect = data.shot + (self.innerWidth / self.innerHeight - data.shot) * data.reveal
  if (data.yaw != null) bridge.coastYaw = data.yaw
  if (data.tilt != null) bridge.coastTilt = data.tilt
  if (data.running != null) bridge.coastRunning = data.running
  if (!data.canvas) return
  configureDisplay(data.canvas)
  importScripts(runtime + '.js')
  const game = new Engine({
    executable: runtime, mainPack: 'coast.pck', args: ['--audio-driver', 'Dummy'],
    canvas: data.canvas, canvasResizePolicy: 2, focusCanvas: false, persistentPaths: [], onExit: fail,
  })
  game.startGame().catch(error => { console.error(error); fail() })
}
