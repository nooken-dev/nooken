/** Build the self-contained icon gallery from the same source assets the game uses. */
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { apps } from './apps.mjs';

const root = new URL('../../', import.meta.url);
const output = new URL('target/badges/', root);
const ink = readFileSync(new URL('game/ui/ink.gd', root), 'utf8');
const widths = JSON.parse(ink.match(/const STROKE_WIDTHS := (\{[^}]+\})/)[1]);
const defaultWidth = Number(ink.match(/const DEFAULT_STROKE := (\d+\.?\d*)/)[1]);
const groups = new Map();
let current;
for (const line of ink.slice(ink.indexOf('const STROKES'), ink.indexOf('const STROKE_WIDTHS')).split('\n')) {
  const heading = line.match(/^    # (.+)/);
  if (heading) {
    current = [];
    groups.set(heading[1], current);
  }
  const glyph = line.match(/^    "([a-z0-9_]+)": "([^"]+)",/);
  if (glyph) current.push(glyph.slice(1));
}

const labels = {
  game: 'Puffin Bay', all_apps: 'All apps', phone: 'Island phone', work: 'Work corners',
  agent: 'Pip', desktop_browser: 'Web on PC', editor: 'Text editor', bag: 'Pockets',
  style: 'Shirt', find: 'Find', radio: 'Cove Radio', travel: 'Travel', board: 'Pinboard',
  keypad: 'Tidepool Sheets', drawer: 'Project drawer', more: 'More actions', pip: 'Picture in picture',
  previous10: 'Back 10 s', next10: 'Ahead 10 s', window_maximize: 'Maximize',
  window_restore: 'Restore window', full: 'Full screen', collapse: 'Exit full screen',
  minus: 'Minus / minimize', note: 'Music note', mirror_x: 'Mirror horizontally',
  mirror_y: 'Mirror vertically', mic: 'Microphone', wifi: 'Wi-Fi', launch: 'Open externally',
};
const title = key => labels[key] ?? key.replaceAll('_', ' ').replace(/^./, first => first.toUpperCase());

