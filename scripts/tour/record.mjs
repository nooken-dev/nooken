// Capture one continuous run of the game. No external site, physical
// device, real save, microphone, screen recorder or signed-in account.
import { spawnSync } from 'node:child_process'
import { mkdirSync, mkdtempSync, readFileSync, rmSync, renameSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = resolve(fileURLToPath(new URL('../../', import.meta.url)))
const dir = join(root, 'target/godot/tour')
const film = 'A-morning-in-Puffin-Bay.mp4'
const preview = process.argv.includes('--stills')
const fps = 60
mkdirSync(dir, { recursive: true })

function run(file, args, options = {}) {
  const result = spawnSync(file, args, { cwd: root, windowsHide: true, stdio: 'inherit', ...options })
  if (result.error) throw result.error
  if (result.status !== 0) throw Error(file + ' failed with exit code ' + result.status)
}

if (!process.argv.includes('--encode-only')) {
  const godot = process.env.GAMEOS_GODOT ||
    join(process.env.LOCALAPPDATA, 'GameOSTools', 'Godot_v4.8-stable_win64_console.exe')
  const profile = mkdtempSync(join(dir, 'take-'))
  run(godot, [
    '--path', 'game', '--position', '4300,200', '--disable-crash-handler',
    '--resolution', '1600x960', '--fixed-fps', String(fps), '--disable-vsync',
    '--quit-after', '6600', '--script', join(root, 'scripts/tour/play.gd'),
    '--log-file', join(dir, preview ? 'preview.log' : 'take.log'),
    ...(preview ? ['--audio-driver', 'Dummy', '--', '--stills'] : ['--write-movie', join(dir, 'take.avi')]),
  ], { env: { ...process.env, PUFFIN_QA_PROFILES: profile.replaceAll('\\', '/') } })
  rmSync(profile, { recursive: true, force: true, maxRetries: 4 })
}

if (!preview) {
  const log = readFileSync(join(dir, 'take.log'), 'utf8')
  const mark = name => Number(log.match(new RegExp('^' + name + ' (\\d+)', 'm'))?.[1]) / fps
  const start = mark('IN')
  const total = mark('OUT') - start
  if (!(total > 0) || !/QA checks \d+ issues 0/.test(log) || /(?:FAIL |ERROR:)/.test(log))
    throw Error('No complete recording with passing interaction checks')
  const end = (total - 0.84).toFixed(5)
  const fade = 'fade=in:st=0:d=0.32,fade=out:st=' + end + ':d=0.84'
  const video = 'scale=in_color_matrix=bt601:out_color_matrix=bt709:in_range=full:out_range=tv,format=yuv420p,'
  // The live mix leaves headroom for simultaneous effects. Bring it up
  // for the film and catch individual clicks before the AAC conversion.
  const audio = 'volume=11.8dB,alimiter=limit=0.8128:attack=4:release=80:level=0:latency=1,'
  run('ffmpeg', [
    '-v', 'error', '-y', '-ss', String(start), '-i', join(dir, 'take.avi'), '-t', String(total),
    '-vf', video + fade, '-af', audio + fade.replaceAll('fade=', 'afade='),
    '-c:v', 'libx264', '-preset', 'fast', '-threads', '10', '-crf', '17',
    '-colorspace', 'bt709', '-color_primaries', 'bt709', '-color_trc', 'bt709',
    '-c:a', 'aac', '-b:a', '192k', '-movflags', '+faststart',
    '-metadata', 'title=A morning in Puffin Bay', join(dir, film),
  ])
  const output = join(root, 'docs/evidence/native', film)
  mkdirSync(join(root, 'docs/evidence/native'), { recursive: true })
  renameSync(join(dir, film), output)
  console.log(output, total.toFixed(2), 'seconds')
}

