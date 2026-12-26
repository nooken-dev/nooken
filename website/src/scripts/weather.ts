import { inView } from 'motion'

// The still paintings include the weather. Only animate the closest drops and flakes.
export function weather(canvas: HTMLCanvasElement) {
  const hero = canvas.parentElement!
  const motion = matchMedia('(prefers-reduced-motion: no-preference)')
  let visible = false
  let frame = 0

  function update() {
    cancelAnimationFrame(frame)
    canvas.hidden = true
    const mode = document.documentElement.dataset.weather
    if (!visible || document.hidden || !motion.matches || (mode !== 'rain' && mode !== 'snow')) return
    const ctx = canvas.getContext('2d')
    if (!ctx) return
    const rain = mode === 'rain'
    const width = canvas.width = hero.clientWidth
    const height = canvas.height = hero.clientHeight
    const count = Math.min(420, Math.ceil(width * height / (rain ? 4200 : 7000)))
    const particles = Array.from({ length: count }, () => ({
      x: Math.random() * width, y: Math.random() * height, depth: .35 + Math.random() * .65,
    }))
    canvas.hidden = false
    ctx.strokeStyle = '#d4efff'
    ctx.fillStyle = '#fff'
    let last = performance.now()
    const draw = (now: number) => {
      const elapsed = Math.min(now - last, 50) / 1000
      last = now
      ctx.clearRect(0, 0, width, height)
      for (const p of particles) {
        const fall = elapsed * p.depth * (rain ? 1100 : 76)
        p.y += fall
        p.x += rain ? -fall * .28 : fall * (.23 + Math.sin(now / 1100 + p.depth * 30) * .5)
        if (p.y > height + 24) p.y = -4
        if (p.x < 0) p.x += width
        if (p.x > width) p.x -= width
        ctx.globalAlpha = p.depth * (rain ? .36 : .92)
        ctx.beginPath()
        if (rain) {
          ctx.moveTo(p.x, p.y)
          ctx.lineTo(p.x + 6 * p.depth, p.y - 21 * p.depth)
          ctx.stroke()
        } else {
          ctx.arc(p.x, p.y, p.depth * 3, 0, Math.PI * 2)
          ctx.fill()
        }
      }
      frame = requestAnimationFrame(draw)
    }
    frame = requestAnimationFrame(draw)
  }

  inView(hero, () => {
    visible = true
    update()
    return () => { visible = false; update() }
  })
  new ResizeObserver(update).observe(hero)
  document.addEventListener('landside:theme', update)
  document.addEventListener('visibilitychange', update)
  motion.addEventListener('change', update)
}
