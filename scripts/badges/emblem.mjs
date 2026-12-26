import { line, path, rect } from './draw.mjs';

// The Landside gateway, using the same palette roles as the other app badges.
export const game = [
  // Two stepped platforms under the threshold.
  path('M5 70L30 59L50 69V80L30 91L5 80Z', 'moss_base', 'ink', 2),
  path('M48 63L72 53L91 62V74L72 87L48 76Z', 'ocean_edge', 'ink', 2),
  path('M3 67L28 55L53 67V75L30 87L3 75Z', 'moss_base', 'ink', 1.6),
  path('M3 67L28 55L53 67L30 79Z', 'leaf'),
  path('M47 61L69 50L93 61V69L72 81L47 69Z', 'ocean_base', 'ink', 1.6),
  path('M47 61L69 50L93 61L72 73Z', 'blue'),
  // Faceted lintel, amber edge and illuminated opening.
  path('M17 41L29 24L62 6L75 9V59L70 62L60 58L41 68L29 74L17 69Z', 'slate', 'ink', 2),
  path('M17 41L29 24L62 6L75 9Z', 'steel'),
  path('M17 41L29 24L47 15Z', 'brass'),
  path('M33 32L75 9V59L70 62L60 58L41 68L29 74V54L33 51Z', 'ink'),
  line('M24 69V51L33 44', 'slate_base', 3),
  path('M41 67V39L62 25L67 29V61L61 58Z', 'glass'),
  path('M61 58V25L67 29V61Z', 'teal'),
  line('M41 67V39L61 25V58', 'aqua', 3.2),
  path('M41 67L61 57L73 63L53 73Z', 'sky'),
  rect(52, 39, 3, 5, .4, 'aqua'),
  rect(48, 46, 3, 5, .4, 'ocean_face'),
  rect(52, 52, 3, 4, .4, 'aqua'),
];
