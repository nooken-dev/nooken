import * as T from 'three'
import {
  PI,
  abs,
  max,
  min,
  sin,
  cos,
  hypot,
  ground,
  cliffZ,
  cliffY,
  bridgeY,
  bridgeZ,
  road,
  smooth,
  noise,
  benches,
  mills,
  local,
} from './land.js'
import {
  Batch,
  V,
  dye,
  random as rand,
  pick,
  weathered,
  model,
  time,
  glow,
  night,
  shadow,
  grain,
} from './palette.js'
import { Water } from 'three/addons/objects/Water.js'
import alps from '../art/highlands.png'

export async function atmosphere(scene) {
  const sky = await new T.TextureLoader().loadAsync(alps)
  sky.colorSpace = T.SRGBColorSpace
  sky.wrapS = T.MirroredRepeatWrapping
  const dome = new T.Mesh(
    new T.SphereGeometry(160, 64, 40),
    new T.ShaderMaterial({
      side: T.BackSide,
      depthWrite: false,
      uniforms: { sky: { value: sky }, night, grain: { value: grain } },
      vertexShader: `varying vec3 ray;
    void main(){
      ray=position;
      vec4 p=projectionMatrix*viewMatrix*vec4(position+cameraPosition,1.);
      gl_Position=p.xyww;
    }`,
      fragmentShader: `varying vec3 ray;
    uniform sampler2D sky,grain;
    uniform float night;
    void main(){
      vec3 n=normalize(ray);
      float u=.5+atan(n.x,-n.z)*.63662;
      float v=.187+asin(n.y)*2.10;
      vec3 c=texture2D(sky,vec2(u,clamp(v,.002,.998))).rgb;
      c=mix(c,vec3(.023,.13,.4),smoothstep(.90,1.57,v));
      c=mix(c,vec3(.43,.67,.73),.29*(1.-smoothstep(.1,.45,v)));
      float k=texture2D(grain,vec2(u,v)*.67).b;
      vec3 moon=c*vec3(.044,.078,.162)+smoothstep(.867,.96,k)*smoothstep(.51,.77,v);
      gl_FragColor=vec4(mix(c,moon,night),1.);
      #include <colorspace_fragment>
    }`,
    })
  )
  dome.frustumCulled = false
  dome.renderOrder = -50
  scene.add(dome)
  scene.fog = new T.FogExp2(0xc4e8ff, 0.0105)
  const hemi = new T.HemisphereLight(0xfff8ec, 0xb3b1c1, 1.71)
  const sun = new T.DirectionalLight(0xffebc9, 2.56)
  sun.position.set(-13, 33, -16)
  sun.castShadow = true
  Object.assign(sun.shadow.camera, { near: 1, far: 99, left: -26, right: 26, top: 26, bottom: -26 })
  sun.shadow.mapSize.set(3072, 3072)
  sun.shadow.normalBias = 0.019
  sun.shadow.bias = -0.00024
  sun.shadow.radius = 2.2
  const rim = new T.DirectionalLight(0xc9e6ff, 0.46)
  rim.position.set(-12, 10, 18)
  scene.add(hemi, sun, rim, sun.target)
  return (n) => {
    hemi.intensity = 1.18 - 0.76 * n
    sun.intensity = 3.37 - 2.67 * n
    rim.intensity = 0.88 - 0.58 * n
    sun.color.set(0xffedd0).lerp(dye(0x83caff), n)
    hemi.color.set(0xdceaff).lerp(dye(0x5f95f9), n)
    hemi.groundColor.set(0xe6c5ac).lerp(dye(0x374490), n)
    scene.fog.color.set(0x97c4ea).lerp(dye(0x184875), n)
  }
}

