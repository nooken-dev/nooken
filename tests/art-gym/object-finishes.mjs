import { Color, DoubleSide, Float32BufferAttribute } from 'three'

// A few surfaces carry coordinates for a printed or animated finish instead
// of regular texture UVs. Only augment the lit pass. Geometry inspection keeps
// the original UV channels, and no animation depends on a wall clock.
function finish(mesh, name, code, { functions = '', extra = {}, mask = false } = {}) {
  const material = mesh.material
  const time = { value: 0 }
  material.userData.seconds = time
  material.customProgramCacheKey = () => 'object:' + name
  material.onBeforeCompile = shader => {
    Object.assign(shader.uniforms, { gymTime: time }, extra)
    const varyings = 'varying vec3 point; varying vec2 cell; varying vec2 detail;\n'
    shader.vertexShader = varyings + (mask ? 'attribute vec2 gymMask;\n' : '') + shader.vertexShader
      .replace('#include <begin_vertex>', '#include <begin_vertex>\npoint=position; cell=uv; detail=' + (mask ? 'gymMask' : 'vec2(0.)') + ';')
    shader.fragmentShader = varyings + 'uniform float gymTime;\n' + functions + '\n' + shader.fragmentShader
      .replace('#include <map_fragment>', '')
      .replace('#include <color_fragment>', '#include <color_fragment>\n{\n' + code + '\n}')
  }
}

const snow = `
uniform vec3 yarn;
uniform vec3 ribbon;
float stitch(vec2 p,vec2 a,vec2 b){
  vec2 v=b-a;
  return length(p-a-v*clamp(dot(p-a,v)/dot(v,v),0.,1.));
}
float crystal(vec2 p){
  p=abs(p);
  p=vec2(max(p.x,p.y),min(p.x,p.y));
  if(p.y>.4142*p.x)p=vec2(p.x+p.y,p.x-p.y)*.7071;
  float d=stitch(p,vec2(.04,0.),vec2(.76,0.));
  d=min(d,stitch(p,vec2(.46,0.),vec2(.654,.185)));
  d=min(d,stitch(p,vec2(.29,0.),vec2(.408,.118)));
  return min(d,length(p-vec2(.746,0.))-.026);
}`

const jacquard = `
if(abs(cell.x*32.-12.)<.5){
  vec2 p=point.xz;
  vec2 edge=vec2(1.54,1.068)-abs(p);
  float border=min(edge.x,edge.y);
  float width=max(.002,fwidth(border)*.58);
  vec3 cloth=mix(yarn,ribbon,smoothstep(.18-width,.18+width,border));
  float stripe=min(abs(border-.049),abs(border-.175));
  cloth=mix(cloth,vec3(1.,.51,.072),1.-smoothstep(.012-width,.012+width,stripe));
  float repeatAt=edge.x<edge.y?p.y:p.x;
  float diamond=abs(mod(repeatAt+.078,.156)-.078)+abs(border-.112);
  float motif=min(crystal(p),crystal((abs(p)-vec2(1.05,0.))*2.84));
  float d=min(motif-.032,min(diamond-.053,length(abs(p)-vec2(.982,.568))-.033));
  diffuseColor.rgb*=mix(cloth,vec3(1.,.851,.58),1.-smoothstep(-width,width,d));
}`

