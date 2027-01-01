/** Import into an isolated Godot project, then check against the real catalogue. */
import { copyFileSync, mkdirSync, readdirSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';

const root = fileURLToPath(new URL('../../',import.meta.url));
const scratch = join(root, 'target', 'objects');
const input = join(root, 'game', 'features', 'objects');
const runtime = join(scratch, 'features', 'objects');
const render = process.argv.includes('--render');
const godot = process.argv.slice(2).find(arg => !arg.startsWith('--')) ?? process.env.GODOT ?? (process.platform === 'win32'
  ? join(process.env.LOCALAPPDATA, 'GameOSTools', 'Godot_v4.8-stable_win64_console.exe')
  : 'godot');

mkdirSync(join(runtime, 'meshes'), { recursive: true });
const settings = join(scratch, 'project.godot');
writeFileSync(settings, 'config_version=5\n[shader_globals]\nnooken_bloom_emission={"type": "float", "value": 0.0}\n');
for (const folder of ['', 'meshes']) {
  for (const item of readdirSync(join(input, folder))) {
    if (/\.(gd|gdshader|glb)$/.test(item)) {
      copyFileSync(join(input, folder, item), join(runtime, folder, item));
    }
  }
}
mkdirSync(join(runtime, 'assets'), { recursive: true });
copyFileSync(join(input, 'assets', 'enamel.glb'), join(runtime, 'assets', 'enamel.glb'));
const artwork = join('assets', 'art');
mkdirSync(join(scratch, artwork), { recursive: true });
copyFileSync(join(root, 'game', artwork, 'nooken-coast.png'), join(scratch, artwork, 'nooken-coast.png'));
const shaders = join('assets', 'shaders');
mkdirSync(join(scratch, shaders), { recursive: true });
copyFileSync(join(root, 'game', shaders, 'paint_material.gd'), join(scratch, shaders, 'paint_material.gd'));
for (const name of ['scenery_lighting', 'material_effects', 'paint_noise', 'brushwork']) {
  const include = join(shaders, name + '.gdshaderinc');
  copyFileSync(join(root, 'game', include), join(scratch, include));
}
mkdirSync(join(scratch, 'world', 'scenery'), { recursive: true });
const strokes = join('world', 'scenery', 'strokes.res');
copyFileSync(join(root, 'game', strokes), join(scratch, strokes));
copyFileSync(new URL('verify.gd', import.meta.url), join(scratch, 'verify.gd'));

if (render) {
  copyFileSync(new URL('verify_displays.gd', import.meta.url), join(scratch,'verify_displays.gd'));
  copyFileSync(join(root,'game',shaders,'surface.gdshader'),join(scratch,'surface.gdshader'));
}

function run(mode, ...args) {
  const options = mode === 'gpu'
    ? ['--position','5100,100','--resolution','960x600','--quit-after','300']
    : ['--headless'];
  const result = spawnSync(godot, [...options, '--path', scratch, ...args],
    { windowsHide: true, stdio: 'inherit' });
  if (result.error) throw result.error;
  if (result.status !== 0) process.exit(result.status ?? 1);
}

run('cli', '--import', '--quiet');
run('cli', '--script', 'res://verify.gd', '--', join(root, 'platform', 'bridge', 'catalog.json'));
if (render) run('gpu', '--script', 'res://verify_displays.gd');