export function terrain(scene) {
  const g = new T.PlaneGeometry(110, 98, 500, 446)
  g.rotateX(-PI / 2)
  g.translate(0, 0, -12)
  const pos = g.attributes.position,
    c = new Float32Array(pos.count * 3)
  const light = dye(0xbad653),
    shade = dye(0x547634),
    dirt = dye(0xd4a469),
    sand = dye(0xefcb89),
    moss = dye(0x709142),
    boulder = dye(0x81716c)
  const color = new T.Color()
  for (let i = 0; i < pos.count; i++) {
    const x = pos.getX(i),
      z = pos.getZ(i),
      h = ground(x, z)
    const n = noise(x * 0.32, z * 0.32),
      d = noise(x * 1.85, z * 1.85),
      r = noise(x * 0.145, z * 0.145)
    const track = road(x, z) + n * 0.27 + d * 0.156
    pos.setY(i, h)
    color.copy(shade).lerp(light, 0.53 + n * 0.34 + d * 0.18 + r * 0.31)
    const path = smooth(1.25, 0.85, track)
    color.lerp(dirt, path).lerp(sand, path * (0.36 + n * 0.25 + d * 0.35))
    color.lerp(moss, smooth(0.48, 0.28, h)).lerp(boulder, smooth(0.27, 0.04, h))
    color.multiplyScalar(0.985 + d * 0.109)
    c.set(color.toArray(), i * 3)
  }
  g.setAttribute('color', new T.BufferAttribute(c, 3))
  g.computeVertexNormals()
  const groundMesh = model(g, weathered(new T.MeshLambertMaterial({ vertexColors: true }), 0.85), scene)
  groundMesh.castShadow = false
  const rocks = new Batch(),
    stone = ['#94848a', '#837578', '#887a74', '#7f757b', '#6b6166', '#82757e']
  const rockForms = Array.from({ length: 7 }, () => {
    const geo = new T.IcosahedronGeometry(1, 1),
      p = geo.attributes.position
    for (let i = 0; i < p.count; i++) {
      const x = p.getX(i),
        y = p.getY(i),
        z = p.getZ(i),
        v = 1 + 0.19 * noise(x * 2.44 + z, y * 3 + z)
      const round = (t) => Math.sign(t) * Math.pow(abs(t), 0.75) * v
      p.setXYZ(i, round(x), round(y), round(z))
    }
    geo.computeVertexNormals()
    return geo
  })
  const blockers = []
  function rock(x, z, r, h, block = true) {
    const y = ground(x, z) - 0.126 * r
    rocks.add(
      pick(rockForms),
      x,
      y,
      z,
      r,
      h,
      r * rand(0.68, 1.06),
      pick(stone),
      [rand(-0.22, 0.22), rand(0, 6), rand(-0.3, 0.3)],
      0.39
    )
    if (block && r > 0.56 && h > 0.45) blockers.push({ x, z, radius: r * 0.82 + 0.19 })
  }
  for (let x = -41; x < 41; x += rand(1.06, 1.84)) {
    let z = cliffZ(x) + 0.78,
      h = cliffY(x)
    if (abs(x) < 2.91) z = -40
    for (let i = 0; i < 3; i++) {
      const r = rand(1.25, 2.4),
        height = (h / 3) * rand(0.54, 0.79)
      rocks.add(
        pick(rockForms),
        x,
        ((i + 0.43) * h) / 3 - 0.06,
        z + rand(-0.39, 0.23),
        r,
        height,
        rand(1.3, 2.44),
        pick(stone),
        [rand(-0.12, 0.13), rand(-0.65, 0.65), rand(-0.22, 0.22)],
        0.29
      )
    }
    rocks.add(
      pick(rockForms),
      x,
      h + 0.04,
      z,
      2,
      0.39,
      2.16,
      pick([0x8eaf42, 0x78964a, 0x91b24b]),
      [0, 0.2, 0],
      0.08
    )
  }
  for (let i = 0; i < 576; i++) {
    const x = rand(-37, 37),
      z = rand(-35, 24),
      y = ground(x, z)
    if (
      road(x, z) < 1.68 ||
      y < -0.17 ||
      benches.some((b) => hypot(x - b.x, z - b.z) < 2.71) ||
      mills.some((m) => hypot(m.x - x, m.z - z) < 3.4)
    )
      continue
    rock(x, z, rand(0.22, 1.28), rand(0.26, 1.07))
  }
  for (const [x, z, r, h] of [
    [-4.3, 12.2, 1.15, 0.88],
    [4.55, 12.66, 1.29, 0.92],
    [5.24, 13.2, 0.76, 0.6],
    [-3.42, 13.2, 0.59, 0.52],
    [3.86, 11.5, 0.72, 0.41],
    [-4.4, 5.46, 0.53, 0.43],
  ]) {
    rock(x, z, r, h)
  }
  for (let i = 0; i < 1000; i++) {
    const x = rand(-10, 10),
      z = rand(-7, 18)
    if (road(x, z) > 1.52) continue
    const r = rand(0.033, 0.215)
    rocks.add(
      pick(rockForms),
      x,
      ground(x, z) - 0.009,
      z,
      r,
      rand(0.023, 0.047),
      r * 0.69,
      pick([0xcba172, 0xe3c298, 0xb99676, 0xe9c596]),
      [0, rand(-3, 3), 0],
      0.36
    )
  }
  rocks.finish(scene, weathered(new T.MeshLambertMaterial({ vertexColors: true }), 0.75))
  return { groundMesh, blockers }
}

