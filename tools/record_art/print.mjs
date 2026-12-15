/** Small vocabulary for the thirteen original Cove Radio cut-paper illustrations.
 * All coordinates are local to a 512-unit square. Colour strings omit '#'.
 */
let defs = []
let seed = 1
export const ivory = 'fff1ce'
export const sea = '195764'
export const ink = '202940'
export function random(a = 0, b = 1) {
  seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0
  return a + ((b - a) * seed) / 4294967296
}
const n = (value) => Math.round(value * 100) / 100
const attr = (params) =>
  Object.entries(params)
    .map(([key, value]) => ' ' + key + '="' + (typeof value === 'number' ? n(value) : value) + '"')
    .join('')
const col = (value) => (value.startsWith('url') ? value : '#' + value)
const paint = (fill, opacity) => attr({ fill: col(fill) }) + (opacity < 1 ? attr({ opacity }) : '')
export function U(count, draw) {
  return Array.from({ length: count }, (_, i) => draw(i)).join('')
}
export function P(d, fill, opacity = 1) {
  return '<path' + attr({ d }) + paint(fill, opacity) + '/>'
}
export function L(d, stroke, width = 1, opacity = 1) {
  return '<path fill="none"' + attr({ d, stroke: col(stroke), 'stroke-width': width, opacity }) + '/>'
}
export const C = (cx, cy, r, fill, opacity = 1) => '<circle' + attr({ cx, cy, r }) + paint(fill, opacity) + '/>'
export const E = (cx, cy, rx, ry, fill, opacity = 1) =>
  '<ellipse' + attr({ cx, cy, rx, ry }) + paint(fill, opacity) + '/>'
export const R = (x, y, width, height, fill, rx = 0, opacity = 1) =>
  '<rect' + attr({ x, y, width, height, rx, ry: rx }) + paint(fill, opacity) + '/>'
export const BG = (fill) => R(-4, -4, 520, 520, fill)
export const O = (cx, cy, r, stroke, width = 1, opacity = 1) =>
  '<circle fill="none"' + attr({ cx, cy, r, stroke: col(stroke), 'stroke-width': width, opacity }) + '/>'
function G(art, transform = '', opacity = 1) {
  return (
    '<g' + (transform ? attr({ transform }) : '') + (opacity < 1 ? attr({ opacity }) : '') + '>' + art + '</g>'
  )
}
export const T = (x, y, size, angle, art) =>
  G(art, 'translate(' + n(x) + ' ' + n(y) + ') rotate(' + n(angle) + ') scale(' + n(size) + ')')
export const flip = (art) => G(art, 'scale(-1 1)')
export function grad(...colors) {
  return slope(90, ...colors)
}
export function slope(angle, ...colors) {
  const id = 'mix' + defs.length
  const x = 50 * Math.cos((angle * Math.PI) / 180),
    y = 50 * Math.sin((angle * Math.PI) / 180)
  const body = colors
    .map((color, i) => {
      const [value, at] = color.split('@')
      return (
        '<stop offset="' +
        n(at === undefined ? i / (colors.length - 1) : Number(at)) +
        '" stop-color="#' +
        value +
        '"/>'
      )
    })
    .join('')
  defs.push(
    '<linearGradient id="' +
      id +
      '" x1="' +
      n(50 - x) +
      '%" y1="' +
      n(50 - y) +
      '%" x2="' +
      n(50 + x) +
      '%" y2="' +
      n(50 + y) +
      '%">' +
      body +
      '</linearGradient>'
  )
  return 'url(#' + id + ')'
}
export function clip(shape, art) {
  const id = 'mask' + defs.length
  defs.push('<clipPath id="' + id + '" clipPathUnits="userSpaceOnUse">' + shape + '</clipPath>')
  return '<g clip-path="url(#' + id + ')">' + art + '</g>'
}
export function svg(key, draw) {
  defs = []
  seed = Array.from(key).reduce((a, v) => (Math.imul(a, 33) ^ v.charCodeAt(0)) >>> 0, 1523)
  const scene = draw()
  return (
    '<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 512 512">' +
    '<defs>' +
    defs.join('') +
    '</defs><g stroke-linecap="round" stroke-linejoin="round">' +
    scene +
    '</g></svg>'
  )
}

// Shared cuts are transformed and recoloured at composition time.
export const glint = (x, y, r, fill = ivory, angle = 0) =>
  T(x, y, r / 10, angle, P('M0-12Q1.2-1.4 8.5 0Q1.2 1 0 12Q-1.4 1.2-8.5 0Q-1.1-1.2 0-12Z', fill))
export const gull = (x, y, r, fill = ink, angle = 0) =>
  T(x, y, r / 32, angle, P('M-32-4Q-9-11 0 0Q10-10 32-8Q14-5 1 6Q-11-1-32-4Z', fill))
export function ripple(x, y, w, h, count, colors, alpha = 0.75) {
  return U(count, (i) => {
    const len = random(6, w * 0.19 + 10),
      px = x + random(0, w - len),
      py = y + random(0, h)
    return E(px + len / 2, py, len / 2, random(0.65, 2.15), colors[i % colors.length], random(0.28, 1) * alpha)
  })
}
export function rays(x, y, inner, outer, count, fill, width = 2, start = 0, span = 360) {
  return U(count, (i) => T(x, y, 1, start + (span * i) / count, L('M0-' + inner + 'V-' + outer, fill, width)))
}
export function grit(x, y, w, h, count, colors, max = 2.5) {
  return U(count, (i) =>
    E(
      random(x, x + w),
      random(y, y + h),
      random(0.6, max),
      random(0.7, max * 0.8),
      colors[i % colors.length],
      random(0.45, 1)
    )
  )
}
export const cutLeaf = (x, y, height, angle, body, vein) =>
  T(
    x,
    y,
    height / 100,
    angle,
    P('M0 0C-32-12-38-66-4-100C20-87 43-37 0 0Z', body) +
      (vein ? L('M0 1Q-1-45-4-79M-1-31L-15-44M-2-49L9-64', vein, 3) : '')
  )
export const flower = (x, y, r, petals, heart, angle = 0) =>
  T(x, y, r / 10, angle, U(5, (i) => T(0, 0, 1, 72 * i, E(0, -6, 3.7, 5.6, petals))) + C(0, 0, 3.5, heart))
export const fir = (x, y, h, color, light) =>
  T(
    x,
    y,
    h / 100,
    0,
    P(
      'M-2 0L-1-18Q-12-12-26-16Q-12-27-12-35L-22-32Q-10-44-9-50L-17-48Q-8-58-7-67L-12-65Q-3-80 0-100Q4-79 12-65L7-67Q9-57 18-47L9-50Q12-40 22-32L12-34Q15-24 27-16Q12-13 2-18L2 0Z',
      color
    ) +
      (light
        ? P('M0-100Q-2-80-11-65L-6-67Q-7-57-16-48L-8-51Q-13-39-21-32L-11-35Q-11-26-25-16L0-26Z', light)
        : '')
  )
export function firLine(x, y, w, h, count, color, dy = 0) {
  return U(count, (i) =>
    fir(x + (w * i) / count, y + (dy * i) / count + random(-3, 3), random(h * 0.45, h), color)
  )
}
