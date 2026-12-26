import { inView } from 'motion'
import vertex from './weather.vert?raw'
import fragment from './weather.frag?raw'

// The four paintings share landmarks. Trace the open water in original image
// pixels, leaving a small margin around the coast, boats, desk and bearcat.
const landscape = {
  top: 615, bottom: 820,
  water: `M115 706 L310 686 479 671 402 625 644 625 635 673 670 706
    592 721 586 779 Q487 704 385 758 L213 760 Z
    M794 625 H1140 L1144 660 H1200 L1198 625 H1278 L1276 710 H1365 L1364 636
    1410 638 1440 663 1550 667 1440 739 1328 779 1125 784 1110 727 1053 719
    1044 661 932 663 928 686 924 690 886 687 886 633 795 633 Z`,
}
const portrait = {
  top: 1160, bottom: 1410,
  water: `M45 1246 L277 1214 286 1222 273 1286 305 1320 254 1343 230 1364
    Q161 1304 84 1352 Z
    M318 1184 H595 L591 1209 H642 L640 1185 H743 L754 1205 758 1244 814 1262
    875 1271 844 1315 778 1360 758 1358 715 1360 701 1288 568 1293
    569 1307 542 1305 540 1240 445 1239 438 1202 371 1190 317 1193 Z
    M695 1185 L651 1267 H739 L712 1185 Z`,
}

function renderer(gl: WebGL2RenderingContext) {
  const program = gl.createProgram()!
  for (const [type, source] of [[gl.VERTEX_SHADER, vertex], [gl.FRAGMENT_SHADER, fragment]] as const) {
    const shader = gl.createShader(type)!
    gl.shaderSource(shader, source)
    gl.compileShader(shader)
    gl.attachShader(program, shader)
    gl.deleteShader(shader)
  }
  gl.linkProgram(program)
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) {
    console.warn('Island effects unavailable', gl.getProgramInfoLog(program))
    gl.deleteProgram(program)
    return
  }
  gl.useProgram(program)
  gl.enable(gl.BLEND)
  gl.blendFuncSeparate(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA, gl.ONE, gl.ONE_MINUS_SRC_ALPHA)
  gl.bindTexture(gl.TEXTURE_2D, gl.createTexture())
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR)
  const uniform = (name: string) => gl.getUniformLocation(program, name)
  const viewport = uniform('viewport'), bay = uniform('bay'), weather = uniform('weather'), time = uniform('time')

  let painting = ''
  return (image: HTMLImageElement, width: number, height: number, art: HTMLElement, mode: string) => {
    const tall = image.naturalHeight > image.naturalWidth
    const { top, bottom, water } = tall ? portrait : landscape
    // Upload the masked strip once per painting. The shader never moves the background itself.
    if (painting !== image.src) {
      const strip = document.createElement('canvas')
      strip.width = image.naturalWidth
      strip.height = bottom - top
      const ctx = strip.getContext('2d')!
      ctx.translate(0, -top)
      ctx.filter = 'blur(3px)'
      ctx.fill(new Path2D(water), 'evenodd')
      ctx.filter = 'none'
      ctx.globalCompositeOperation = 'source-in'
      ctx.drawImage(image, 0, 0)
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, strip)
      painting = image.src
    }
    // Match the bottom-aligned CSS painting, including any portrait crop.
    const scale = art.offsetHeight / image.naturalHeight
    const span = Math.max(width, image.naturalWidth * scale)
    gl.uniform4f(bay, (width - span) / 2, art.offsetTop + top * scale, span, (bottom - top) * scale)
    gl.viewport(0, 0, gl.drawingBufferWidth, gl.drawingBufferHeight)
    gl.uniform2f(viewport, width, height)
    const layer = mode === 'rain' ? 1 : mode === 'snow' ? 2 : 0
    gl.uniform1i(weather, layer)
    const count = layer ? Math.min(2300, Math.ceil(width * height / (layer === 1 ? 1200 : 2900))) : 0
    return (now: number) => {
      gl.clear(gl.COLOR_BUFFER_BIT)
      gl.uniform1f(time, now / 1000)
      gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 4, 1 + count)
    }
  }
}

export function weather(canvas: HTMLCanvasElement) {
  const hero = canvas.parentElement!
  const art = hero.querySelector<HTMLElement>('.island-painting')!
  const motion = matchMedia('(prefers-reduced-motion: no-preference)')
  let visible = false
  let frame = 0
  let version = 0
  let render: ReturnType<typeof renderer>
  let image = new Image()

  function stop() {
    version++
    cancelAnimationFrame(frame)
    canvas.hidden = true
  }

  async function update() {
    stop()
    if (!visible || document.hidden || !motion.matches) return
    // CSS chooses both the scene and its orientation, even without JavaScript.
    const url = getComputedStyle(hero).backgroundImage.match(/^url\("(.+)"\)$/)?.[1]
    if (!url) return
    const current = version
    if (image.src !== url) {
      image = new Image()
      image.src = url
    }
    try { await image.decode() } catch { return }
    if (current !== version) return
    if (!render) {
      const gl = canvas.getContext('webgl2', { antialias: false, depth: false, powerPreference: 'low-power' })
      if (!gl || gl.isContextLost()) return
      render = renderer(gl)
      if (!render) return
    }
    const width = hero.clientWidth, height = hero.clientHeight
    const density = Math.min(devicePixelRatio, 2, Math.sqrt(2_000_000 / (width * height)))
    canvas.width = Math.round(width * density)
    canvas.height = Math.round(height * density)
    const draw = render(image, width, height, art, document.documentElement.dataset.weather!)
    canvas.hidden = false
    function animate(now: number) {
      draw(now)
      frame = requestAnimationFrame(animate)
    }
    frame = requestAnimationFrame(animate)
  }

  inView(hero, () => {
    visible = true
    update()
    return () => { visible = false; stop() }
  })
  new ResizeObserver(update).observe(hero)
  canvas.addEventListener('webglcontextlost', event => { event.preventDefault(); stop(); render = undefined })
  canvas.addEventListener('webglcontextrestored', update)
  document.addEventListener('nooken:theme', update)
  document.addEventListener('visibilitychange', update)
  motion.addEventListener('change', update)
}
