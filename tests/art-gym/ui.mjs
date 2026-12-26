import { io, release } from './resources.mjs'
import { Studio } from './studio.mjs'

export const $ = id => document.getElementById(id)
export const pressed = (node, active) => node.setAttribute('aria-pressed', Boolean(active))
export function tag(type, cls, text) {
  const node = document.createElement(type)
  if (cls) node.className = cls
  if (text != null) node.textContent = text
  return node
}
export function icon(name) {
  const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg')
  const path = document.createElementNS(svg.namespaceURI, 'path')
  path.setAttribute('d', io.data.icons[name] || io.data.icons.help)
  path.setAttribute('stroke', 'currentColor')
  path.setAttribute('stroke-linecap', 'round')
  path.setAttribute('stroke-linejoin', 'round')
  path.setAttribute('stroke-width', '2')
  path.setAttribute('fill', ['play', 'pause', 'previous', 'next'].includes(name) ? 'currentColor' : 'none')
  svg.setAttribute('viewBox', '0 0 24 24')
  svg.setAttribute('aria-hidden', true)
  svg.append(path)
  return svg
}
export function action(label, callback, css = '', symbol) {
  const node = tag('button', css, label)
  if (symbol && !label) node.classList.add('icon-only')
  if (symbol) node.prepend(icon(symbol))
  node.onclick = callback
  return node
}
export function options(menu, rows, value) {
  menu.replaceChildren(...rows.map(([id, text]) => new Option(text, id)))
  menu.value = String(value)
}
export function picker(title, rows, value, change) {
  const select = tag('select', 'grow')
  select.setAttribute('aria-label', title)
  options(select, rows, value)
  select.onchange = () => change(select.value)
  return select
}
export function row(...nodes) {
  const node = tag('div', 'row')
  node.append(...nodes)
  return node
}
export function choices(items, selected, change, css = 'choices') {
  const line = tag('div', css)
  for (const [id, label] of Object.entries(items)) {
    const button = action(label, () => change(id))
    pressed(button, selected === id)
    line.append(button)
  }
  return line
}
export function heading(text, extra) {
  const node = tag('div', 'heading')
  node.append(tag('h3', '', text))
  if (extra) node.append(typeof extra === 'string' ? tag('small', '', extra) : extra)
  return node
}
export function toggle(label, value, change) {
  const node = tag('label', 'check', label)
  const box = tag('input')
  box.type = 'checkbox'
  box.checked = value
  box.onchange = () => change(box.checked)
  node.append(box)
  return node
}
export function adjust(title, value, change, min = 0, max = 1, unit = '%') {
  const line = tag('label', 'adjust', title)
  const text = tag('output')
  const slider = tag('input')
  slider.type = 'range'
  slider.min = min
  slider.max = max
  slider.step = unit === '°' ? 1 : .01
  slider.setAttribute('aria-label', title)
  line.update = v => {
    slider.value = v
    text.value = unit === '°' ? Math.round(v) + '°' : Math.round(v * 100) + unit
  }
  line.update(value)
  slider.oninput = () => {
    line.update(+slider.value)
    change(+slider.value)
  }
  line.append(slider, text)
  return line
}

export function tile(label, selected, badge, click) {
  const node = action('', click, selected ? 'selected' : '')
  node.setAttribute('aria-current', String(selected))
  node.title = label
  const img = new Image()
  img.alt = ''
  node.append(img)
  if (badge) node.append(tag('b', '', badge))
  node.append(tag('span', '', label))
  return node
}

// One additional WebGL context for the whole sheet. Reuse the current
// subject across adjacent poses, then discard it after the queue drains.
export class Thumbnails {
  constructor(load) {
    this.load = load
    this.cache = new Map()
    this.jobs = []
    this.studio = new Studio(document.createElement('canvas'), true)
    this.studio.resize(250, 238)
  }

  add(tile, item, prop, style, id, tick, frame, angle) {
    const image = tile.firstChild
    const key = JSON.stringify([item.id, prop, style, id, tick, frame, angle])
    if (this.cache.has(key)) {
      image.src = this.cache.get(key)
      return
    }
    this.jobs.push({ image, key, item, prop, style, id, tick, frame, angle })
    if (!this.busy) {
      this.busy = true
      requestAnimationFrame(() => this.fill())
    }
  }

  async fill() {
    const stage = this.studio
    let mounted = null
    while (this.jobs.length) {
      const { image, key, item, prop, style, id, tick, frame, angle } = this.jobs.shift()
      if (!image.isConnected) continue
      const name = JSON.stringify([item.id, prop, style])
      try {
        if (name !== mounted) {
          const subject = await this.load(item, prop, style)
          stage.mount(subject, prop)
          mounted = name
        }
        if (prop) stage.subject.sample(tick / 60)
        else stage.subject.sample(id, tick, {})
        stage.frame(frame, angle)
        stage.draw()
        image.src = stage.canvas.toDataURL('image/webp', .91)
        if (this.cache.size >= 96) this.cache.delete(this.cache.keys().next().value)
        this.cache.set(key, image.src)
      } catch (error) {
        image.alt = 'No preview'
        console.error(item.id, error)
      }
      await new Promise(requestAnimationFrame)
    }
    release(stage.subject)
    stage.subject = null
    stage.parts?.clear()
    this.busy = false
  }
}
