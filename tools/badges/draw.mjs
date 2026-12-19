import { readFileSync } from 'node:fs';

const config = readFileSync(new URL('../../island/config.d/ui-colors.toml', import.meta.url), 'utf8');
const colors = Object.fromEntries([...config.matchAll(/^native_icon_([a-z_]+) = "(#[a-f0-9]+)"/gm)]
  .map(([, role, color]) => [role, color]));

function paint(property, role) {
  if (role === 'none') return `${property}="none"`;
  if (!colors[role]) throw new Error(`Missing native icon color ${role}`);
  const name = property === 'stop-color' ? 'stop' : property;
  return `${property}="${colors[role]}" data-${name}-role="${role}"`;
}

export function rect(x, y, width, height, radius, fill) {
  return `<rect x="${x}" y="${y}" width="${width}" height="${height}" rx="${radius}" ${paint('fill', fill)}/>`;
}

export function circle(x, y, radius, fill) {
  return `<circle cx="${x}" cy="${y}" r="${radius}" ${paint('fill', fill)}/>`;
}

export function path(drawing, fill) {
  return `<path d="${drawing}" ${paint('fill', fill)}/>`;
}

export function line(drawing, color = 'paper', width = 4) {
  return `<path d="${drawing}" fill="none" ${paint('stroke', color)} stroke-width="${width}"/>`;
}

export function group(elements, transform) {
  return `<g transform="${transform}">\n${elements.join('\n')}\n</g>`;
}

export function svg(tone, art, size = 128) {
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 96 96"
  stroke-linecap="round" stroke-linejoin="round">
  <defs>
    <linearGradient id="face" x1="8%" x2="86%" y1="0%" y2="100%">
      <stop ${paint('stop-color', tone + '_face')}/>
      <stop offset="1" ${paint('stop-color', tone + '_base')}/>
    </linearGradient>
  </defs>
  <rect x="3" y="3" width="90" height="90" rx="23" fill="url(#face)"/>
  <rect x="5.5" y="5.5" width="85" height="85" rx="20.5" fill="none"
    ${paint('stroke', 'paper')} stroke-opacity=".19"/>
  ${art.join('\n  ')}
</svg>
`;
}
