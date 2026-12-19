import { circle, decal, ellipse, group, line, path, spark } from './draw.mjs';

export const game = [group(decal('M14 64Q12 52 22 42Q22 27 32 17Q43 8 55 11Q69 14 73 27L84 35Q89 40 84 46L75 54L78 62Q88 65 88 74Q87 83 74 85Q48 94 20 85Q9 81 9 73Z', [
  path('M12 64Q25 57 44 60Q57 55 77 62Q87 66 88 73Q87 84 68 86Q46 94 22 85Q9 82 9 74Q9 67 12 64Z', 'blue', 'ink', 2.8),
  path('M20 70Q28 61 42 64Q52 59 69 65L78 73Q59 83 26 79Z', 'leaf', 'moss_base', 2),
  path('M24 45Q22 30 31 20Q41 9 55 11Q70 14 74 26Q78 40 68 49Q73 59 69 69Q65 78 49 80Q28 81 22 65Q18 55 24 45Z', 'slate', 'ink', 3),
  path('M39 54Q45 50 44 40Q41 32 47 25Q54 18 62 22Q69 25 69 32Q71 39 65 47Q71 53 68 62Q67 74 51 76Q40 76 33 68Z', 'cream', 'wood_base', 1.5),
  path('M28 45Q37 44 41 48Q43 58 32 67Q27 70 23 64Q20 54 28 45Z', 'slate', 'ink', 2),
  path('M64 29Q77 29 85 39Q84 45 73 49Q67 51 62 46Q67 39 64 29Z', 'red', 'ink', 2.6),
  path('M73 32Q80 34 85 39Q80 45 75 46Q78 40 73 32Z', 'brass'),
  line('M69 33Q71 39 68 44', 'gold', 2.5),
  ellipse(57, 30.5, 3.5, 4.4, 'ink'),
  circle(57.9, 29.3, 1.25, 'highlight'),
  path('M38 75Q40 71 45 73L49 79Q42 85 35 80Z', 'brass', 'wood_base', 1.8),
  path('M54 74Q58 70 63 73L67 79Q58 84 52 80Z', 'brass', 'wood_base', 1.8),
  line('M30 29Q34 20 43 18M15 74Q20 77 25 75M70 79Q76 77 81 77', 'highlight', 2.5, .87),
  spark(78, 58, 4.5, 'paper'),
]), 'translate(0 -2)')];