const koi = `
vec3 fish(vec3 water,vec2 pointAt,float phase,vec2 radii,float size,float offset,vec3 coat){
  vec2 p=radii*vec2(cos(phase),sin(phase));
  vec2 dir=normalize(radii*vec2(-sin(phase),cos(phase)));
  vec2 rel=pointAt-p;
  vec2 q=vec2(dot(rel,dir),dot(rel,vec2(-dir.y,dir.x)))/size;
  q.y+=.038*(1.-smoothstep(-.189,.093,q.x))*sin(gymTime*4.3+offset+q.x*14.);
  float edge=max(.004,.63*fwidth(q.x));
  float body=length((q-vec2(.019,0.))/vec2(2.47,1.))-.061-.036*q.x;
  float fin=length((vec2(q.x,abs(q.y))-vec2(.042,.063))/vec2(1.49,1.))-.028;
  float tip=max(abs(q.y)-.022-.646*(-.117-q.x),max(q.x+.093,-.244-q.x+.029*(1.-smoothstep(0.,.048,abs(q.y)))));
  vec3 ivory=vec3(.944,.843,.658);
  vec3 pigment=mix(ivory,coat,smoothstep(-.3,.2,sin(q.x*57.3+offset)+.5*sin(q.y*76.)));
  float eye=length(vec2(q.x-.106,abs(q.y)-.037));
  pigment=mix(pigment,vec3(.019,.057,.061),1.-smoothstep(.006,.012,eye));
  water*=.852+.148*smoothstep(.009,.043,body);
  water=mix(water,ivory,.591*(1.-smoothstep(-edge,edge,min(fin,tip))));
  return mix(water,pigment,.93*(1.-smoothstep(-edge,edge,body)));
}`

const pond = `
if(abs(cell.x*32.-23.)<.5){
  float t=gymTime*.883;
  vec2 p=point.xz-vec2(0.,.061);
  float depth=length(p*vec2(.741,.977));
  vec3 lake=mix(vec3(.021,.273,.319),vec3(.126,.511,.432),smoothstep(.496,.969,depth));
  p.y+=.009*sin(t*1.79+p.x*17.);
  lake=fish(lake,p,t*.449+.54,vec2(.728,.527),1.12,1.76,vec3(.974,.139,.027));
  lake=fish(lake,p,t*.449+2.49,vec2(.721,.442),.977,4.831,vec3(1.,.477,.019));
  lake=fish(lake,p,t*.449+4.692,vec2(.475,.351),.878,6.314,vec3(.879,.077,.028));
  float dist=length((point.xz-vec2(-.323,-.313))*vec2(.663,1.));
  float arc=fract(dist*2.86-t*.761+sin(p.x*7.+p.y*9.)*.036);
  float crest=(1.-smoothstep(.009,.059,abs(arc-.46)))*(1.-smoothstep(.116,1.303,dist));
  diffuseColor.rgb=lake+vec3(.219,.283,.294)*crest+.31*(1.-smoothstep(.101,.214,dist));
}`

const gauges = `
if(detail.x>4.5){
  float dist=length(cell), turn=fract(atan(cell.x,cell.y)/6.283185+1.);
  vec3 width=abs(dist-vec3(.61,.436,.26));
  vec3 ring=(1.-smoothstep(vec3(.039),vec3(.068+min(.1,.52*fwidth(dist))),width))
    *mix(vec3(1.),vec3(.105),smoothstep(vec3(.308,.598,.768),vec3(.332,.622,.792),vec3(turn)));
  diffuseColor.rgb+=vec3(1.,.24,.112)*ring.x+vec3(.052,.91,.62)*ring.y+vec3(1.,.69,.107)*ring.z;
  diffuseColor.rgb+=vec3(.063,.12,.155)*(1.-smoothstep(0.,.14,abs(cell.y+.48*cell.x-.51)));
}`

const foam = `
float x=point.x,t=gymTime*1.48;
float d=cell.y*2.199-.816;
float line=d-.127*sin(x*1.62+t)+.064*sin(x*4.81+t)+.047*cos(x*10.1-t*1.17)+.032*sin(x*16.33+t*1.41);
float flecks=smoothstep(-.19,.59,sin(x*6.19+.33*t)+.72*sin(15.71*x+.19*t));
float aa=min(.094,fwidth(line)*.411);
float edge=1.-smoothstep(.069-aa,.217+aa,line);
float crest=(1.-smoothstep(.016-aa,.074+aa,abs(line-.343)))*(.26+.54*flecks);
float strength=max(edge,crest);
diffuseColor.rgb=mix(vec3(.011,.261,.298),vec3(.876,.957,.974),strength);
diffuseColor.a=max(.457*(1.-smoothstep(.117,1.127,d)),strength*.86)*(1.-smoothstep(.431,.499,abs(cell.x-.5)));
`

