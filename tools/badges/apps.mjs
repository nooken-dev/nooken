import {tile,p,l,c,e,r,rot,move,g,grad,spark,sprout,floorShadow} from './draw.mjs';

const white = '#fff8db';
const warm = '#fce7b2';
const cocoa = '#753c36';
const plum = '#403452';
const ocean = '#15566a';
const tea = '#1d7672';
const caramel = '#b35730';
const milk = '#fffdf0';
const gold = '#ffbd45';

function phone() {
  const receiver = 'M50 43Q52 40 55 43L60 50Q61 53 58 55L55 57Q58 65 66 68L70 64Q72 62 75 64L81 69Q83 71 81 74Q77 80 70 79C59 77 46 65 45 54Q44 48 50 43Z';
  return tile('butter') + floorShadow(62,102,29) +
    rot(-14,64,63,
      r(32,20,61,90,14,'#8b4a2d',null,1,.27) +
      r(30,38,5,11,2.5,ocean) + r(30,53,5,9,2.5,ocean) +
      r(92,44,5,14,2.5,ocean) +
      r(33,16,61,90,14,'#267582',ocean,2.5) +
      r(34,14,60,89,14,grad('#adffe1','#5ee4b5','#2eb7a5'),ocean,2.3) +
      r(37,17,54,82,11,null,'#caffdc',1.7,.74) +
      r(40,24,48,65,7,grad('#163d59','#197784','#22a393'),ocean,1.7) +
      p('M42 39Q43 26 49 26H78L42 62Z','#b0f5e1',null,1,.13) +
      r(54,22,19,5,2.5,ocean) + r(59,23,8,1.8,1,plum) +
      move(0,2,p(receiver,'#16546a')) + p(receiver,milk) +
      c(64,95,4.2,white,tea,1.2)
    ) +
    spark(98,29,10,milk) + spark(106,44,4.6,white) + spark(24,75,6.6,white);
}

function work() {
  const pencil = rot(22,87,46,
    r(80,11,14,65,4,'#ffc846',cocoa,2.2) +
    r(80,11,14,13,4,'#fb8069',cocoa,2) + r(79.5,20,15,7,1.7,white,cocoa,1.6) +
    l('M84 29V60','#ffe697',3));
  const satchel =
    p('M47 42V35Q47 24 57 24H71Q82 24 82 35V42',null,cocoa,9) +
    p('M47 42V35Q47 24 57 24H71Q82 24 82 35V42',null,'#ca7642',4.3) +
    l('M53 27Q60 25 69 26','#f6b464',2) +
    r(19,40,91,62,13,'#81382f',cocoa,2.5) +
    r(21,43,85,55,10,grad('#ad4d2c','#d37738'),cocoa,2.4) +
    r(27,60,73,32,7,null,'#f3a75e',1.7) +
    r(26,78,13,13,5,caramel) + r(87,78,13,13,5,caramel) +
    p('M19 47Q19 37 29 37H99Q110 37 110 48V59Q110 67 99 70L69 76Q64 77 57 76L29 69Q19 67 19 58Z',
      grad('#f3a753','#d67c35','#c05c2e'),cocoa,2.7) +
    l('M24 49Q24 42 30 42H98Q104 42 105 48','#ffcc74',2.6) +
    l('M24 59Q24 63 32 64L55 69M73 69L96 64Q104 63 104 59','#ffd58d',1.9) +
    r(54,59,21,28,6,caramel,cocoa,2.2) +
    r(53,67,23,16,4,grad('#ffe991','#f1ab43'),cocoa,2.1) +
    c(64,73,2.6,cocoa) + l('M64 74V78',cocoa,2.6) +
    c(32,52,2.9,warm,caramel,1) + c(96,52,2.9,warm,caramel,1);
  return tile('lagoon') + floorShadow() + pencil + rot(-6,64,64,satchel) +
    spark(22,29,6.4) + spark(108,78,5.3);
}

