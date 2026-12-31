/** Exercise only the add-on in a disposable project with no native bridge. */
import { copyFileSync, mkdirSync, readdirSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';

const root = fileURLToPath(new URL('../../', import.meta.url));
const scratch = join(root, 'target', 'workshop');
const gpu = process.argv.includes('--render');
const engine = process.argv.slice(2).find(arg => !arg.startsWith('--')) ?? process.env.GODOT ??
  (process.platform === 'win32'
    ? join(process.env.LOCALAPPDATA, 'GameOSTools', 'Godot_v4.8-stable_win64_console.exe')
    : 'godot');

function stage(source, target) {
  mkdirSync(dirname(join(scratch, target)), { recursive: true });
  copyFileSync(join(root, source), join(scratch, target));
}
for (const group of ['features/workshop', 'features/workshop/meshes']) {
  for (const item of readdirSync(join(root, 'game', group))) {
    if (/\.(glb|gd|gdshader)$/.test(item)) stage(join('game', group, item), join(group, item));
  }
}
for (const file of ['features/objects/kit.gd', 'features/objects/glaze.gdshader', 'features/objects/postcard.gdshader',
  'assets/art/nooken-coast.png', 'assets/shaders/surface.gdshader', 'assets/shaders/scenery_lighting.gdshaderinc',
  'assets/shaders/material_effects.gdshaderinc', 'assets/shaders/paint_noise.gdshaderinc', 'assets/shaders/paint_material.gd',
  'assets/shaders/brushwork.gdshaderinc', 'world/scenery/strokes.res']) {
  stage(join('game', file), file);
}
stage('scripts/workshop/verify.gd', 'verify.gd');
stage('scripts/workshop/catalog.json', 'catalog.json');
const project = join(scratch, 'project.godot');
writeFileSync(project, 'config_version=5\n[shader_globals]\nnooken_bloom_emission={"type": "float", "value": 0.0}\n');

function run(...args) {
  const result = spawnSync(engine, ['--path', scratch, ...args], { windowsHide: true, stdio: 'inherit', timeout: 90000 });
  if (result.error) throw result.error;
  if (result.status !== 0) process.exit(result.status ?? 1);
}
run('--headless', '--import', '--quiet');
run(...(gpu ? ['--position', '5100,100', '--resolution', '960x600'] : ['--headless']),
  '--script', 'res://verify.gd');

