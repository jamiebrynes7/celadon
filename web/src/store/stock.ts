import * as THREE from 'three';
import { ease } from '../easing.ts';
import { PACK_H, PACK_W } from '../gl/size.ts';

/** How many packs hang behind the one in front, and how far apart. */
const BEHIND = 3;
export const STEP = 1.15;

// A pack in the shade: plain foil, because nobody knows its wrapper yet. A flat
// sheet will do, as little more than its edges ever shows. Real packs are the
// dearest thing to draw.
const geometry = new THREE.PlaneGeometry(PACK_W * 0.98, PACK_H).translate(0, -PACK_H / 2 + 0.3, 0);
const material = (uShade: { value: number }) => new THREE.ShaderMaterial({
  transparent: true, uniforms: { uShade },
  vertexShader: 'varying vec2 q;varying float x;void main(){q=uv;vec4 w=modelMatrix*vec4(position,1.);x=w.x;gl_Position=projectionMatrix*viewMatrix*w;}',
  fragmentShader: /* glsl */ `
uniform float uShade; varying vec2 q; varying float x;
void main(){
  float side=min(q.x,1.-q.x), end=min(q.y,1.-q.y);
  float crimp=1.-smoothstep(.044,.05,end), ridge=.5+.5*sin(q.x*400.);
  float bulge=smoothstep(0.,.10,side);
  vec3 foil=vec3(.10,.15,.17)*(.55+.45*bulge)+vec3(.16,.20,.22)*exp(-pow((side-.035)*46.,2.));
  foil+=vec3(.07,.09,.10)*pow(.5+.5*sin(q.x*9.+q.y*5.+x*.8),4.);
  foil=mix(foil,vec3(.13,.16,.17)+vec3(.26,.29,.30)*ridge,crimp);
  gl_FragColor=vec4(foil,uShade);
}`,
});
const dark = material({ value: 1 });

/** The packs behind the one in front. There are always as many. */
export class Stock {
  readonly group = new THREE.Group();
  /** How far the packs still have to move up after the front one was taken, in places. */
  private behind = 0;
  private lean = Array.from({ length: BEHIND }, (_, i) => (i % 2 ? -1 : 1) * (0.034 + Math.random() * 0.03));

  /** Seconds until new stock comes. */
  private wait: number;

  /** New stock comes through the wall after wait seconds. Without it, the packs hang there already. */
  constructor(wait?: number) {
    this.wait = wait ?? 0;
    if (wait !== undefined) this.behind = 4;
    this.group.add(...this.lean.map(() => new THREE.Mesh(geometry, dark)));
  }

  /** The next pack came forward, so the others move up. */
  moveUp() {
    this.behind = 1;
  }

  get isThere() {
    return this.wait <= 0;
  }

  step(dt: number, swing: number) {
    this.wait -= dt;
    if (this.wait <= 0) this.behind *= 1 - ease(4.5, dt);
    this.group.children.forEach((sheet, i) => {
      sheet.position.set(this.lean[i] * 3, 0, -STEP * (i + 1 + this.behind));
      // They hang from the same peg, each a little askew, and swing less the further back they are.
      sheet.rotation.z = this.lean[i] + swing * (0.75 - i * 0.2);
    });
  }
}

/** The shade that a pack comes out of as it moves to the front. */
export class Shade {
  private uShade = { value: 1 };
  readonly mesh = new THREE.Mesh(geometry, material(this.uShade));

  constructor() {
    this.mesh.position.set(0, PACK_H / 2 - 0.3, 0.75);
    this.mesh.renderOrder = 8;
  }

  /** Returns whether it's gone. */
  step(dt: number) {
    this.uShade.value *= 1 - ease(5, dt);
    return this.uShade.value < 0.01;
  }

  dispose() {
    this.mesh.removeFromParent();
    this.mesh.material.dispose();
  }
}
