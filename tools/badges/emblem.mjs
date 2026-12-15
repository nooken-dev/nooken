/** Puffin Bay, in miniature. The cottage projects onto three drawn planes.
 * A roof of twelve individually glazed shingles sits over the arched porch. */
import {p,l,c,e,r,move,g,grad,flower,spark,sprout} from './draw.mjs';

const cream = '#fff6d4';
const vanilla = '#ffe59e';
const wood = '#80422e';
const dark = '#573448';
const cedar = '#aa5c35';
const sea = '#175e72';
const fir = '#246a58';

function sky() {
  const bg = grad('#54c6f4','#8ce7ec','#ffefad');
  return r(6,11,244,242,68,'#463452',null,1,.14) +
    r(5,6,246,244,68,'#348ca1') +
    r(5,3,246,239,68,bg) +
    r(9,7,238,230,65,null,'#d7fcfe',3,.49) +
    l('M24 36Q42 12 72 12','#fffef1',4.2,.68) +
    c(57,54,29,'#fff5a3',null,1,.42) + c(57,54,22,grad('#fff698','#ffbf45'),'#fff6ba',3) +
    p('M16 76Q14 67 25 65Q25 53 38 54Q49 52 55 65Q65 63 68 72Q80 71 80 79L21 80Q16 80 16 76Z',
      grad('#fffef5','#fff3d8')) +
    p('M191 65Q190 58 201 58Q201 47 214 47Q224 46 227 55Q241 53 241 65Q241 68 236 68H195Q191 68 191 65Z',
      grad('#fffdf2','#cfeff1')) +
    e(43,91,26,3,'#daf6f2',null,1,.62) + e(224,77,18,2.8,'#d8faf5',null,1,.61) +
    spark(89,26,6,cream) + spark(221,99,8,cream) + spark(205,31,5,'#fffef4');
}

function pine(x,y,scale) {
  const tier = (dy,w,hue) => p('M0 '+dy+
    'Q'+(-w*.37)+' '+(dy+18)+' '+(-w)+' '+(dy+35)+
    'Q'+(-w-4)+' '+(dy+42)+' -9 '+(dy+39)+
    'Q0 '+(dy+44)+' 10 '+(dy+39)+
    'Q'+(w+5)+' '+(dy+42)+' '+w+' '+(dy+35)+
    'Q'+(w*.37)+' '+(dy+18)+' 0 '+dy+'Z', hue,fir,3.1);
  return g(r(-6,-39,12,40,4,'#ab653e',wood,2.7) +
    tier(-61,31,grad('#67c766','#258f64')) +
    tier(-79,27,grad('#96df67','#42a95f')) +
    tier(-98,21,grad('#d4eb70','#84cb55')) +
    l('M-14 -64L-6 -75M-19 -46L-11 -53M-22 -28L-13 -35','#d4ef82',3.2,.79),
    'translate('+x+' '+y+') scale('+scale+')');
}

function shrub(x,y,s,tint = '#8ed649') {
  const leaves = 'M-28 1Q-36 -14 -22 -18Q-21 -28 -11 -25Q-3 -38 11 -28Q18 -25 18 -19Q33 -19 30 -5Q34 3 21 5Q4 13 -8 8Q-24 10 -28 1Z';
  return g(p(leaves,grad('#cbf277',tint,'#3b9b55'),fir,2.9) +
    l('M-17 -12Q-17 -20 -12 -21M-6 -22Q-1 -29 9 -23','#edff96',3.5) +
    e(7,-9,4.6,2.7,'#4caa54') + e(16,-13,3.8,2.5,'#ddf796') +
    e(-9,-6,4,2.5,'#66ac4c'),
    'translate('+x+' '+y+') scale('+s+')');
}

