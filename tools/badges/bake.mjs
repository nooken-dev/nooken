/** Regenerate the first-party Puffin Bay app artwork with plain Node.js. */
import { mkdirSync, writeFileSync } from 'node:fs';
import { svg } from './draw.mjs';
import { apps } from './apps.mjs';
import { game } from './emblem.mjs';

const output = new URL('../../island/badges/', import.meta.url);
mkdirSync(output, { recursive: true });
for (const [name, [tone, art]] of Object.entries(apps)) {
  writeFileSync(new URL(name + '.svg', output), svg(tone, art));
}
writeFileSync(new URL('game.svg', output), svg(...game, 256));
