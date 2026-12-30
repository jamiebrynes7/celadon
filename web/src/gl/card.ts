import * as THREE from 'three';
import { Spring, ease } from '../easing.ts';
import { foilPattern } from './foils.ts';
import { CARD_H, CARD_W } from './size.ts';

export { CARD_H, CARD_W };
export const CARD_T = 0.05;
const RADIUS = 0.3;

const BEND = /* glsl */ `
uniform float uBend;
vec3 bend(vec3 p){ p.z -= uBend*p.x*p.x*.06; return p; }`;

const FACE_VERT = /* glsl */ `
${BEND}
varying vec2 vUv; varying vec3 vView;
void main(){
  vUv = uv;
  vec3 p = bend(position);
  // View direction in the card's own space: tilt, perspective and flips all fall out of it.
  vView = (inverse(modelMatrix)*vec4(cameraPosition,1.)).xyz - p;
  gl_Position = projectionMatrix*modelViewMatrix*vec4(p,1.);
}`;

const faceFrag = (foil: string) => /* glsl */ `
uniform sampler2D map, uMask;
uniform float uHolo, uDim;
uniform vec2 uLight;
varying vec2 vUv; varying vec3 vView;
${foil}
void main(){
  vec2 half_ = vec2(${(CARD_W / 2).toFixed(2)},${(CARD_H / 2).toFixed(2)});
  vec2 q = abs((vUv-.5)*2.*half_) - half_ + ${RADIUS.toFixed(2)};
  float d = length(max(q,0.)) + min(max(q.x,q.y),0.) - ${RADIUS.toFixed(2)};
  float alpha = clamp(.5 - d/max(fwidth(d),1e-4), 0., 1.);
  if (alpha < .01) discard;
  vec3 v = normalize(vView);
  vec2 t = v.xy + uLight;
  vec2 p = (vUv-.5)*vec2(1.,${(CARD_H / CARD_W).toFixed(3)});
  vec3 base = texture2D(map, vUv).rgb;
  vec3 col = base;
  if (uHolo > .0) {
    vec3 foil = foilLight(p, t, base)*texture2D(uMask, vUv).r;
    col = 1.-(1.-col)*(1.-min(foil,1.));
  }
  // Varnish: a soft highlight across the whole card.
  float gloss = exp(-pow((dot(p,normalize(vec2(1.,-.7))) + dot(t,vec2(1.3,-1.5)) - .55)*3.2,2.));
  col += gloss*.11*(1.-.5*col);
  col *= (.80 + .22*clamp(v.z,0.,1.))*uDim;
  gl_FragColor = vec4(col, alpha);
  #include <colorspace_fragment>
}`;

const EDGE_VERT = /* glsl */ `${BEND}
void main(){ gl_Position = projectionMatrix*modelViewMatrix*vec4(bend(position),1.); }`;

function edgeGeometry() {
  const pts: [number, number][] = [], cx = CARD_W / 2 - RADIUS, cy = CARD_H / 2 - RADIUS, r = RADIUS - 0.012;
  const corners = [[cx, cy, 0], [-cx, cy, 1], [-cx, -cy, 2], [cx, -cy, 3]];
  for (const [x, y, q] of corners) {
    for (let i = 0; i <= 5; i++) { const a = (q + i / 5) * Math.PI / 2; pts.push([x + Math.cos(a) * r, y + Math.sin(a) * r]); }
    // The long top and bottom edges need points of their own to follow a bend.
    if (q === 0 || q === 2) for (let i = 1; i < 10; i++) pts.push([x - Math.sign(x) * 2 * cx * i / 10, y + Math.sign(y) * r]);
  }
  const pos: number[] = [], idx: number[] = [], n = pts.length;
  pts.forEach(([x, y], i) => { pos.push(x, y, CARD_T / 2, x, y, -CARD_T / 2); const a = i * 2, b = ((i + 1) % n) * 2; idx.push(a, a + 1, b, b, a + 1, b + 1); });
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3)); g.setIndex(idx);
  return g;
}