function land() {
  const stone = 'M21 151Q23 139 32 137L218 133Q234 133 235 153L225 181Q221 193 209 194Q197 211 181 211L165 221L140 222Q121 238 103 224Q82 225 72 213Q58 214 48 202Q32 201 27 184Z';
  const grass = 'M21 150Q20 133 43 126Q70 111 102 116L146 112Q203 111 229 134Q241 142 234 155Q229 162 222 162Q219 174 205 173Q198 184 187 183Q175 190 162 187Q151 197 137 193Q127 198 116 193Q102 198 94 190Q82 192 73 185Q56 187 49 178Q37 179 32 168Q18 166 21 150Z';
  return e(130,224,71,11,'#336d8b',null,1,.135) +
    e(128,225,53,6,'#33748b',null,1,.12) +
    p(stone,grad('#e89748','#ad603c','#7e4444'),'#663e42',3.7) +
    p('M31 172L46 179L51 197Q39 199 35 188ZM58 184L72 188L79 208Q67 211 59 202ZM101 198L120 199L119 223Q104 225 98 215ZM190 181L211 172L202 198Q189 209 180 206Z',
      '#fdaf55',null,1,.58) +
    l('M75 207L80 211L91 211M125 201L127 217M216 177L211 187','#85463b',3.2) +
    p('M34 176Q53 200 61 185L58 176ZM84 186Q95 217 106 191ZM194 179Q203 196 214 172Z',
      '#5aaa43',fir,2.5) +
    move(0,6,p(grass,'#589736',fir,3.2)) +
    p(grass,grad('#eafa79','#b4e454','#88ca3d'),'#417c3c',3.3) +
    l('M24 151Q27 160 37 159M51 173Q58 180 71 178M105 189Q112 191 119 188','#e9f888',4.1) +
    e(127,144,84,24,'#467932',null,1,.27);
}

function brook() {
  const falls = 'M226 144Q214 160 189 159Q159 156 151 175Q142 185 143 204Q144 220 137 230Q151 228 156 224Q164 231 172 221Q184 222 185 202Q184 190 203 180Q227 164 229 151Z';
  return p('M222 139Q200 154 189 150Q159 148 144 170L133 188L189 182Q223 177 230 151Z',
      '#e7ef80') +
    p(falls,grad('#75f1ec','#2abccf','#2b92c3'),sea,2.4) +
    p('M186 163Q156 161 150 186Q148 205 143 223Q155 219 155 209Q156 169 186 163Z',
      '#a8fff3') +
    p('M186 179Q170 187 169 212Q180 214 180 203Q179 192 193 181Z','#70e7e3') +
    l('M159 188Q158 210 153 216M176 170Q192 173 203 168M146 182Q150 170 162 166',cream,3.6) +
    c(167,228,3.9,'#e1ffff',sea,1.6) + c(185,221,2.7,'#e6ffff') +
    c(190,212,2.1,'#d6ffff') + c(137,215,2.5,'#e0ffff') +
    spark(180,185,7,'#fffdf2');
}

function structure() {
  return p('M145 99L196 83L196 145L145 164Z',
      grad('#edb568','#ffd387'),wood,3.6) +
    p('M195 91L149 104V123L195 105Z','#bf6d44',null,1,.55) +
    p('M146 150L196 133V146L146 165Z',cedar,wood,3) +
    p('M57 99L102 43L150 106V166L57 152Z',grad('#ffe59f','#fff3c8','#ffdb92'),wood,4) +
    p('M60 104L102 53L149 111L148 125L102 69L60 116Z','#c7804e',null,1,.31) +
    p('M56 141L148 152V166L56 152Z','#d88a43',wood,3) +
    l('M61 101V148M145 111V161M194 93V141',wood,9) +
    l('M61 101V148M145 111V161M194 93V141','#ba6c36',4.3) +
    l('M67 103L140 112','#ac683e',4.7) +
    l('M69 101L139 110','#ffb94e',1.9) +
    // Chubby arched door with a brass handle and round transom light.
    p('M83 155V129Q83 105 103 108Q124 109 124 133V161Z','#a26034',wood,3.6) +
    p('M87 156V128Q87 109 103 112Q120 113 120 133V160Z',grad('#ff9d55','#ed6148','#d7463f'),wood,2.6) +
    l('M91 132Q91 115 102 116','#ffca78',3.4) +
    l('M99 137V155M110 137V157','#bd4540',2) +
    c(103,128,9.3,vanilla,wood,2.7) + c(103,128,5.6,grad('#51b9d9','#236c8b')) +
    l('M101 125L104 123','#fffddb',2.1) +
    c(114,144,3.8,'#ffd858',wood,1.9) +
    // Gold-rimmed seedling plaque in the gable.
    c(102,87,13.3,'#dc873c',wood,2.7) +
    c(102,87,10.4,'#fff1b6') + sprout(102,87,9.4,'#158674') +
    // Blue casement, sill and crossbars on the side.
    p('M158 112L185 103V131L158 141Z',grad('#3f8aa9','#91eff0'),wood,4.8) +
    l('M172 110V134M159 126L184 117','#ffefb0',3.7) +
    l('M155 142L188 130',wood,7.6) +
    l('M155 140L188 128','#e69143',4.6);
}

