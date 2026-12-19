import { circle, line, path } from './draw.mjs';

export const game = ['lagoon', [
  path('M16 70Q30 66 44 70T80 70V77Q64 82 46 77T17 77Z', 'lagoon_base'),
  path('M24 68C23 51 24 37 35 27C43 19 60 19 67 29C71 34 71 41 66 46L62 51C59 60 62 68 68 74C47 81 27 76 24 68Z', 'ink'),
  path('M33 68C34 58 37 53 44 47C49 43 46 36 51 31C55 27 62 29 65 34C68 41 62 47 59 52C55 58 56 68 61 74C50 77 40 75 33 68Z', 'paper'),
  path('M62 36Q72 36 80 45Q72 52 60 49Q66 43 62 36Z', 'coral'),
  path('M68 39Q75 41 80 45Q74 46 67 46Q70 42 68 39Z', 'gold'),
  circle(57.5, 36.5, 2.6, 'ink'),
  line('M17 75Q25 72 34 75T51 75T68 75T79 74', 'aqua', 3),
]];
