import { $ } from './ui.mjs'

const fit = (value, min, max) => Math.max(min, Math.min(max, value))
const paths = [
  ['Head', 'Neck', 'Body'], ['Neck', 'ArmL', 'ForearmL', 'HandL'],
  ['Neck', 'ArmR', 'ForearmR', 'HandR'], ['Body', 'ThighL', 'CalfL', 'FootL'],
  ['Body', 'ThighR', 'CalfR', 'FootR']
]

export class Overlay {
  constructor(studio, update, frame, pause) {
    this.studio = studio
    const layer = this.frame = $('scene')
    this.ctx = $('guides').getContext('2d')
    this.marks = []
    this.wipe = .5
    this.compare('single')
    this.changeWipe(this.wipe)
    const point = e => {
      const box = layer.getBoundingClientRect()
      return [(e.clientX - box.left) / box.width, (e.clientY - box.top) / box.height]
    }
    let drag
    layer.oncontextmenu = e => e.preventDefault()
    layer.onpointerdown = e => {
      if (drag) return
      const mode = e.target === $('curtain') ? 'wipe' : e.button || e.shiftKey ? 'pan' : this.pen ? 'ink' : 'orbit'
      if (mode === 'ink') {
        pause()
        this.marks.push([point(e)])
      }
      drag = { mode, id: e.pointerId, x: e.clientX, y: e.clientY }
      layer.setPointerCapture(e.pointerId)
    }
    layer.onpointermove = e => {
      if (!drag || drag.id !== e.pointerId) return
      const dx = e.clientX - drag.x, dy = e.clientY - drag.y
      drag.x = e.clientX
      drag.y = e.clientY
      if (drag.mode === 'wipe') return this.changeWipe(point(e)[0])
      if (drag.mode === 'ink') {
        this.marks.at(-1)?.push(point(e))
        return this.paint()
      }
      if (drag.mode === 'pan') studio.translate(dx, dy)
      if (drag.mode === 'orbit') {
        studio.yaw -= dx * .36
        studio.elevation = fit(studio.elevation + dy * .3, -85, 85)
      }
      update()
    }
    layer.onlostpointercapture = e => { if (drag?.id === e.pointerId) drag = null }
    layer.ondblclick = () => { if (!this.pen) frame() }
    layer.addEventListener('wheel', e => {
      e.preventDefault()
      studio.zoom = fit(studio.zoom * Math.exp(-e.deltaY * (e.deltaMode === 1 ? .03 : .0012)), .25, 2 ** 3.5)
      update()
    }, { passive: false })
    $('curtain').onkeydown = e => {
      if (e.key === 'ArrowRight' || e.key === 'ArrowLeft') {
        e.preventDefault()
        e.stopPropagation()
        this.changeWipe(this.wipe + (e.key === 'ArrowLeft' ? -.025 : .025))
      }
    }
  }

  resize(width, height, ratio) {
    const c = this.ctx.canvas
    c.width = Math.floor(width * ratio)
    c.height = Math.floor(height * ratio)
    this.ctx.setTransform(ratio, 0, 0, ratio, 0, 0)
    this.paint()
  }

  draw(enabled) {
    this.pen = enabled
    this.frame.style.cursor = enabled ? 'crosshair' : ''
  }

  changeWipe(value) {
    this.wipe = fit(value, .01, .99)
    this.frame.style.setProperty('--wipe', this.wipe * 100 + '%')
    $('curtain').setAttribute('aria-valuenow', Math.round(this.wipe * 100))
  }

  compare(mode) {
    this.mode = this.label ? mode : 'single'
    this.frame.dataset.compare = this.mode
    $('pinned').hidden = this.mode === 'single'
    $('curtain').hidden = this.mode !== 'wipe'
  }

  async pin(label, source) {
    const image = new Image()
    const factor = source ? null : this.studio.widthFactor
    image.src = source || this.studio.canvas.toDataURL('image/png')
    image.alt = label
    await image.decode()
    this.captureFactor = factor
    this.label = label
    $('pinned').querySelector('img').replaceWith(image)
    $('pinned').querySelector('span').textContent = label
    this.compare('pair')
  }