function roof() {
  const frame = 'M41 99L95 40Q99 36 104 37L152 21Q157 19 163 26L215 85Q218 90 211 93L161 114L151 114L103 53L52 106L44 106Z';
  let art = move(0,5,p(frame,wood,dark,3.8)) +
    p(frame,grad('#5ccdc1','#209885','#126971'),sea,3.8);
  // Parallelogram shingle courses. Each lip bows down a little towards its centre.
  const at = (t,u) => [104+u*51+t*(53+u*5), 39-u*16+t*(73-u*7)];
  function pt(t,u) {
    return at(t,u).map(n=>n.toFixed(1)).join(' ');
  }
  for (let j=3;j>=0;j--) {
    const t=j*.245, b=t+.237;
    for (let i=0;i<3;i++) {
      const u=i/3, v=(i+1)/3;
      const d='M'+pt(t,u)+'L'+pt(t,v)+'L'+pt(b-.04,v)+
        'Q'+pt(b,v)+' '+pt(b,v-.077)+'L'+pt(b,u+.074)+
        'Q'+pt(b+.006,u)+' '+pt(b-.036,u)+'Z';
      art += p(d,grad('#65d9b9', (i+j)%3===1?'#25988e':'#22a997'),sea,1.85);
    }
  }
  const eaves = 'M44 103L97 42Q102 36 108 44L159 113';
  return art +
    l('M104 39L154 22Q158 22 163 27',sea,8.8) +
    l('M105 37L153 22Q157 21 162 25','#6bdab5',4.2) +
    l(eaves,wood,14.7) + l(eaves,'#ec9950',9.5) +
    l('M47 101L99 42Q103 39 107 45L156 109','#ffcf6f',3.6) +
    c(44,103,4.5,'#ffe398',wood,2) + c(159,113,4.5,'#ffe398',wood,2);
}

function garden() {
  return p('M78 154L118 159L120 166L78 162Z','#c58961',wood,2.6) +
    p('M80 151L121 156L115 161L78 157Z','#ffdfa1',wood,2.1) +
    rot(5,95,168,e(95,168,16,4.7,'#ffe4a5','#b08147',1.8)) +
    rot(-4,82,178,e(82,178,13.8,4.2,'#f9cd80','#a07840',1.65)) +
    shrub(50,153,.72) + shrub(138,161,.53,'#7cc949') +
    shrub(205,143,.81,'#65c853') +
    flower(45,146,7.2) + flower(57,139,5.5,'#ffad9b') +
    flower(132,155,5.7) + flower(206,132,5.5) + flower(215,143,4.7,'#ffab84') +
    flower(112,177,6.5) + flower(124,181,4.1) +
    p('M45 170L42 162Q48 162 50 169Q49 161 56 162L53 170Z','#397e45') +
    p('M116 173L114 165Q119 165 121 171Q122 166 126 166L124 173Z','#579443') +
    spark(29,116,6,cream);
}

export function game() {
  const chimney = p('M166 55V27L185 25V70Z','#d77245',wood,3.2) +
    r(162,20,26,12,3,'#ffbe66',wood,3.2) +
    l('M170 38H180M178 38V45','#f8b372',2.1);
  return sky() + land() + brook() +
    pine(45,141,.835) + pine(209,137,.692) +
    shrub(31,135,.488) + shrub(224,140,.463) +
    structure() + roof() + chimney + garden();
}