const harbor = `
float family=floor(cell.x);
if(family<8.){
  vec2 edge=abs(fract(detail)-.5);
  vec2 width=min(fwidth(detail)*.53,vec2(.21))+.004;
  vec2 panes=1.-smoothstep(vec2(.32)-width,vec2(.32)+width,edge);
  float noise=fract(sin(dot(floor(detail),vec2(14.3,73.7))+cell.y)*137.43);
  vec3 paint=mix(vec3(.052,.231,.321),vec3(.22,.454,.618),noise);
  float occupied=smoothstep(.65,.84,noise+.126*sin(.8*gymTime+cell.y));
  diffuseColor.rgb=mix(diffuseColor.rgb,mix(paint,vec3(1.6,.85,.33),occupied),panes.x*panes.y);
} else if(family==14.) {
  float glint=sin(point.x+point.z*3.+gymTime);
  diffuseColor.rgb=vec3(.127,.452,.593)+.028*glint;
} else if(family==12.)diffuseColor.rgb=vec3(2.2,.121,.03)*(.75+.23*sin(gymTime*3.+point.x));
`

const enamel = `
vec3 d=normalize(point);
vec2 mark=vec2(fract(atan(d.x,d.z+.00001)*.63662+.5)-.5,-asin(d.y)*.63662);
vec2 icon=mark*1.603+.5;
vec2 edge=abs(mark)-.25465;
float distanceToBadge=length(max(edge,vec2(0.)))+min(max(edge.x,edge.y),0.)-.121;
vec3 art=texture2D(map,clamp(icon,vec2(0.),vec2(1.))).rgb;
if(max(abs(icon.x-.5),abs(icon.y-.5))>.5)art=vec3(.94,.92,.84);
diffuseColor.rgb=mix(vec3(.23,.51,.58),art,1.-smoothstep(-.007,.007,distanceToBadge));
`

const sky = `
vec3 d=normalize(point);
vec2 skyUV=vec2(atan(d.x,d.z),asin(d.y));
vec2 field=skyUV*73.;
float seed=fract(sin(dot(floor(field),vec2(122.3,25.7)))*1937.2);
float spark=(1.-smoothstep(.04,.22,length(fract(field)-.5)))*step(.853,seed);
float galaxy=exp(-9.*abs(d.y-.35*d.x-.1*sin(3.*d.z)));
diffuseColor.rgb=vec3(.009,.015,.051)+vec3(.05,.07,.19)*galaxy+vec3(.86,.93,1.)*spark;
`

