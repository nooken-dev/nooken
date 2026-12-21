import { circle, ellipse, group, line, path, spark, tile } from './draw.mjs';

export const game = tile('blue', [
  circle(70, 24, 13, 'brass', 'sunlight', 2),
  line('M12 38H28M15 33H23M70 48H85', 'highlight', 4),
  path('M6 61Q20 57 31 63T65 63Q77 60 90 63Q90 85 66 87H30Q10 86 6 61Z', 'sea'),
  ellipse(47, 72, 33, 9, 'brass', 'wood_face', 1.7),
  ellipse(47, 69, 32, 8, 'leaf', 'lagoon_base', 1.7),
  path('M23 44C18 20 34 7 53 10Q72 13 72 34L65 49Q78 71 55 75Q12 78 23 44Z', 'slate', 'ink', 2.5),
  path('M34 57Q48 47 40 39Q34 26 47 21Q60 17 66 30L60 43Q57 46 65 54Q78 75 49 73Q30 71 34 57Z', 'cream'),
  path('M25 42Q40 40 35 54Q30 64 15 63Q21 54 20 49Z', 'slate', 'ink', 2),
  path('M60 29Q79 29 84 42Q75 54 59 46Q62 38 60 29Z', 'red', 'ink', 2.3),
  path('M72 33Q80 36 83 42Q78 47 71 47Q75 40 72 33Z', 'brass'),
  line('M66 32Q68 39 65 46', 'gold', 3),
  ellipse(51, 32, 4.7, 6, 'ink'),
  circle(52.5, 30, 1.9, 'highlight'),
  ellipse(47, 42, 5, 2.5, 'coral'),
  ...[34, 53].map(x => group([path('M0 0Q6 -6 12 0L15 5Q8 8 -2 5Z', 'red', 'wood_base', 1.5)], `translate(${x} 69)`)),
  line('M29 26Q32 18 42 16M10 67L16 68M66 82L75 80', 'highlight', 2.6),
  spark(17, 23, 6), spark(80, 60, 5),
]);