export function stoneBridge(scene) {
  const blocks = new Batch(),
    stone = [0xb8a792, 0xa89a8b, 0xc9b691, 0xc4b499, 0xc2a587, 0x988c85]
  for (let i = -10; i <= 10; i++) {
    const x = i * 0.455,
      y = bridgeY(x),
      a = -0.094 * x
    for (let j = -2; j <= 2; j++)
      blocks.box(x, y - 0.144, bridgeZ + j * 0.502, 0.474, 0.273, 0.505, pick(stone), [0, 0, a], true)
    for (const s of [-1, 1]) {
      blocks.box(x, y + 0.115, bridgeZ + s * 1.285, 0.486, 0.339, 0.276, pick(stone), [0, 0, a], true)
      if (abs(x) > 2.1)
        blocks.box(x, y - 1.23, bridgeZ + s * 1.04, 0.49, 2.19, 0.52, pick(stone), [0, 0, 0], true)
    }
  }
  for (let i = 0; i < 19; i++) {
    const a = ((i + 0.5) / 19) * PI
    blocks.box(
      2.18 * cos(a),
      1.851 * sin(a) - 0.43,
      bridgeZ,
      0.501,
      0.427,
      2.54,
      pick(stone),
      [0, 0, a],
      true
    )
  }
  for (const s of [-1, 1])
    for (const k of [-1, 1]) {
      const x = s * 4.41,
        z = bridgeZ + k * 1.3,
        y = bridgeY(x)
      blocks.box(x, y + 0.32, z, 0.44, 0.72, 0.448, pick(stone), null, true)
      blocks.box(x, y + 0.72, z, 0.53, 0.127, 0.53, 0x9a955f, null, true)
    }
  blocks.finish(scene)
}

