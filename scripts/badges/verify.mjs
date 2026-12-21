/** Test the icon set independently from the main game and its imports. */
import { copyFileSync, existsSync, mkdirSync, readdirSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { apps } from './apps.mjs';

const root = fileURLToPath(new URL('../../',import.meta.url));
const scratch = join(root, 'target', 'badges');
const input = join(root, 'game', 'assets', 'badges');
const godot = process.argv[2] ?? process.env.GODOT ?? (process.platform === 'win32'
  ? join(process.env.LOCALAPPDATA, 'GameOSTools', 'Godot_v4.8-stable_win64_console.exe')
  : 'godot');

mkdirSync(join(scratch, 'assets', 'badges'), { recursive: true });
const settings = join(scratch, 'project.godot');
if (!existsSync(settings)) writeFileSync(settings, 'config_version=5\n');
for (const item of readdirSync(input)) {
  if (item.endsWith('.svg')) copyFileSync(join(input,item),join(scratch,'assets','badges',item));
}
copyFileSync(new URL('verify.gd',import.meta.url),join(scratch,'verify.gd'));
const badges = ['game', ...Object.keys(apps)];
for(const args of [['--import'], ['--script', 'res://verify.gd', '--', ...badges]]) {
  const result = spawnSync(godot, ['--headless', '--path', scratch, ...args],
    { windowsHide: true, stdio: 'inherit' });
  if (result.error) throw result.error;
  if (result.status !== 0) process.exit(result.status ?? 1);
}