function browser() {
  return tile('sky') + floorShadow() +
    c(62,64,43,'#358bad',ocean,2.7) +
    c(62,60,43,grad('#55dfeb','#35b8dd','#3376c7'),ocean,2.3) +
    e(62,60,20,42,null,'#bdeffa',1.8,.75) +
    l('M23 44Q62 57 100 44M21 70Q62 84 103 70','#cdf8ff',1.8,.72) +
    p('M23 48Q26 31 47 23L51 28L47 36L54 42L46 51L39 49L37 57L43 62L54 61L63 71L59 81L49 88L47 94Q42 92 42 86L41 75L34 69L35 63L29 59Z',
      grad('#d4f686','#74c564'),tea,1.4) +
    p('M75 22Q91 27 96 39L89 49L80 46L75 55L67 52L63 43L70 37L68 30Z',
      grad('#ddf58b','#8dd560'),tea,1.5) +
    p('M83 62L97 59L100 65L94 78L83 82L77 75Z','#91d269',tea,1.5) +
    c(62,60,40,null,'#dafff0',2,.32) +
    l('M31 36Q39 24 55 22','#efffdd',3,.85) +
    rot(39,63,61,
      p('M63 13L78 60L63 110L47 61Z','#4e3f62',null,1,.29) +
      p('M63 9L77 60L63 108L49 60Z',white,plum,2.7) +
      p('M63 14L75 60H51Z','#fb6755') +
      p('M63 14L75 60H63Z','#d44744') +
      p('M63 103L51 61H63Z','#c8e0da') +
      c(63,60,8.4,'#ffdd79',plum,2) + c(63,60,3.2,white)
    ) + spark(27,24,7) + spark(100,88,8);
}

function agent() {
  const cloud = 'M29 88C9 82 9 53 30 48C29 31 44 20 58 23C68 11 93 18 95 42C116 43 121 75 104 86Q93 94 80 89Q66 101 50 91Q40 95 29 88Z';
  return tile('lilac') + floorShadow(62,99,32,6) +
    move(0,4,p(cloud,'#a9a7d5',plum,2.7)) +
    p(cloud,grad('#fffef5','#fffceb','#e9e6fb'),plum,2.5) +
    l('M18 64Q19 50 34 50Q34 29 53 27','#ffffff',4) +
    e(35,72,7.5,4.2,'#ffa5a3') + e(90,72,7.5,4.2,'#ffa5a3') +
    e(44,62,5.1,7.1,plum) + e(81,62,5.1,7.1,plum) +
    c(45,59,1.65,milk) + c(82,59,1.65,milk) +
    l('M55 70C58 78 67 78 71 70',plum,3.5) +
    spark(91,33,19,'#ffc947','#a75535',1.42) + spark(90,29,7,'#fff1ae') +
    spark(29,34,9,white) + spark(105,79,7,'#ffdb75') + c(24,22,2.5,white);
}

function editor() {
  return tile('meadow') + floorShadow(64,100,39,6) +
    rot(-4,64,61,
      r(16,30,96,73,14,'#956746',plum,2.7) +
      r(16,24,96,74,14,grad(milk,'#fff4cf','#efd7ae'),plum,2.4) +
      r(22,30,84,61,9,grad('#4d5077','#242b4d'),plum,2) +
      p('M23 43V38Q23 31 30 31H98Q105 31 105 38V43Z','#66658e') +
      c(32,37,3.1,'#fc8d78') + c(42,37,3.1,'#ffdb6b') + c(52,37,3.1,'#7ce1b1') +
      l('M37 54L52 66L37 78','#8bf3c0',6.7) +
      l('M60 78H81',white,6.4) +
      p('M24 44H65L24 75Z','#ece7ff',null,1,.067)
    ) +
    spark(102,29,10,'#ffdd77',cocoa,1.75) + spark(113,41,5.2,milk);
}

