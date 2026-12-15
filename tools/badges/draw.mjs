/** Tiny SVG drawing vocabulary. No external fonts, masks, image files or filters. */
const stops = [];
const fmt = value => typeof value === 'number' ? +value.toFixed(3) : value;
const attr = (key, value) => ' ' + key + '="' + fmt(value) + '"';
const tags = options => Object.entries(options).map(([key,value]) => attr(key,value)).join('');
const paint = (fill, stroke, width, opacity) =>
  attr('fill',fill || 'none') +
  (stroke ? attr('stroke',stroke) + attr('stroke-width',width) : '') +
  (opacity < 1 ? attr('opacity',opacity) : '');

export function grad(...colors) {
  const id = 'd' + stops.length;
  const ramp = colors.map((color,i) =>
    '<stop offset="' + fmt(i/(colors.length-1)) + '" stop-color="' + color + '"/>').join('');
  stops.push('<linearGradient id="' + id + '" x1="36%" y1="0%" x2="56%" y2="100%">' + ramp + '</linearGradient>');
  return 'url(#' + id + ')';
}
export function p(d, fill, stroke, width = 1, opacity = 1) {
  return '<path d="' + d + '"' + paint(fill,stroke,width,opacity) + '/>';
}
export function l(d, stroke, width = 1, opacity = 1) {
  return p(d,null,stroke,width,opacity);
}
export function r(x,y,width,height,rx,fill,stroke,weight = 1, opacity = 1) {
  return '<rect' + tags({x,y,width,height,rx,ry:rx}) + paint(fill,stroke,weight,opacity) + '/>';
}
export function e(cx,cy,rx,ry,fill,stroke,width = 1,opacity = 1) {
  return '<ellipse' + tags({cx,cy,rx,ry}) + paint(fill,stroke,width,opacity) + '/>';
}
export function c(cx,cy,rad,fill,stroke,width = 1,opacity = 1) {
  return e(cx,cy,rad,rad,fill,stroke,width,opacity);
}
export function g(shape, transform = '', opacity = 1) {
  return '<g' + (transform ? attr('transform',transform) : '') + (opacity < 1 ? attr('opacity',opacity) : '') + '>' +
    shape + '</g>';
}
export function rot(deg,x,y,shape) {
  return g(shape,'rotate(' + fmt(deg) + ' ' + fmt(x) + ' ' + fmt(y) + ')');
}
export function move(x,y,shape) {
  return g(shape,'translate(' + fmt(x) + ' ' + fmt(y) + ')');
}
export function spark(x,y,size,fill = '#fff8d7',stroke = null,width = .8) {
  return g(p('M0 -10 Q1.8 -2 8 0 Q1.6 1.8 0 10 Q-1.7 2 -8 0 Q-1.8 -2 0 -10Z',
    fill,stroke,width), 'translate(' + x + ' ' + y + ') scale(' + fmt(size/10) + ')');
}
export function flower(x,y,radius,fill = '#fff6d3',centre = '#f7ac38') {
  let petals = '';
  for (let i=0;i<5;i++) {
    petals += rot(i*72,0,0,e(0,-.57*radius,.318*radius,.49*radius,fill));
  }
  return move(x,y,petals + c(0,0,radius*.312,centre));
}
export function sprout(x,y,size,fill = '#fff2bd') {
  return g(
    p('M-.2 7C-.2 1 -6 4 -8.1 -2.7Q-8.9 -5.8 -6.2 -5.1Q-.2 -5.1 -.2 .5Q-.5 -7.8 7.5 -8Q9.5 -8 8.8 -5.3Q7.5 -.5 1.2 .2L1.4 7Z',fill) +
    e(.5,7.2,4.6,1.4,fill),
    'translate(' + x + ' ' + y + ') scale(' + fmt(size/10) + ')');
}
export function floorShadow(cx=64,cy=101,rx=37,ry=7) {
  return e(cx,cy,rx,ry,'#4c3347',null,0,.125) + e(cx,cy,rx*.725,ry*.627,'#4c3347',null,0,.071);
}

const tones = {
  butter:['#fff3a2','#ffdb75','#f7b443','#d68737'],
  lagoon:['#adf2d8','#78e0c3','#4cbcb1','#308898'],
  peach:['#ffd7a4','#ffb779','#f28c63','#c46352'],
  sky:['#b5edff','#7ed9f1','#65b9e7','#4386c7'],
  lilac:['#dbd7ff','#bfa8f7','#9780de','#745cb0'],
  orchid:['#ffced4','#ffa3ad','#e7788b','#be5475'],
  meadow:['#e0f6a0','#b9e780','#85c969','#5c9b62'],
  porcelain:['#dedffd','#b0c7ec','#829ddd','#5e73a9'],
};

export function tile(theme) {
  const [light,main,low,lip] = tones[theme];
  return r(4,7,120,119,34,'#432c43',null,1,.135) +
    r(3,4,122,120,35,lip) +
    r(3,2,122,117,35,grad(light,main,low)) +
    r(5.5,4.5,117,111,32,null,'#fffbea',1.8,.35) +
    l('M13 22Q20 9 37 8.7','#fffcec',2.9,.68) +
    l('M96 115Q108 114 115 104','#fff6cb',2.1,.32);
}

export function svg(render,size=128) {
  stops.length = 0;
  const art = render();
  return '<svg xmlns="http://www.w3.org/2000/svg" width="' + size + '" height="' + size +
    '" viewBox="0 0 ' + size + ' ' + size + '" stroke-linecap="round" stroke-linejoin="round">\n<defs>\n' +
    stops.join('\n') + '\n</defs>\n' + art.replaceAll('/>','/>\n') + '\n</svg>\n';
}