function badge(key) {
  return readFileSync(new URL(`game/assets/badges/${key}.svg`, root), 'utf8')
    .replace('<svg ', '<svg aria-hidden="true" ')
    .replace(/id="([a-z_]+)"/g, `id="${key}-$1"`)
    .replace(/url\(#([a-z_]+)\)/g, `url(#${key}-$1)`);
}

function glyph(key, path) {
  const fill = key === 'play' ? 'currentColor' : 'none';
  return `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="${path}" fill="${fill}"
    stroke="currentColor" stroke-width="${widths[key] ?? defaultWidth}" stroke-linecap="round" stroke-linejoin="round"/></svg>`;
}

function item(key, drawing) {
  return `<li>${drawing}<span>${title(key)}</span></li>`;
}

function color(name) {
  const palette = readFileSync(new URL('game/config.d/ui-colors.toml', root), 'utf8');
  return palette.match(new RegExp(`^${name} = "(#[0-9a-f]+)"`, 'mi'))[1];
}

const badges = ['game', ...Object.keys(apps)];
const controls = [...groups.values()].reduce((count, group) => count + group.length, 0);
const sections = [...groups].map(([heading, icons]) => `<section>
  <h3>${heading}</h3><ul class="glyphs">${icons.map(([key, drawing]) => item(key, glyph(key, drawing))).join('')}</ul>
</section>`).join('\n');

const html = `<!doctype html>
<html lang="en">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Puffin Bay icons</title>
<style>
  :root {
    color-scheme: light dark;
    --game-light: ${color('dialog_surface')};
    --game-light-ink: ${color('primary_ink_on_light')};
    --game-dark: ${color('dialog_surface_dark')};
    --game-dark-ink: ${color('primary_text_on_dark')};
  }
  * { box-sizing: border-box; }
  body { margin: 0; color: var(--foreground, CanvasText); font: 14px/1.35 var(--font-sans, system-ui, sans-serif); }
  main { --sample: var(--game-light); --mark: var(--game-light-ink); }
  @media (prefers-color-scheme: dark) {
    main { --sample: var(--game-dark); --mark: var(--game-dark-ink); }
  }
  main:has(#light:checked) { --sample: var(--game-light); --mark: var(--game-light-ink); }
  main:has(#dark:checked) { --sample: var(--game-dark); --mark: var(--game-dark-ink); }
  header { display: flex; flex-wrap: wrap; gap: 10px 14px; justify-content: space-between; align-items: center; margin: 0 0 18px; }
  h1, h2, h3, p { margin: 0; }
  h1 { font-size: clamp(20px, 4.5vw, 28px); letter-spacing: -.035em; }
  h2 { font-size: 16px; font-weight: 700; margin: 12px 0 7px; }
  h3 { font-size: 13px; font-weight: 650; margin: 12px 0 5px; }
  .summary { color: var(--muted-foreground, GrayText); font-size: 12px; margin-top: 2px; }
  .preferences { display: flex; flex-wrap: wrap; gap: 5px; }
  .appearance { display: flex; gap: 2px; padding: 2px; border: 1px solid var(--border, GrayText); border-radius: 9px; }
  .appearance input { position: absolute; opacity: 0; width: 1px; height: 1px; }
  .appearance label { font-size: 11px; padding: 4px 9px; border-radius: 6px; cursor: pointer; }
  .appearance input:checked + label { background: var(--secondary, ButtonFace); color: var(--secondary-foreground, ButtonText); }
  .appearance input:focus-visible + label { outline: 2px solid var(--ring, Highlight); }
  ul { list-style: none; margin: 0; padding: 5px; display: grid; gap: 2px; border-radius: 10px; background: var(--sample); color: var(--mark); }
  li { min-width: 0; display: flex; flex-direction: column; align-items: center; gap: 3px; text-align: center; }
  li span { font-size: 11px; line-height: 1.16; overflow-wrap: anywhere; }
  .badges { grid-template-columns: repeat(auto-fit, minmax(97px, 1fr)); }
  .badges li { padding: 6px 2px 8px; }
  .badges svg { width: 77px; height: 77px; }
  main:has(#compact-size:checked) .badges svg { width: 28px; height: 28px; }
  main:has(#large-size:checked) .badges svg { width: 31px; height: 31px; }
  .glyphs { grid-template-columns: repeat(auto-fill, minmax(78px, 1fr)); }
  .glyphs li { padding: 4px 2px; }
  .glyphs svg { width: 23px; height: 23px; flex: none; }
  @media (max-width: 430px) {
    li span { font-size: 10px; }
    .badges { grid-template-columns: repeat(auto-fit, minmax(64px, 1fr)); }
    .badges svg { width: 56px; height: 56px; }
    .glyphs { grid-template-columns: repeat(auto-fill, minmax(70px, 1fr)); }
  }
</style></head>
<body><main>
<header>
  <div><h1>Puffin Bay icons</h1><p class="summary">${badges.length} illustrated icons · ${controls} control symbols</p></div>
  <div class="preferences">
    <div class="appearance" role="group" aria-label="Game appearance">
      <input type="radio" name="appearance" id="auto" checked><label for="auto">Auto</label>
      <input type="radio" name="appearance" id="light"><label for="light">Light</label>
      <input type="radio" name="appearance" id="dark"><label for="dark">Dark</label>
    </div>
    <div class="appearance" role="group" aria-label="Badge size">
      <input type="radio" name="badge-size" id="art-size" checked><label for="art-size">Artwork</label>
      <input type="radio" name="badge-size" id="compact-size"><label for="compact-size">28 px</label>
      <input type="radio" name="badge-size" id="large-size"><label for="large-size">31 px</label>
    </div>
  </div>
</header>
<section><h2>Illustrated icons</h2><ul class="badges">${badges.map(key => item(key, badge(key))).join('')}</ul></section>
<section><h2>Controls</h2>${sections}</section>
</main></body></html>
`;

mkdirSync(output, { recursive: true });
const gallery = new URL('gallery.html', output);
writeFileSync(gallery, html);
console.log(`${badges.length} illustrated icons and ${controls} controls in ${fileURLToPath(gallery)}`);
