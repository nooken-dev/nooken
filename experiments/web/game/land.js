// Metres, right handed. The first overlook is south of the falls (+Z).
export const { sin, cos, hypot, abs, min, max, floor, PI } = Math
export const clamp = (x, a = 0, b = 1) => max(a, min(x, b))
export function smooth(a, b, x) {
  const t = clamp((x - a) / (b - a))
  return t * t * (3 - 2 * t)
}
export const mix = (a, b, t) => a + (b - a) * t
export function dice(seed) {
  return (low = 0, high = 1) => {
    seed = (Math.imul(seed, 1664525) + 1013904223) | 0
    return low + ((high - low) * (seed >>> 0)) / 4294967296
  }
}
const rand = dice(378)
const points = Float32Array.from({ length: 65536 }, () => rand(-1, 1))
export function noise(x, z) {
  const a = floor(x),
    b = floor(z),
    u = smooth(0, 1, x - a),
    v = smooth(0, 1, z - b)
  const i = (a & 255) + 256 * (b & 255),
    j = ((a + 1) & 255) + 256 * (b & 255)
  return mix(mix(points[i], points[j], u), mix(points[(i + 256) & 65535], points[(j + 256) & 65535], u), v)
}
export const mills = [
  { model: 'mill', x: -9.35, z: -7.27, y: 0.72, angle: 0.48, size: 0.896 },
  { model: 'lodge', x: 10.14, z: -3.46, y: 1.11, angle: -0.67, size: 0.856 },
  { model: 'lodge', x: -18, z: -16, y: 3.14, angle: 0.55, size: 0.82 },
  { model: 'mill', x: 20, z: -13.5, y: 4.33, angle: -0.95, size: 0.76 },
]
export const benches = [
  { x: -4.35, z: 8.25, y: 2.49, angle: 0.41 },
  { x: 4.35, z: 8.25, y: 2.49, angle: -0.41 },
]
export const pathX = (z) =>
  1.27 * sin((z - 1) * 0.29) * smooth(-3, 3, z) * smooth(12, 8, z) - 0.33 * sin(0.36 * (z - 12))
export const bridgeZ = -5.45
export const onBridge = (x, z) => abs(z - bridgeZ) < 1.42 && abs(x) < 4.86
export const bridgeY = (x) => 0.71 + 1.06 * max(0, 1 - (x * x) / 22.4)
export const cliffZ = (x) => -39 + sin(x * 0.368) * 1.1 + abs(x) * 0.26
export const cliffY = (x) => 7.76 + sin(x * 0.36) * 0.42 + abs(x) * 0.048
export function road(x, z) {
  const main = abs(x - pathX(z)) + max(0, -z - 0.44)
  const right = hypot(max(0, x - 9, -x), z - (2.45 + 0.23 * sin(x * 0.6) - max(x - 5, 0) * 0.43))
  const left = hypot(max(0, -x - 9, x), z - 2.44 + max(-x - 3, 0) * 0.22)
  const bend = hypot(max(0, abs(x) - 7), z - bridgeZ)
  const fork = min(hypot(x - 5, z + 2.14) * 0.6, hypot(x + 7, z + 4) * 0.7)
  const spur = hypot(max(0, abs(x) - 4), z - 8.3)
  return min(
    main,
    right + 0.24,
    left + 0.27,
    bend + 0.25,
    fork + 0.34,
    spur + 0.57,
    abs(x - 5.55) + max(0, abs(z + 2) - 3) + 0.46
  )
}
export function inlet(x, z) {
  const lake = hypot(x, (z + 24) * 0.79) - 12.6
  const stream =
    z < bridgeZ
      ? abs(x + 0.78 * cos(z * 0.33)) - 1.98
      : x > 0
        ? hypot(x, z - bridgeZ) - 2.17
        : abs(hypot(x, z - bridgeZ - 4.4) - 4.4) - 1.72
  const outlet = abs(z + 0.89 + 0.46 * sin(x * 0.51)) + max(0, x + 3.8) - 1.595
  return min(
    lake,
    z < bridgeZ ? stream : x >= 0 ? stream : abs(hypot(x + 4.3, z - bridgeZ) - 4.3) - 1.54,
    outlet
  )
}
export function ground(x, z) {
  const d = noise(x * 0.15, z * 0.15),
    n = noise(x * 0.57, z * 0.57),
    grit = noise(x * 2.4, z * 2.4)
  const flank = smooth(5, 19, abs(x)) * (2.32 + 1.5 * d) + smooth(13, 39, hypot(x, min(0, z + 8))) * 5.8
  let h = 0.61 + smooth(-2, 18, z) * 3.28 + flank + smooth(17, 30, z) * 4.2
  const grass = smooth(0.92, 3, road(x, z))
  h += (d * 0.49 + n * 0.1) * (0.13 + 0.87 * grass) + grit * (0.014 + grass * 0.025)
  const shore = inlet(x, z) + n * 0.31 + d * 0.52
  h = mix(max(-1.9, shore * 0.47 - 0.048), h, smooth(0.03, 4.2 + flank * 0.64, shore))
  h = mix(h, cliffY(x) - 0.59 + noise(x * 0.32, z * 0.25) * 0.5, smooth(1, -1, z - cliffZ(x)))
  for (const m of mills) h = mix(m.y, h, smooth(3.16 * m.size, 5.89 * m.size, hypot(x - m.x, z - m.z)))
  for (const b of benches) h = mix(b.y, h, smooth(1.76, 3.72, hypot(x - b.x, (z - b.z) * 1.47)))
  return h
}
export function surface(x, z) {
  return onBridge(x, z) ? max(ground(x, z), bridgeY(x)) : ground(x, z)
}
export function area(x, z) {
  return z > 10
    ? 'High meadow'
    : x < -3.7
      ? 'Mill garden'
      : x > 3.7
        ? 'Hearthside'
        : z < -2
          ? 'Stone bridge'
          : 'Meadow path'
}
export function local(x, z, o) {
  const dx = x - o.x,
    dz = z - o.z
  return [dx * cos(o.angle) - dz * sin(o.angle), dx * sin(o.angle) + dz * cos(o.angle)]
}
export function supported(x, z) {
  for (const b of benches) {
    const [u, v] = local(x, z, b)
    if (abs(u) < 1.73 && abs(v) < 0.64) return b.y + 0.91
  }
  return surface(x, z)
}
export function traversable(x, z, objects = []) {
  if (abs(x) > 23 || z > 19 || z < -16.6 || surface(x, z) < 0.106) return false
  if (onBridge(x, z) && abs(x) < 3.89 && abs(z - bridgeZ) > 1.18) return false
  for (const m of mills) {
    const [u, v] = local(x, z, m)
    if (abs(u) < 2.8 * m.size && abs(v) < 2.58 * m.size) return false
  }
  for (const b of benches) {
    const [u, v] = local(x, z, b)
    if (abs(u) < 1.94 && abs(v) < 0.875) return false
  }
  return !objects.some((o) => hypot(o.x - x, o.z - z) < o.radius)
}
