/**
 * Convert the 2× RGB vector proof to a full-bleed print. Fine flecks, fibres,
 * overlapping paper grain and slight ink misregistration stay in image space
 * and use a fixed per-cover seed. No imported textures or other image sources.
 */
export function print(key, high) {
  if (high.length !== 1024 * 1024 * 3) throw new Error('Raster dimensions: ' + key)
  let seed = Array.from(key).reduce((a, v) => Math.imul(a, 71) ^ v.charCodeAt(0), 40791)
  function rnd() {
    seed ^= seed << 13
    seed ^= seed >>> 17
    seed ^= seed << 5
    return (seed >>> 0) / 4294967296
  }
  function field(step) {
    const width = Math.ceil(512 / step) + 2
    const values = Float32Array.from({ length: width * width }, () => rnd() - 0.5)
    return (x, y) => {
      const px = x / step,
        py = y / step,
        cx = px | 0,
        cy = py | 0
      const i = cy * width + cx,
        dx = px - cx,
        dy = py - cy
      return (
        (values[i] * (1 - dx) + values[i + 1] * dx) * (1 - dy) +
        (values[i + width] * (1 - dx) + values[i + width + 1] * dx) * dy
      )
    }
  }
  const coarse = field(23),
    mid = field(5),
    fine = field(1.75)
  const fibres = new Float32Array(512 * 512)
  for (let i = 0; i < 2400; i++) {
    const x = rnd() * 512,
      y = rnd() * 512,
      a = rnd() * Math.PI
    const len = 2 + rnd() * 6,
      tone = (rnd() - 0.45) * 23
    for (let s = 0; s < len; s += 0.5) {
      const px = Math.round(x + Math.sin(a) * s),
        py = Math.round(y + Math.cos(a) * s)
      if (px >= 0 && px < 512 && py >= 0 && py < 512)
        fibres[py * 512 + px] = tone * Math.min(1, s / 2, (len - s) / 2)
    }
  }
  const out = Buffer.alloc(512 * 512 * 3)
  let ySum = 0,
    y2 = 0
  for (let y = 0; y < 512; y++)
    for (let x = 0; x < 512; x++) {
      const q = 512 * y + x,
        j = q * 3,
        i = 3 * (y * 2048 + x * 2)
      const noise =
        (rnd() + rnd() + rnd() - 1.5) * 6.6 +
        coarse(x, y) * 5.5 +
        mid(x, y) * 7 +
        fine(x, y) * 7.5 +
        fibres[q] +
        (rnd() > 0.995 ? rnd() * 32 : 0)
      // The warm and cool inks have independent subpixel registration.
      const offset = x > 0 && x < 511 ? 3 : 0
      for (let c = 0; c < 3; c++) {
        const k = i + c
        const center = (high[k] + high[k + 3] + high[k + 3072] + high[k + 3075]) * 0.25
        const adjacent = c === 0 ? high[k - offset] : c === 2 ? high[k + 3 + offset] : center
        const ink = center * 0.912 + adjacent * 0.088
        const value = ink + noise * (c === 2 ? 1.07 : 1) + (rnd() - 0.5) * 1.7
        out[j + c] = Math.max(0, Math.min(255, Math.round(value)))
      }
      const luma = 0.24 * out[j] + 0.68 * out[j + 1] + 0.08 * out[j + 2]
      ySum += luma
      y2 += luma * luma
    }
  const sd = Math.sqrt(y2 / (512 * 512) - (ySum / (512 * 512)) ** 2)
  if (sd < 26) throw new Error('Narrow value range in ' + key + ' (' + sd.toFixed(2) + ')')
  return out
}