export async function finishes(item, style, root, io) {
  const { kind, motion } = item
  const first = root.getObjectByProperty('isMesh', true)
  if (kind === 'snowflake_rug') {
    const [yarn, ribbon] = io.data.objects.christmas[style].map(code => new Color('#' + code))
    finish(first, 'jacquard', jacquard, { functions: snow, extra: { yarn: { value: yarn }, ribbon: { value: ribbon } } })
  }
  if (kind === 'candy_canes') finish(first, kind, `
    if(abs(cell.x*32.-15.)<.5){
      float w=clamp(fwidth(cell.y)*.5,.003,.25), twist=abs(fract(cell.y)-.5);
      float red=1.-smoothstep(.18-w,.18+w,twist)+smoothstep(.443-w,.443+w,twist);
      diffuseColor.rgb*=mix(vec3(1.,.92,.75),vec3(.69,.014,.04),red);
    }`)
  if (kind === 'koi_pond') finish(first, kind, pond, { functions: koi })
  if (kind === 'wristwatch') {
    first.geometry.setAttribute('gymMask', first.geometry.attributes.uv1)
    finish(first, kind, gauges, { mask: true })
  }
  if (kind === 'waterfront') finish(first, kind, harbor, { mask: true })
  if (kind === 'firmament') finish(first, kind, sky)
  if (kind === 'cabin_window') finish(root.getObjectByName('cabin_lens'), 'firmament', sky)
  if (kind === 'board') {
    first.material.map = await io.image('game/features/board/cork.png')
    finish(first, kind, 'if(floor(cell.y)==21.)diffuseColor.rgb*=texture2D(map,cell-vec2(0.,21.)).rgb;')
  }
  if (kind === 'enamel') {
    first.material.map = await io.image('game/features/cinema/cove.png')
    finish(first, kind, enamel)
  }
  if (kind === 'picnic') finish(first, kind, `
    if(abs(cell.x*32.-30.)<.5) {
      vec2 check=smoothstep(vec2(.446),vec2(.484),fract(point.xz*5.473));
      diffuseColor.rgb=mix(vec3(1.),yarn,.107+.337*(check.x+check.y)+.201*check.x*check.y);
    }`, { functions: 'uniform vec3 yarn;', extra: { yarn: { value: new Color('#' + io.data.objects.garden[style][0]) } } })
  if (kind === 'disc') finish(root.getObjectByName('Record'), kind, `
    if(floor(cell.y)==14.){
      float phi=atan(point.y,point.x);
      diffuseColor.rgb*=.765+.345*cos(3.*phi+2.*dot(normalize(vNormal),normalize(vViewPosition))+.26*sin(7.*phi)+vec3(0.,2.094,4.189));
    }`)
  if (motion === 'Waves' && kind !== 'tide') {
    Object.assign(first.material, { transparent: true, side: DoubleSide, depthWrite: false })
    finish(first, 'foam', foam)
  }
  if (kind === 'tread') {
    Object.assign(first.material, { transparent: true, depthWrite: false })
    finish(first, kind, `
      vec2 edge=smoothstep(vec2(0.),vec2(.19),min(cell,1.-cell));
      float lug=1.-smoothstep(.15,.24,abs(cell.y-.52-.39*abs(cell.x-.5)));
      diffuseColor.a=edge.x*edge.y*(.24+.67*lug);
    `)
  }
  if (kind === 'conduit' || kind === 'throat') {
    Object.assign(first.material, { transparent: true, depthWrite: false })
    finish(first, kind, kind === 'throat' ? `
      float a=cell.x*6.2831853,v=cell.y,wall=max(0.,v),skirt=max(0.,-v);
      float roll=4.*gymTime;
      float path=a+roll*.66+wall*(2.31+1.6*wall)-skirt*1.75;
      float tide=sin(3.*path-2.*v+roll*.56)+.5*sin(5.*path+11.*v-roll*.42);
      float bend=path+.061*tide+.023*sin(8.*path+roll*.7);
      float wave=.5+.5*cos(5.*bend+v*7.-roll*.82);
      float fine=.5+.5*sin(17.*bend-9.*v+roll*1.3);
      float pulse=fract(wall*(9.+wall*8.)-gymTime*4.3+.067*tide+.5)-.5;
      float lip=v+.033*tide;
      float crest=exp2(-82.*lip*lip);
      vec3 sea=vec3(.006,.24,.72),ice=vec3(.035,1.18,1.38);
      vec3 deep=vec3(.012,.018,.081)+vec3(.13,.044,.41)*(.16+.58*fine)*wall;
      float silk=.06*wave+.19*pow(wave,5.)+.12*pow(fine,9.);
      vec3 water=mix(sea,ice,smoothstep(.1,.93,wave));
      vec3 ink=deep+water*(silk+.46*exp2(-137.*pulse*pulse))*(1.-.93*wall);
      ink+=mix(ice,vec3(1.2,1.9,2.),fine)*crest*(.46+.54*wave);
      diffuseColor.rgb=mix(ink,vec3(1.),smoothstep(.91,1.,wall));
      diffuseColor.a=(.81+.16*crest)*(1.-smoothstep(0.,.55,skirt));
    ` : `
      float a=sin(19.*cell.x+gymTime*2.+cell.y*7.);
      diffuseColor.a=.22+.61*smoothstep(.73,.99,abs(a))+.34*smoothstep(.83,1.,cos(22.*cell.y-gymTime*1.5));
    `)
  }
}

export function shaderClock(root) {
  const clocks = []
  root.traverse(node => {
    const time = node.material?.userData.seconds
    if (time) clocks.push(time)
  })
  return seconds => { for (const time of clocks) time.value = seconds }
}
