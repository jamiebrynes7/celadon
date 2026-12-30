import * as THREE from 'three';
import { TRAVEL } from '../gl/size.ts';
import { WOOD } from '../gl/wood.ts';
import { MIDDLE, type HomeLayout } from './layout.ts';

/** How far the table is below what the player holds. Packs lie on it at about z = 0. */
export const TABLE = -0.6;

const AT = 'varying vec2 p;void main(){p=position.xy*vec2(length(modelMatrix[0].xyz),length(modelMatrix[1].xyz));gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}';

/** The wooden table seen from above, lit by a lamp over the ball and one over the packs. It's wider than the screen. */
export class Table {
  readonly u = {
    uBall: { value: new THREE.Vector3() }, uPacks: { value: new THREE.Vector4() }, uApart: { value: 0 }, uShift: { value: 0 }, uLit: { value: 0 },
  };
  // Everything else is drawn over it, so it needs no depth.
  readonly mesh = new THREE.Mesh(new THREE.PlaneGeometry(1, 1), new THREE.ShaderMaterial({
    depthTest: false, depthWrite: false, uniforms: this.u, vertexShader: AT,
    fragmentShader: /* glsl */ `
uniform vec3 uBall; uniform vec4 uPacks; uniform float uApart,uShift,uLit; varying vec2 p;
${WOOD}
float pool(vec2 d){ return exp(-dot(d,d)); }
void main(){
  float plank=2.35, id=floor(p.x/plank+.5), in_=fract(p.x/plank+.5)-.5;
  vec3 col=wood(vec2(p.y+id*3.7,in_*plank),id*5.3+2.);
  float gap=(.5-abs(in_))*plank*26.; col*=1.-.8*exp(-gap*gap);
  // One edge of each plank catches the light.
  float lip=((in_+.5)*plank-.075)*30.; col*=1.+.55*exp(-lip*lip);
  float light=min(1.,.12+.62*pool((p-uBall.xy-vec2(0.,uBall.z*.25))/(uBall.z*vec2(1.55,1.7)))+.34*pool((p-uPacks.xy)/uPacks.zw));
  col*=mix(vec3(.10,.11,.11),vec3(1.6,1.45,1.2),light);
  // The shadow of the ball, whose halves may be apart, and its light.
  vec2 b=p-uBall.xy-vec2(uShift,0.); b.y=sign(b.y)*max(abs(b.y)-uApart,0.);
  float r=uBall.z, out_=length(b)-r, shade=max(length(b+vec2(-.03,.13)*r)-r*.98,0.)/(r*.17);
  col*=1.-.86*exp(-shade*shade);
  col*=1.+uLit*vec3(6.,3.9,1.7)*exp(-max(out_,0.)/(r*.42));
  gl_FragColor=vec4(col,1.);
  #include <colorspace_fragment>
}`,
  }));

  constructor() {
    this.mesh.frustumCulled = false;
  }

  place(view: { w: number; h: number }, { ball, packs }: HomeLayout) {
    const { mesh, u } = this;
    mesh.position.set(0, MIDDLE, TABLE);
    mesh.scale.set(view.w * 2, view.h * 1.5, 1);
    u.uBall.value.set(ball.x, ball.y - MIDDLE, ball.r);
    u.uPacks.value.set(packs.x, packs.y - MIDDLE, packs.w * 0.62, packs.h * 0.72);
  }
}

/** Darkens the room around the ball, and covers it for the opening. It lies over everything but the pack in the player's hand. */
export class Veil {
  readonly u = { uDark: { value: 0 }, uCover: { value: 0 }, uColour: { value: new THREE.Color() }, uR: { value: 1 }, uFar: { value: 1 } };
  // Not sorted among what is transparent, because it goes below the pack.
  readonly mesh = new THREE.Mesh(new THREE.PlaneGeometry(1, 1), new THREE.ShaderMaterial({
    transparent: false, depthTest: false, depthWrite: false, uniforms: this.u, vertexShader: AT,
    blending: THREE.CustomBlending, blendSrc: THREE.SrcAlphaFactor, blendDst: THREE.OneMinusSrcAlphaFactor,
    // Or the page would shine through the canvas where it's half dark.
    blendSrcAlpha: THREE.OneFactor, blendDstAlpha: THREE.OneMinusSrcAlphaFactor,
    fragmentShader: /* glsl */ `
uniform float uDark,uCover,uR,uFar; uniform vec3 uColour; varying vec2 p;
void main(){
  // What stays lit is as tall as the open ball.
  float r=length(vec2(p.x,max(abs(p.y)-uR*${TRAVEL.toFixed(2)},0.)))/uR;
  float dark=uDark*(.80*smoothstep(1.02,1.62,r)+.14*smoothstep(1.5,2.4,r));
  // It spreads from the ball.
  float cover=smoothstep(0.,1.,uCover*2.-length(p)/uFar*(1.-uCover)*1.4);
  float a=max(dark,cover);
  gl_FragColor=vec4(mix(vec3(.012,.022,.022),uColour,cover/max(a,1e-4)),a);
}`,
  }));

  constructor() {
    this.mesh.frustumCulled = false;
  }

  place(view: { w: number; h: number }, { ball }: HomeLayout) {
    const { mesh, u } = this;
    mesh.position.set(ball.x, ball.y, 0);
    mesh.scale.set(view.w * 2.4, view.h * 2.4, 1);
    u.uR.value = ball.r;
    u.uFar.value = Math.hypot(view.w, view.h) / 2;
  }

  step() {
    this.mesh.visible = this.u.uDark.value > 0.004 || this.u.uCover.value > 0.004;
  }
}
