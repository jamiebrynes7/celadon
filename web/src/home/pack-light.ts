import * as THREE from 'three';
import { PACK_H, PACK_W } from '../gl/size.ts';
import type { ShelfPack } from './shelf-pack.ts';

// Both are laid on a pack, in its own size, and leave the pack itself as it is.

const shadow = new THREE.PlaneGeometry(PACK_W * 2.3, PACK_H * 1.8), light = new THREE.PlaneGeometry(PACK_W * 3, PACK_H * 2.6);
const AT = 'varying vec2 q;void main(){q=position.xy;gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}';

const dark = new THREE.ShaderMaterial({
  // A shadow is drawn right before its pack, and after those below, so it needs no depth.
  transparent: false, depthTest: false, depthWrite: false, uniforms: { uLift: { value: 0 }, uDark: { value: 1 } }, vertexShader: AT,
  blending: THREE.CustomBlending, blendSrc: THREE.ZeroFactor, blendDst: THREE.SrcColorFactor,
  fragmentShader: `uniform float uLift,uDark;varying vec2 q;void main(){vec2 b=abs(q)-vec2(${(PACK_W / 2 - 0.55).toFixed(2)},${(PACK_H / 2 - 0.55).toFixed(2)});float d=length(max(b,0.)),w=mix(.8,1.9,uLift);gl_FragColor=vec4(vec3(1.-uDark*mix(.72,.36,uLift)*exp(-d*d/(w*w))),1.);}`,
});

/** The shadow that a pack casts on whatever lies below it. */
export class Shadow {
  private mesh = new THREE.Mesh(shadow, dark);
  private lifted = 0;
  private dark = 1;

  constructor({ pack: { group } }: ShelfPack) {
    this.mesh.renderOrder = -1;
    this.mesh.frustumCulled = false;
    // All shadows share the material.
    this.mesh.onBeforeRender = () => {
      dark.uniforms.uLift.value = this.lifted;
      dark.uniforms.uDark.value = this.dark;
      dark.uniformsNeedUpdate = true;
    };
    group.add(this.mesh);
    this.lift(0);
  }

  /** by is 0 while the pack lies there and 1 while it's held up, and dark how much there is of the shadow. */
  lift(by: number, dark = 1) {
    this.lifted = by;
    this.dark = dark;
    this.mesh.position.set(0.18 + by * 0.9, -0.42 - by * 2.6, -0.6);
  }

  dispose() {
    this.mesh.removeFromParent();
  }
}

/** Draws nothing, and is only there so that the shader is made. */
export function unseenShadow() {
  const mesh = new THREE.Mesh(shadow, dark);
  mesh.visible = false;
  return mesh;
}

/** The light that leaks from the two ends of a pack near the ball. */
export class Leak {
  readonly u = { uLeak: { value: 0 }, uRise: { value: 0 }, uTurned: { value: 0 }, uDrawn: { value: 0 }, uTime: { value: 0 } };
  readonly mesh = new THREE.Mesh(light, new THREE.ShaderMaterial({
    // It only adds light: were the canvas to turn opaque below it, its edges would show.
    transparent: true, depthWrite: false, blending: THREE.CustomBlending, blendSrc: THREE.OneFactor, blendDst: THREE.OneFactor,
    blendSrcAlpha: THREE.ZeroFactor, blendDstAlpha: THREE.OneFactor, uniforms: this.u, vertexShader: AT,
    fragmentShader: /* glsl */ `
uniform float uLeak,uRise,uTurned,uDrawn,uTime; varying vec2 q;
void main(){
  vec2 half_=vec2(${(PACK_W / 2 - 0.1).toFixed(2)},${(PACK_H / 2).toFixed(2)}), b=abs(q)-half_; float d=length(max(b,0.));
  float on=smoothstep(.06,-.06,max(b.x,b.y)), side=q.y<0.?2.3:0.;
  vec3 gold=vec3(1.,.82,.46);
  // On the foil, towards its ends, with a faint sheen.
  float ends=exp(b.y/(1.1+3.4*uRise))*uLeak*.95+uRise*uRise*.8;
  float sheen=(fract(uTime*.55)*1.6-.3)*22.-11., s=(q.x+q.y*.35-sheen)/1.6;
  vec3 col=on*(mix(gold,vec3(1.,.97,.86),.55)*ends+vec3(.16)*exp(-s*s)*uLeak);
  // Past them it fans out in rays.
  float far=max(b.y,0.), u=q.x/(half_.x*(1.+far*.13));
  float rays=pow(.5+.5*sin(u*14.+side+sin(uTime*2.1+side)*.6),2.)*(.6+.4*sin(uTime*9.+u*9.+side*2.));
  col+=(1.-on)*step(0.,b.y)*gold*rays*smoothstep(1.,.86,abs(u))*exp(-far/(.9+1.9*uLeak+2.*uRise))*.75*max(uLeak,uRise);
  // And a little all around.
  col+=(1.-on)*gold*exp(-d*d*1.4)*.30*max(uLeak,uRise);
  // Once it has turned into light, only its outline is left of it.
  if(uTurned>0.){
    // It melts from the pack's outline into a flickering spindle.
    float melt=smoothstep(0.,.22,uDrawn), v=clamp(abs(q.y)/(half_.y*(1.+.12*melt)),0.,1.);
    float flicker=1.+melt*(.10*sin(q.y*1.7+uTime*31.)+.07*sin(q.y*3.9-uTime*47.));
    float wide=half_.x*mix(1.,pow(1.-v*v,.8)*1.12,melt)*flicker, x=abs(q.x)-wide, y=max(abs(q.y)-half_.y*(1.+.12*melt),0.);
    float off=length(vec2(max(x,0.),y)), soft=mix(.06,.55,melt);
    float core=smoothstep(soft,-soft,max(x,y>0.?y:-1.));
    vec3 rainbow=.5+.5*cos(6.283*(off*.45+q.y*.09-uTime*.9+vec3(0.,.33,.67)));
    // The leaking rays give way to it.
    col*=1.-uTurned*melt;
    col+=uTurned*(core*vec3(1.25,1.2,1.05)+(1.-core)*(mix(gold,rainbow,.6*melt+.2)*exp(-off*off*.8)*.75+vec3(1.,.95,.85)*exp(-off*off*7.)*.7));
  }
  gl_FragColor=vec4(col*smoothstep(${(PACK_H * 1.3).toFixed(1)},${(PACK_H).toFixed(1)},abs(q.y)),1.);
}`,
  }));

  constructor() {
    this.mesh.position.z = 1;
    this.mesh.renderOrder = 9;
    this.mesh.frustumCulled = false;
  }
}
