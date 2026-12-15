/** Exercise only the add-on in a disposable project with no native bridge. */
import { copyFileSync, existsSync, mkdirSync, readdirSync, writeFileSync } from 'node:fs';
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
for (const group of ['workshop', 'workshop/meshes']) {
  for (const item of readdirSync(join(root, 'island', group))) {
    if (/\.(glb|gd|gdshader)$/.test(item)) stage(join('island', group, item), join(group, item));
  }
}
for (const file of ['objects/kit.gd', 'objects/glaze.gdshader', 'objects/postcard.gdshader', 'shaders/surface.gdshader']) {
  stage(join('island', file), file);
}
stage('tools/workshop/verify.gd', 'verify.gd');
stage('tools/workshop/catalog.json', 'catalog.json');
const project = join(scratch, 'project.godot');
if (!existsSync(project)) writeFileSync(project, 'config_version=5\n');

function run(...args) {
  const result = spawnSync(engine, ['--path', scratch, ...args], { windowsHide: true, stdio: 'inherit', timeout: 90000 });
  if (result.error) throw result.error;
  if (result.status !== 0) process.exit(result.status ?? 1);
}
run('--headless', '--import', '--quiet');
run(...(gpu ? ['--position', '5100,100', '--resolution', '960x600'] : ['--headless']),
  '--script', 'res://verify.gd');