function bag() {
  return tile('peach') + floorShadow() +
    l('M52 34V26Q52 16 62 16H66Q76 16 76 26V34',ocean,9.3) +
    l('M52 32V26Q52 16 62 16H66Q76 16 76 26V32','#4ac9ae',4.5) +
    r(17,60,94,38,11,grad('#6fcdb1','#319991'),ocean,2.8) +
    r(17,60,94,11,5,white,ocean,2.1) +
    p('M28 90L29 51Q29 25 52 24H76Q99 25 99 51L100 90Q100 105 86 105H42Q28 105 28 90Z',
      grad('#78dfb6','#2cb6a6','#238e8b'),ocean,3) +
    r(32,79,64,23,10,tea) +
    r(37,65,54,33,9,grad('#83e2b8','#50c7a7'),ocean,2.3) +
    l('M40 77H88',tea,2.2) + l('M70 77V84',warm,3.7) +
    p('M26 45Q27 24 51 23H77Q101 24 102 45L99 53Q64 69 29 53Z',
      grad('#ffec92','#f9bc48'),cocoa,2.8) +
    l('M32 42Q34 30 51 29H76Q89 29 94 38','#fff3b5',3.6) +
    r(38,48,10,20,4,caramel,cocoa,1.8) + r(80,48,10,20,4,caramel,cocoa,1.8) +
    r(37,55,12,8,2.5,warm,cocoa,1.4) + r(79,55,12,8,2.5,warm,cocoa,1.4) +
    c(64,45,10,white,caramel,1.7) + sprout(64,45,8.4,tea);
}

function camera() {
  return tile('lagoon') + floorShadow() +
    rot(6,64,65,
      r(25,28,18,14,4,'#e66c4b',cocoa,2.4) + r(27,27,14,5,2.5,'#ffb169') +
      p('M42 42L49 28Q51 23 57 23H72Q78 23 80 28L86 42Z',warm,cocoa,2.6) +
      r(55,28,18,9,3,ocean) + r(59,30,10,3,1.5,'#7ddcd3') +
      r(15,42,98,60,13,'#b74f42',cocoa,2.6) +
      r(15,37,98,60,12,grad('#ffb880','#ff916d','#f27661'),cocoa,2.5) +
      r(16,38,96,24,10,grad(milk,'#f6dfb9')) +
      p('M16 50H112V61H16Z','#f6dfb9') +
      l('M17 61H111','#ac5848',1.8) +
      r(90,44,15,9,3,gold,caramel,1.6) + c(27,49,4.3,'#e46b54',cocoa,1.3) +
      c(64,70,29,'#b65b48') +
      c(64,66,29,grad(white,'#f2ce96'),cocoa,2.6) +
      c(64,66,23,ocean,plum,2.4) +
      c(64,66,17,grad('#5edbd3','#196693','#273856'),plum,1.9) +
      c(58,59,5.3,milk) + c(70,71,3.5,'#7dc5ed') +
      l('M51 79Q61 87 73 82','#75ccde',2.1,.72)
    ) +
    spark(103,26,10.3,milk) + spark(113,14,4.4);
}

const first = {phone, work, browser, agent, editor, bag, camera};



function build() {
  let ticks = '';
  for (let i=0; i<12; i++) {
    const y = 23 + i * 6.85;
    ticks += l('M54 '+y+'H'+(i%3===0?64:60),cocoa,2.3);
  }
  const rule =
    r(52,16,24,94,4,'#ce7836',cocoa,2.8) +
    r(52,14,24,92,4,grad('#ffd672','#ffbf41'),cocoa,2.1) +
    l('M72 19V98','#ffe99a',2.7) + ticks + c(68,98,2.6,caramel);
  const hammer =
    p('M55 39H73L74 103Q74 111 64 111Q54 111 54 103Z',grad('#f6b25d','#db7c3d'),cocoa,2.7) +
    l('M60 46V101','#ffd38e',3.2) +
    r(54,77,20,30,6,'#e57249',cocoa,2.1) +
    l('M58 88H70M58 95H70','#aa4039',2.3) +
    p('M33 21H50L52 25H74Q89 26 97 43Q82 36 74 43L69 48H54L49 42H33Z',
      grad('#e2ece8','#94b7c0','#557e9b'),plum,2.8) +
    r(30,17,17,29,4,grad('#d7ebdf','#82a8b9'),plum,2.8) +
    l('M35 21V40M55 30H73','#fff4dc',3) +
    e(63,36,4,4,'#526e85');
  return tile('sky') + floorShadow(65,101,37,6) +
    rot(-42,64,64,rule) + rot(41,64,65,hammer) +
    spark(26,46,8,white) + spark(98,71,6.5,milk);
}

