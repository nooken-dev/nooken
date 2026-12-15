import { EffectComposer } from 'three/addons/postprocessing/EffectComposer.js'
import { ShaderPass } from 'three/addons/postprocessing/ShaderPass.js'
import { SMAAPass } from 'three/addons/postprocessing/SMAAPass.js'
import { N8AOPass } from 'n8ao'
import { Color, Vector2 } from 'three'

// Contact shadows and a small, warm highlight halo in linear colour.
export function film(renderer, scene, camera) {
  const composer = new EffectComposer(renderer)
  const ao = new N8AOPass(scene, camera, innerWidth, innerHeight)
  ao.setQualityMode('Medium')
  Object.assign(ao.configuration, {
    aoRadius: 1.06,
    distanceFalloff: 0.73,
    intensity: 1.76,
    halfRes: true,
    color: new Color(0x21112a),
    gammaCorrection: false,
  })
  composer.addPass(ao)
  const pixel = { value: new Vector2(1 / innerWidth, 1 / innerHeight) }
  const grade = new ShaderPass({
    uniforms: { tDiffuse: { value: null }, pixel },
    vertexShader: `varying vec2 vUv;
    void main() {vUv=uv;gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}`,
    fragmentShader: `uniform sampler2D tDiffuse;uniform vec2 pixel;varying vec2 vUv;
    void main(){
      vec3 color=texture2D(tDiffuse,vUv).rgb;
      vec3 glow=vec3(0.);
      for(int i=0;i<12;++i){
        float a=float(i)*2.4;
        vec3 light=texture2D(tDiffuse,vUv+vec2(cos(a),sin(a))*pixel*(float(i)+1.)).rgb;
        glow+=max(light-.63,vec3(0.));
      }
      color+=glow*.029;
      color=mix(vec3(dot(color,vec3(.23,.7,.07))),color,1.099);
      color=mix(color,vec3(1.)-exp(-color*1.26),.45);
      color*=1.076-.56*dot(vUv-.5,vUv-.5);
      color+=vec3(.001,.002,.0045)*(1.-smoothstep(.02,.29,color.g));
      gl_FragColor=vec4(color,1.);
      #include <colorspace_fragment>
    }`,
  })
  composer.addPass(new SMAAPass())
  composer.addPass(grade)
  return {
    resize() {
      composer.setPixelRatio(renderer.getPixelRatio())
      composer.setSize(innerWidth, innerHeight)
      grade.uniforms.pixel.value.set(1 / innerWidth, 1 / innerHeight)
    },
    render: () => composer.render(),
  }
}
