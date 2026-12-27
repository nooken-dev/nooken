/** Regenerate the illustrated app badges. The game badge uses the Nooked logo artwork. */
import { mkdirSync, writeFileSync } from 'node:fs';
import { svg } from './draw.mjs';
import { apps } from './apps.mjs';

const output = new URL('../../game/assets/badges/', import.meta.url);
mkdirSync(output, { recursive: true });
for (const [name, art] of Object.entries(apps)) {
  writeFileSync(new URL(name + '.svg', output), svg(art));
}