const faceGeo = new THREE.PlaneGeometry(CARD_W, CARD_H, 14, 1).translate(0, 0, CARD_T / 2);
const backGeo = new THREE.PlaneGeometry(CARD_W, CARD_H, 14, 1).rotateY(Math.PI).translate(0, 0, -CARD_T / 2);
const edgeGeo = edgeGeometry();
const blank = new THREE.DataTexture(new Uint8Array([0, 0, 0, 255]), 1, 1); blank.needsUpdate = true;

/** Where the light on every card comes from. */
export const light = { uLight: { value: new THREE.Vector2() } };

function faceMaterial(foil: string, bend: { value: number }, dim: { value: number }) {
  return new THREE.ShaderMaterial({
    vertexShader: FACE_VERT, fragmentShader: faceFrag(foilPattern(foil)), transparent: false, alphaToCoverage: true,
    uniforms: { map: { value: blank }, uMask: { value: blank }, uHolo: { value: 0 }, uBend: bend, uDim: dim, ...light },
  });
}

/** A card that glides towards its target pose. */
export class Card {
  group = new THREE.Group();
  to = { x: 0, y: 0, z: 0, rx: 0, ry: 0, rz: 0, s: 1 };
  flip = new Spring(0, 0, 8.5, 0.62);
  bend = { value: 0 }; bendTo = 0; dim = { value: 1 };
  rate = 14; texture?: THREE.Texture; mask?: THREE.Texture;
  private face: THREE.ShaderMaterial;

  constructor(back: THREE.Texture, foil: string) {
    this.face = faceMaterial(foil, this.bend, this.dim);
    const b = faceMaterial(foil, this.bend, this.dim); b.uniforms.map.value = back;
    const e = new THREE.ShaderMaterial({ vertexShader: EDGE_VERT, fragmentShader: 'void main(){gl_FragColor=vec4(.80,.79,.74,1.);}', side: THREE.DoubleSide, uniforms: { uBend: this.bend } });
    this.group.add(new THREE.Mesh(faceGeo, this.face), new THREE.Mesh(backGeo, b), new THREE.Mesh(edgeGeo, e));
    this.group.children.forEach((m) => { m.frustumCulled = false; m.renderOrder = 3; });
  }
  setArt(t: THREE.Texture, mask?: THREE.Texture) {
    this.texture = t; this.mask = mask;
    this.face.uniforms.map.value = t; this.face.uniforms.uMask.value = mask ?? blank; this.face.uniforms.uHolo.value = mask ? 1 : 0;
  }
  /** Whether its back is out of view. Until then nothing may show what is on its face, and dim darkens the back too. */
  get showsFace() { return this.flip.to === 0 && Math.abs(this.flip.x) < Math.PI / 2; }
  snap() { const { to, group: g } = this; g.position.set(to.x, to.y, to.z); g.rotation.set(to.rx, to.ry + this.flip.x, to.rz); g.scale.setScalar(to.s); }
  step(dt: number) {
    const k = ease(this.rate, dt), { to, group: g } = this, f = this.flip.step(dt);
    g.position.x += (to.x - g.position.x) * k; g.position.y += (to.y - g.position.y) * k; g.position.z += (to.z - g.position.z) * k;
    this.rx += (to.rx - this.rx) * k; this.ry += (to.ry - this.ry) * k; this.rz += (to.rz - this.rz) * k;
    g.rotation.set(this.rx, this.ry + f, this.rz);
    g.scale.setScalar(g.scale.x + (to.s - g.scale.x) * k);
    this.bend.value += (this.bendTo - this.bend.value) * ease(12, dt);
  }
  private rx = 0; private ry = 0; private rz = 0;
  dispose() { this.texture?.dispose(); this.mask?.dispose(); this.group.children.forEach((m) => ((m as THREE.Mesh).material as THREE.Material).dispose()); }
}
