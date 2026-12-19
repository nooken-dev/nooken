import { readFileSync } from 'node:fs';

const config = readFileSync(new URL('../../island/config.d/ui-colors.toml', import.meta.url), 'utf8');
const colors = Object.fromEntries([...config.matchAll(/^native_icon_([a-z_]+) = "(#[a-f0-9]+)"/gm)]
  .map(([, role, color]) => [role, color]));

const materials = {
  brass: ['sunlight', 'gold', 'amber'],
  oak: ['gold', 'wood_face', 'wood_base'],
  teal: ['aqua', 'lagoon_face', 'lagoon_base'],
  sea: ['lagoon_edge', 'lagoon_base', 'lagoon_face'],
  blue: ['sky', 'ocean_face', 'ocean_base'],
  red: ['coral', 'ember_face', 'ember_base'],
  pink: ['rose_light', 'rose_face', 'rose_base'],
  purple: ['lilac', 'plum_face', 'plum_base'],
  leaf: ['sunlight', 'moss_face', 'moss_base'],
  slate: ['slate_face', 'slate_base', 'ink'],
  glass: ['ocean_base', 'slate_base', 'ink'],
  steel: ['highlight', 'sky', 'slate_face'],
  cream: ['highlight', 'paper', 'coral'],
  peach: ['paper', 'coral', 'ember_face'],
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

// Lower lip, face, inset rim and broad reflection are shared across the set.
const edges = {
  brass: 'wood_face', teal: 'lagoon_edge', blue: 'ocean_edge', red: 'ember_base',
  purple: 'plum_base', leaf: 'lagoon_base', pink: 'ember_base', peach: 'ember_base',
};

export function tile(face, art, scale = 1) {
  const edge = edges[face];
  return [
    rect(2, 4, 92, 90, 27, edge),
    rect(2, 1.7, 92, 88, 27, face),
    group([rect(4.2, 4, 87.6, 83, 24, 'none', 'highlight', 1.6)], 'translate(0 0)', .48),
    group([path('M5 31Q5 5 31 5H64Q81 5 87 19Q53 16 7 51Z', 'highlight')], 'translate(0 0)', .16),
    line('M10 21Q16 8 31 8M36 8H40', 'highlight', 3, .84),
    line('M72 85Q81 83 86 75', 'paper', 2, .55),
    group([ellipse(49, 77, 29, 6, edge), ellipse(49, 77, 21, 4, edge)], 'translate(0 1)', .25),
    group(art, `translate(48 46) scale(${scale}) translate(-48 -48)`),
  ];
}

export function svg(art, size = 128) {
  const drawing = art.join('\n  ');
  const ramps = Object.entries(materials)
    .filter(([name]) => drawing.includes(`url(#${name})`))
    .map(([name, stops]) => `<linearGradient id="${name}" x1="22%" y1="0%" x2="63%" y2="100%">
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