  // Apply the same aspect correction as the camera so a pinned pose and
  // the live pose remain at equal scale when the stage splits in half.
  referenceSize(width, height, image) {
    const ratio = image.naturalWidth / image.naturalHeight
    if (!this.captureFactor) {
      const h = Math.min(height, width / ratio)
      return [h * ratio, h]
    }
    const fit = r => Math.min(1, r * this.captureFactor)
    const h = height * fit(width / height) / fit(ratio)
    return [h * ratio, h]
  }

  paint() {
    const ctx = this.ctx
    const { clientWidth: w, clientHeight: h } = this.frame
    if (this.mode !== 'single') {
      const image = $('pinned').querySelector('img')
      const [width, height] = this.referenceSize(this.mode === 'pair' ? w / 2 : w, h, image)
      image.style.width = width + 'px'
      image.style.height = height + 'px'
    }
    ctx.clearRect(0, 0, w, h)
    ctx.lineCap = ctx.lineJoin = 'round'
    if (this.studio.subject?.joints && (this.rig || this.action)) {
      const joints = this.studio.subject.joints()
      ctx.save()
      if (this.mode === 'pair') ctx.translate(w / 2, 0)
      ctx.beginPath()
      ctx.rect(0, 0, this.studio.width, h)
      ctx.clip()
      for (const [i, chain] of (joints.chains || paths).entries()) {
        const points = chain.filter(key => joints[key]).map(key => this.studio.project(joints[key]))
        if (points.length < 2) continue
        const color = i === 0 ? '#fff4bc' : i % 2 ? '#56ecc2' : '#ff9c59'
        if (this.rig) {
          ctx.beginPath()
          for (const p of points) ctx.lineTo(...p)
          stroke(ctx, color)
          for (const p of points) {
            ctx.beginPath()
            ctx.arc(...p, joints.chains ? 2.1 : 4, 0, Math.PI * 2)
            ctx.fillStyle = color
            ctx.fill()
            ctx.lineWidth = 1.5
            ctx.strokeStyle = '#302b24'
            ctx.stroke()
          }
        }
        if (this.action && (i > 0 || joints.chains)) {
          if (i >= 3 && joints.Head) points.unshift(this.studio.project(joints.Head))
          ctx.beginPath()
          ctx.moveTo(...points[0])
          for (let n = 1; n < points.length; n++) {
            const a = points[n - 2] || points[0], b = points[n - 1], c = points[n], d = points[n + 1] || c
            ctx.bezierCurveTo(b[0] + (c[0] - a[0]) / 6, b[1] + (c[1] - a[1]) / 6,
              c[0] - (d[0] - b[0]) / 6, c[1] - (d[1] - b[1]) / 6, ...c)
          }
          stroke(ctx, color)
        }
      }
      ctx.restore()
    }
    for (const mark of this.marks) {
      ctx.beginPath()
      for (const [x, y] of mark) ctx.lineTo(x * w, y * h)
      ctx.lineWidth = 3
      ctx.strokeStyle = '#b34d2c'
      ctx.stroke()
    }
  }

  save(name) {
    const out = document.createElement('canvas')
    out.width = this.ctx.canvas.width
    out.height = this.ctx.canvas.height
    const ctx = out.getContext('2d')
    ctx.fillStyle = '#fbf3e6'
    ctx.fillRect(0, 0, out.width, out.height)
    const left = this.mode === 'pair' ? out.width / 2 : 0
    ctx.drawImage(this.studio.canvas, left, 0, out.width - left, out.height)
    if (this.mode !== 'single') {
      const img = $('pinned').querySelector('img')
      const [width, height] = this.referenceSize(out.width - left, out.height, img)
      ctx.save()
      ctx.beginPath()
      ctx.rect(0, 0, left || this.wipe * out.width, out.height)
      ctx.clip()
      ctx.fillRect(0, 0, out.width, out.height)
      ctx.drawImage(img, (out.width - left - width) / 2, (out.height - height) / 2, width, height)
      ctx.restore()
    }
    ctx.drawImage(this.ctx.canvas, 0, 0)
    const link = document.createElement('a')
    link.download = name + '.png'
    link.href = out.toDataURL()
    link.click()
  }
}

function stroke(ctx, color) {
  ctx.strokeStyle = 'rgba(38,32,24,.6)'
  ctx.lineWidth = 5
  ctx.stroke()
  ctx.lineWidth = 2.5
  ctx.strokeStyle = color
  ctx.stroke()
}
