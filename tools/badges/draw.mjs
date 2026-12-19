import { readFileSync } from 'node:fs';

const config = readFileSync(new URL('../../island/config.d/ui-colors.toml', import.meta.url), 'utf8');
const colors = Object.fromEntries([...config.matchAll(/^native_icon_([a-z_]+) = "(#[a-f0-9]+)"/gm)]
  .map(([, role, color]) => [role, color]));

const materials = {
  brass: ['paper', 'gold', 'amber'],
  oak: ['gold', 'wood_face', 'wood_base'],
  teal: ['aqua', 'lagoon_face', 'lagoon_base'],
  blue: ['sky', 'ocean_face', 'ocean_base'],
  red: ['coral', 'ember_face', 'ember_base'],
  purple: ['lilac', 'plum_face', 'plum_base'],
  leaf: ['gold', 'moss_face', 'moss_base'],
  slate: ['slate_face', 'slate_base', 'ink'],
  cream: ['highlight', 'paper', 'gold'],
};

function paint(property, role) {
  if (role === 'none') return `${property}="none"`;
  if (materials[role]) return `${property}="url(#${role})"`;
  if (!colors[role]) throw new Error(`Missing native icon color ${role}`);
  const name = property === 'stop-color' ? 'stop' : property;
  return `${property}="${colors[role]}" data-${name}-role="${role}"`;
}

function finish(fill, outline, weight) {
  const edge = outline ? ` ${paint('stroke', outline)} stroke-width="${weight}"` : '';
  return paint('fill', fill) + edge;
}

export function rect(x, y, width, height, radius, fill, outline, weight = 2.6) {
  return `<rect x="${x}" y="${y}" width="${width}" height="${height}" rx="${radius}" ${finish(fill, outline, weight)}/>`;
}

export function ellipse(x, y, rx, ry, fill, outline, weight = 2.6) {
  return `<ellipse cx="${x}" cy="${y}" rx="${rx}" ry="${ry}" ${finish(fill, outline, weight)}/>`;
}

export function circle(x, y, radius, fill, outline, weight = 2.6) {
  return ellipse(x, y, radius, radius, fill, outline, weight);
}

export function path(drawing, fill, outline, weight = 2.6) {
  return `<path d="${drawing}" ${finish(fill, outline, weight)}/>`;
}

export function line(drawing, color = 'highlight', width = 3, opacity = 1) {
  return `<path d="${drawing}" fill="none" ${paint('stroke', color)} stroke-width="${width}" stroke-opacity="${opacity}"/>`;
}

export function group(elements, transform, opacity = 1) {
  return `<g transform="${transform}" opacity="${opacity}">\n${elements.join('\n')}\n</g>`;
}

export function spark(x, y, radius, fill = 'highlight') {
  return path(`M${x} ${y-radius}Q${x+1} ${y-1} ${x+radius} ${y}Q${x+1} ${y+1} ${x} ${y+radius}
    Q${x-1} ${y+1} ${x-radius} ${y}Q${x-1} ${y-1} ${x} ${y-radius}Z`, fill);
}

export function decal(contour, art) {
  return [
    group([path(contour, 'ink', 'ink', 7)], 'translate(0 3)', .25),
    path(contour, 'paper', 'paper', 8),
    ...art,
  ];
}

export function svg(art, size = 128) {
  const drawing = art.join('\n  ');
  const ramps = Object.entries(materials)
    .filter(([name]) => drawing.includes(`url(#${name})`))
    .map(([name, stops]) => `<linearGradient id="${name}" x1="8%" y1="0%" x2="73%" y2="100%">
      ${stops.map((role, index) => `<stop offset="${index ? (index === 1 ? '.48' : '1') : '0'}" ${paint('stop-color', role)}/>`).join('\n      ')}
    </linearGradient>`);
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 96 96"
  stroke-linecap="round" stroke-linejoin="round">
  <defs>
    ${ramps.join('\n    ')}
  </defs>
  ${drawing}
</svg>
`;
}