function devices() {
  let cables = '';
  for (let i=0; i<3; i++) {
    const x = 40 + 19*i;
    const wire = 'M'+x+' 42 Q'+(x-5)+' 14 '+(x+6)+' 14 Q'+(x+15)+' 14 '+(x+15)+' 37';
    cables += l(wire,plum,5.2) + l(wire,['#ff9363','#ffe66f','#77f1cb'][i],2.3);
  }
  return tile('lilac') + floorShadow() + cables +
    r(21,51,86,24,6,'#fc8e62',plum,2.5) +
    r(21,78,86,18,5,'#ffd462',plum,2.5) +
    r(26,33,76,74,10,'#b38fa4',plum,2.6) +
    r(26,30,76,73,9,grad(milk,'#ebdec9'),plum,2.5) +
    r(33,47,62,49,5,'#4b6279',plum,2.5) +
    p('M35 53Q35 49 39 49H87L37 83H35Z','#b4e6da',null,1,.135) +
    r(34,36,14,6,2.9,'#ff9964',cocoa,1.4) +
    r(72,34,20,10,2.5,ocean,plum,1.7) +
    l('M77 39H87','#83ebca',2.3) +
    r(38,85,52,5,2.5,warm) +
    p('M64 62L80 69L80 82L64 90L48 82V69Z','#f19d3b',plum,2.2) +
    p('M49 69L64 62L79 69L64 76Z','#ffe47d') +
    p('M64 76V89L79 82V69Z','#df6d3f') +
    l('M49 69L64 76L79 69M64 76V88',cocoa,1.55) +
    r(53,47,22,11,3,'#afc9cc',plum,2) +
    p('M58 57H70L66 63H62Z',gold,plum,1.7) +
    spark(83,59,6.5) + spark(19,29,5);
}

function find() {
  return tile('butter') + floorShadow(66,102,36,5.6) +
    rot(-44,54,53,
      r(48,79,13,22,3,'#a1c5ca',plum,2) +
      r(42,92,24,33,9,'#de6353',cocoa,2.7) +
      r(42,89,24,33,9,grad('#ffac73','#ef6a51'),cocoa,2.3) +
      r(41,88,26,8,3.2,'#ffde87',cocoa,2.2) +
      l('M48 101V114','#ffbf91',3.6)
    ) +
    c(53,57,36,tea,plum,2.6) +
    c(53,53,36,grad('#83eee1','#43bfae','#2b9196'),plum,2.8) +
    c(53,53,28,grad('#c7f4ec','#68d5ec','#53a7d6'),ocean,2.6) +
    l('M31 53Q32 34 50 32',milk,5.4) +
    l('M57 75Q70 71 74 61','#c2f7e8',3.7) + c(39,63,3.5,milk) +
    spark(61,47,9,white) +
    spark(94,24,11,milk) + spark(104,36,5.4,milk);
}

function album() {
  const rear = r(23,22,71,74,7,'#eece9f',cocoa,2.3) +
    r(29,28,59,53,3,grad('#f7be69','#f08062')) +
    c(44,39,8,white);
  const front =
    r(32,28,73,75,7,'#c49483',cocoa,2.5) +
    r(32,24,73,76,6,milk,cocoa,2.2) +
    r(38,31,61,54,3,grad('#59c6e7','#acf0e3'),ocean,1.55) +
    c(80,46,10,'#ffe376') +
    p('M39 64Q51 41 72 65L83 75H39Z','#4c9a8d') +
    p('M39 70Q47 66 60 69Q74 54 98 56V83H39Z','#8bcb61') +
    p('M39 76Q50 70 76 76L98 65V83H39Z','#519c64') +
    p('M66 68Q77 66 81 62Q92 63 98 61V83H57Q69 78 81 75Q94 71 66 68Z','#64cde3') +
    l('M76 80L90 77M87 66L94 65','#d6f6e7',2) +
    r(38,31,61,54,3,null,ocean,1.5) +
    l('M45 92H64','#d4b696',2.5) + sprout(91,92,6.2,'#dc7657');
  return tile('orchid') + floorShadow() +
    rot(-14,60,59,rear) + rot(10,64,62,front) +
    spark(100,25,7.6,white) + spark(20,86,6);
}

