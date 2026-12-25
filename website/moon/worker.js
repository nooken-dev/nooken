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
    querySelector: selector => selector === '#moon' ? canvas : null,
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
    id: 'moon', style: {}, parentElement: { appendChild() {} },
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
  // Godot links general-purpose variants for every material on first use.
  // The only real light in this scene is the shadowed directional sun, which
  // is in the additive pass. Skip unused base-pass light loops and fog.
  const source = gl.shaderSource.bind(gl)
  const lighting = [
    '#define DISABLE_LIGHT_OMNI', '#define DISABLE_LIGHT_SPOT',
    '#define DISABLE_LIGHT_AREA', '#define DISABLE_LIGHT_DIRECTIONAL', '#define DISABLE_FOG',
  ].join('\n')
  const marker = '#define MAX_LIGHT_DATA_STRUCTS'
  gl.shaderSource = (shader, code) => source(shader, code.replace(marker, lighting + '\n' + marker))

  // A synchronous LINK_STATUS query also stalls the browser compositor.
  // Keep the driver compiling in parallel. Sleep between completion checks
  // in isolated documents, with a bounded fallback on ordinary static hosts.
  const compiler = gl.getExtension('KHR_parallel_shader_compile')
  if (!compiler) return
  const wait = self.crossOriginIsolated ? new Int32Array(new SharedArrayBuffer(4)) : null
  const status = gl.getProgramParameter.bind(gl)
  gl.getProgramParameter = (program, parameter) => {
    if (parameter === gl.LINK_STATUS) {
      const deadline = performance.now() + 500
      while (!status(program, compiler.COMPLETION_STATUS_KHR) && performance.now() < deadline) {
        if (wait) Atomics.wait(wait, 0, 0, 3)
      }
    }
    return status(program, parameter)
  }
}

function fail() {
  postMessage({ type: 'moon-error' })
}

self.tourReady = () => postMessage({ type: 'moon-ready' })
self.tourAnchor = (target, x, y) => postMessage({ type: 'moon-anchor', target, x, y })
self.onmessage = ({ data }) => {
  if (data.width) {
    self.innerWidth = data.width
    self.innerHeight = data.height
    self.screen = { width: data.width, height: data.height }
  }
  // Draw once even when warming below the fold. The page sends the real
  // visibility once the first frame has reached the OffscreenCanvas.
  Object.assign(self, {
    tourDistance: data.distance || 0, tourProgress: data.progress, tourRunning: !!data.canvas || data.running,
    tourWide: data.wide, tourEntry: data.entry, tourYaw: data.yaw,
    tourTilt: data.tilt, tourItem: data.item,
  })
  if (!data.canvas) return
  configureDisplay(data.canvas)
  importScripts(runtime + '.js')
  const game = new Engine({
    executable: runtime, mainPack: 'moon.pck', args: ['--audio-driver', 'Dummy'],
    canvas: data.canvas, canvasResizePolicy: 2, focusCanvas: false, persistentPaths: [], onExit: fail,
  })
  game.startGame().catch(error => { console.error(error); fail() })
}