export function water(scene) {
  const lake = new Water(new T.PlaneGeometry(97, 57), {
    textureWidth: 640,
    textureHeight: 360,
    sunDirection: V(0.45, 0.7, -0.61).normalize(),
    normalSampler: grain,
    waterColor: 0x1fc4cd,
    fog: true,
  })
  lake.rotation.x = -PI / 2
  lake.position.z = -13
  scene.add(lake)
  const m = lake.material
  m.uniforms.dusk = night
  m.fragmentShader =
    'uniform float dusk;\n' +
    m.fragmentShader.replace(
      /vec4 noise = getNoise[\s\S]*?gl_FragColor = vec4\( outgoingLight, alpha \);/,
      `
    vec2 st=worldPosition.xz;
    float phase=st.y*8.17+sin(st.x*2.34+time*1.4)*1.5+time*3.17;
    float riffle=.5*sin(phase)+.32*cos(st.y*15.8-st.x*1.61+time*3.61)+.19*sin(phase*3.5+st.x*5.8);
    vec2 wave=textureLod(normalSampler, st*vec2(.053,.224)+vec2(time*.016,time*.039),1.).rg-.5;
    vec2 wave2=textureLod(normalSampler, st*vec2(.029,.096)-time*.018,1.).rg-.5;
    vec3 dir=normalize(eye-worldPosition.xyz);
    float f=pow(1.-abs(dir.y),3.);
    vec2 distortion=vec2(.023,.083)*(wave+wave2)+vec2(.004,.017)*riffle;
    vec3 mirror=texture2D(mirrorSampler, mirrorCoord.xy/mirrorCoord.w+distortion).rgb;
    vec3 base=mix(vec3(.001,.116,.174),vec3(.013,.399,.389),.61+.57*wave2.x+.28*sin(st.y*.63+st.x*.24));
    vec3 result=mix(base*mix(1.,.149,dusk)*(.67+.39*getShadowMask()),mirror,.177+f*.25);
    result+=mix(1.,.25,dusk)*smoothstep(.141,.24,wave.x+.62*wave2.y)*vec3(.67,.98,1.);
    result+=smoothstep(.23,.29,wave.x+wave2.x*.52)*.75;
    result+=mix(1.,.216,dusk)*vec3(.24,.54,.48)*(.12*riffle+smoothstep(.801,.979,riffle));
    float foam=length((st-vec2(.0,-31.45))*vec2(.66,1.));
    result+=vec3(.51,.76,.86)*(1.-smoothstep(1.,4.25,foam+riffle))*(.43+.34*riffle)*mix(1.,.23,dusk);
    gl_FragColor=vec4(result,1.);`
    )
  const flows = []
  for (const [x, z, w, h] of [
    [0, -35.17, 5.63, 8.04],
    [-3.46, -34.7, 1.08, 7.97],
    [3.48, -35.4, 0.72, 8.21],
  ]) {
    const g = new T.PlaneGeometry(w, h, 33, 16)
    const p = g.attributes.position
    for (let i = 0; i < p.count; i++) {
      const t = p.getY(i) / h + 0.5
      p.setZ(i, sin(p.getX(i) * 5) * 0.097 - t ** 7 * 0.95 + (1 - t) ** 3 * 1.68)
    }
    g.computeVertexNormals()
    const fall = new T.ShaderMaterial({
      uniforms: { seconds: time, grain: { value: grain }, night },
      vertexShader: `varying vec2 vUv;void main(){ vUv=uv;gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}`,
      fragmentShader: `uniform float seconds,night;uniform sampler2D grain;
      varying vec2 vUv;
      void main(){
        float t=seconds*.35;
        float f=texture2D(grain,vec2(vUv.x*1.97,vUv.y*.23+t)).r;
        float g=texture2D(grain,vec2(vUv.x*.49,vUv.y*.17+t*.73)).g;
        vec3 base=mix(vec3(.083,.43,.65),vec3(.93,1.,1.),smoothstep(.43,.94,f*.76+g*.48));
        base+=pow(vUv.y,8.)*.3+pow(1.-vUv.y,5.)*.32;
        gl_FragColor=vec4(base*mix(vec3(1.),vec3(.17,.28,.5),night),1.);
        #include <colorspace_fragment>
      }`,
    })
    const obj = model(g, fall, scene, x, h / 2 - 0.03, z)
    obj.castShadow = false
  }
  for (let i = 0; i < 28; i++) {
    const x = rand(-5.5, 5.5),
      z = rand(-33.6, -30.3)
    const mist = glow(scene, x, 0.5, z, rand(2, 6), 0xc3f9ff, 0.066)
    flows.push((t) => {
      mist.position.y = 0.51 + 0.47 * sin(t * 1.66 + i)
      mist.material.opacity = (0.079 + 0.018 * sin(i + t)) * (1 - night.value * 0.72)
    })
  }
  return (t) => {
    m.uniforms.time.value = t
    for (const f of flows) f(t)
  }
}