function style() {
  const shirt = 'M46 34Q62 43 81 34L95 40L111 60L92 73L84 64L87 101Q64 108 39 101L42 64L34 73L15 60L31 40Z';
  return tile('lagoon') + floorShadow() +
    l('M47 42L64 33V27C77 26 76 12 65 12Q58 12 56 18',cocoa,5.6) +
    l('M47 42L64 33V27C77 26 76 12 65 12Q58 12 56 18','#ffd56d',2.7) +
    l('M64 33L81 42',cocoa,4.5) +
    move(0,2.6,p(shirt,'#ba514b',cocoa,2.7)) +
    p(shirt,grad('#ffab85','#ff8a70','#eb605e'),cocoa,2.5) +
    p('M46 34Q62 40 81 34Q77 52 63 52Q50 52 46 34Z',warm,cocoa,2) +
    p('M51 35L64 32L76 35Q73 44 64 44Q56 44 51 35Z','#bc5354',cocoa,1.5) +
    p('M20 54L38 67L34 73L15 60ZM88 67L106 54L111 60L92 73Z',warm,cocoa,1.7) +
    l('M44 95Q64 100 82 95','#ffcca0',3.7) +
    l('M38 43L31 48','#ffd4ae',3.1) +
    c(64,73,14,milk) + sprout(64,73,12.7,tea) +
    spark(98,24,7.5,milk);
}

function cog(x,y,scale,teeth,face,edge,ink) {
  // One continuous rounded tooth silhouette keeps the outlines clean when reduced.
  const polar = (a,d) => (Math.cos(a)*d).toFixed(2)+' '+(Math.sin(a)*d).toFixed(2);
  const step = Math.PI*2/teeth;
  let d = 'M'+polar(-.5*step,28);
  for (let i=0; i<teeth; i++) {
    const a = i*step;
    d += 'L'+polar(a-.31*step,28) + 'Q'+polar(a-.258*step,28) + ' '+polar(a-.23*step,30) +
      'L'+polar(a-.2*step,36) + 'Q'+polar(a-.19*step,38) + ' '+polar(a-.125*step,38) +
      'L'+polar(a+.125*step,38) + 'Q'+polar(a+.19*step,38) + ' '+polar(a+.2*step,36) +
      'L'+polar(a+.23*step,30) + 'Q'+polar(a+.258*step,28) + ' '+polar(a+.31*step,28) +
      'L'+polar(a+.5*step,28);
  }
  d += 'Z';
  return g(move(0,3.5,p(d,edge,ink,2.7)) + p(d,face,ink,2.7) +
    c(0,0,18,edge,ink,1.9) + c(0,1,12,plum) +
    c(0,3,9,'#8298c6') +
    l('M-22 -6Q-18 -19 -4 -22',milk,3.4,.77),
    'translate('+x+' '+y+') scale('+scale+')');
}

function settings() {
  return tile('porcelain') + floorShadow() +
    rot(14,54,54,cog(54,54,1.03,8,grad(milk,white,'#efdbb6'),'#c6aca6',plum)) +
    rot(-13,87,84,cog(87,84,.684,7,grad('#ffec87','#ffbf40'),'#dc7641',cocoa)) +
    spark(103,31,8.8,milk) + spark(24,91,7);
}

function radio() {
  const note = p('M76 38L104 30V62C104 76 83 79 83 68Q83 58 96 58V43L82 47V74C82 88 61 90 61 80Q61 70 74 70V41Q74 39 76 38Z',
    grad('#fff5a4','#ffcc43'),cocoa,2.6);
  let grooves = '';
  for (const rr of [23,28,34,38]) grooves += c(58,62,rr,null,'#79719c',1.35,.81);
  return tile('orchid') + floorShadow() +
    c(58,65,43,'#261d3b',plum,2.6) +
    c(58,62,43,grad('#50486a','#34314f'),plum,2.6) + grooves +
    p('M29 35Q35 28 43 26L58 62Z M72 100L58 62L84 93Q79 97 72 100Z',
      '#dfd2eb',null,1,.36) +
    c(58,62,18,'#ff8667',plum,1.7) + c(58,62,13,null,'#ffd990',1.7) +
    c(58,62,5,warm,plum,1.5) +
    move(3,-5,note) + spark(103,85,8.5,white) + spark(23,25,6);
}

export const apps = {...first,build,devices,find,album,style,settings,radio};
