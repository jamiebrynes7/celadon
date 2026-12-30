import * as THREE from 'three';
import { PACK_H, PACK_W } from './size.ts';

const COLS = 96, ROWS = 56, STRIP_ROWS = 8;

// Every vertex is a function of (u, v, sheet side), so normals come from finite
// differences of the same function and stay right however the foil is bent.
const DEFORM = /* glsl */ `
uniform float uTear, uOpen;
attribute float aStrip;
varying float vBehind, vEdge;
varying vec2 vPackUv;
const vec2 SIZE = vec2(${PACK_W.toFixed(1)}, ${PACK_H.toFixed(1)});
float tearLine(float u){
  return .922 + .0035*sin(u*17.) + .0022*sin(u*61.+1.) + .0018*(fract(u*37.)-.5) + .0016*sin(u*151.);
}
float behind(float u){ return (uTear - u) * SIZE.x; }
float rim(float t){ t = clamp(t,0.,1.); return sqrt(1.-(1.-t)*(1.-t)); }
vec3 sheet(vec2 q, float side, float strip){
  float u = q.x, v = q.y;
  vec3 p = vec3((u-.5)*SIZE.x, (v-.5)*SIZE.y, 0.);
  float ends = smoothstep(.045,.17,v)*smoothstep(.045,.17,1.-v);
  float sides = rim(min(u,1.-u)/.085);
  float plump = ends*sides;
  float dents = .05*sin(u*9.+v*5.)*sin(v*13.-u*4.) + .03*sin(u*21.-v*17.);
  p.z = plump*(.42 + .16*sin(3.1416*u)*sin(3.1416*v) + dents);
  // Crimped ends are thin but never perfectly flat.
  p.z += (1.-ends)*.012;
  p.z *= side;
  p.z += (1.-ends)*.07*sin(u*6.3+1.)*(v>.5?1.:-1.);
  p.x *= 1. - .022*ends;
  float s = behind(u);
  if (strip < .5) {
    float o = smoothstep(0.,2.6,s)*uOpen*smoothstep(.66,.93,v)*pow(max(0.,sin(3.1416*u)),.6);
    p.z += side*o*(side > 0. ? .75 : .4);
    p.y -= o*(side > 0. ? .28 : .08);
  } else if (s > 0.) {
    float R = 1.15, maxA = 2.05, a = min(s/R, maxA), rest = max(0., s - R*maxA);
    float cx = R*sin(a) + rest*cos(a), cz = R*(1.-cos(a)) + rest*sin(a);
    float front = p.x + s;
    p.x = front - (cx - p.z*sin(a));
    p.z = cz + p.z*cos(a);
    p.y += .05*s*s*.6 + .12*s;
  }
  return p;
}`;

const FRAG = /* glsl */ `
uniform float uTear;
varying float vBehind, vEdge;
varying vec2 vPackUv;`;

function sheetGeometry(side: 1 | -1, strip: boolean) {
  const rows = strip ? STRIP_ROWS : ROWS, n = (COLS + 1) * (rows + 1);
  const pos = new Float32Array(n * 3), uv = new Float32Array(n * 2), st = new Float32Array(n).fill(strip ? 1 : 0), idx: number[] = [];
  for (let j = 0, k = 0; j <= rows; j++) for (let i = 0; i <= COLS; i++, k++) {
    uv[k * 2] = i / COLS; uv[k * 2 + 1] = j / rows;
    pos[k * 3 + 2] = side;
    if (i < COLS && j < rows) {
      const a = k, b = k + 1, c = k + COLS + 1, d = c + 1;
      side > 0 ? idx.push(a, b, d, a, d, c) : idx.push(a, d, b, a, c, d);
    }
  }
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.BufferAttribute(pos, 3));
  g.setAttribute('normal', new THREE.BufferAttribute(new Float32Array(n * 3), 3));
  g.setAttribute('uv', new THREE.BufferAttribute(uv, 2));
  g.setAttribute('aStrip', new THREE.BufferAttribute(st, 1));
  g.setIndex(idx);
  return g;
}

const sheets = ([1, -1] as const).flatMap((side) => [false, true].map((strip) => ({ side, strip, geometry: sheetGeometry(side, strip) })));

export class Pack {
  group = new THREE.Group();
  body = new THREE.Group();
  strip = new THREE.Group();
  uniforms = { uTear: { value: 0 }, uOpen: { value: 1 } };
  /** True while cards are inside and the pack faces the camera. */
  layered = false;
  private mats: THREE.MeshStandardMaterial[] = [];
  private backs: THREE.Mesh[] = [];

  constructor(wrinkle: THREE.Texture) {
    for (const side of [1, -1] as const) {
      const mat = this.material(side, wrinkle);
      this.mats.push(mat);
      for (const { strip, geometry } of sheets.filter((s) => s.side === side)) {
        const m = new THREE.Mesh(geometry, mat);
        m.frustumCulled = false;
        // Back foil, then the cards, then the front foil over a cleared depth buffer:
        // the cards can never poke through the front, however the foil bends.
        m.renderOrder = side > 0 ? 6 : 0;
        if (side > 0 && !strip) m.onBeforeRender = (gl) => { if (this.layered) gl.clearDepth(); };
        if (side < 0) this.backs.push(m);
        (strip ? this.strip : this.body).add(m);
      }
    }
    this.group.add(this.body, this.strip);
  }

  setArt(front: THREE.Texture, back: THREE.Texture) {
    this.mats[0].map = front; this.mats[1].map = back;
    this.mats.forEach((m) => (m.needsUpdate = true));
  }

  /** Shows the pack as it looks once it is torn all the way across, or sealed again. */
  setTorn(torn: boolean) {
    this.uniforms.uTear.value = torn ? 1.06 : 0;
    this.strip.visible = !torn;
  }

  /** The back of a sealed pack that lies face up can't be seen, and leaving it out halves the cost. */
  set hasBack(has: boolean) {
    for (const m of this.backs) m.visible = has;
  }

  /** Packs of a higher order are drawn over those of a lower one. */
  set order(order: number) {
    // Three.js sorts by the innermost group.
    for (const g of [this.group, this.body, this.strip]) g.renderOrder = order;
  }

  /** The art isn't the pack's own, so it stays. */
  dispose() {
    this.mats.forEach((m) => m.dispose());
  }

  private material(side: 1 | -1, wrinkle: THREE.Texture) {
    const m = new THREE.MeshStandardMaterial({
      map: new THREE.Texture(), normalMap: wrinkle, normalScale: new THREE.Vector2(0.55, 0.55),
      side: THREE.DoubleSide, metalness: 1, roughness: 0.3, envMapIntensity: 1,
    });
    m.onBeforeCompile = (s) => {
      Object.assign(s.uniforms, this.uniforms);
      s.vertexShader = s.vertexShader
        .replace('#include <common>', `#include <common>\n${DEFORM}`)
        .replace('#include <uv_vertex>', `
          float tl = tearLine(uv.x);
          vec2 q = vec2(uv.x, aStrip > .5 ? mix(tl, 1., uv.y) : uv.y*tl);
          vec2 artUv = vec2(${side > 0 ? 'q.x' : '1.-q.x'}, q.y);
          vMapUv = artUv; vNormalMapUv = artUv;
          vPackUv = q; vBehind = behind(q.x); vEdge = abs(q.y - tl);`)
        .replace('#include <beginnormal_vertex>', `
          float side = position.z;
          vec3 P = sheet(q, side, aStrip);
          vec3 Pu = sheet(q + vec2(.004,0.), side, aStrip) - sheet(q - vec2(.004,0.), side, aStrip);
          vec3 Pv = sheet(q + vec2(0.,.004), side, aStrip) - sheet(q - vec2(0.,.004), side, aStrip);
          vec3 objectNormal = normalize(cross(Pu, Pv))*side;`)
        .replace('#include <begin_vertex>', 'vec3 transformed = P;');
      s.fragmentShader = s.fragmentShader
        .replace('#include <common>', `#include <common>\n${FRAG}`)
        .replace('#include <map_fragment>', `
          vec4 art = texture2D(map, vMapUv);
          float sat = max(art.r,max(art.g,art.b)) - min(art.r,min(art.g,art.b));
          float crimp = max(smoothstep(.052,.046,vPackUv.y), smoothstep(.948,.954,vPackUv.y));
          float bare = max(crimp, .0);
          float inside = gl_FrontFacing ? 0. : 1.;
          float torn = step(0.,vBehind)*smoothstep(.006,.0035,vEdge);
          vec3 foil = vec3(.86,.88,.9);
          diffuseColor.rgb = mix(art.rgb*1.25, max(art.rgb, foil*.62), bare*.6);
          diffuseColor.rgb = mix(diffuseColor.rgb, foil*.75, inside);
          diffuseColor.rgb = mix(diffuseColor.rgb, vec3(.95), torn);`)
        .replace('#include <roughnessmap_fragment>', 'float roughnessFactor = mix(mix(.3,.2,max(bare,inside)), .7, torn);')
        .replace('#include <metalnessmap_fragment>', 'float metalnessFactor = mix(mix(.5,.95,max(bare,inside)), .1, torn);');
    };
    m.customProgramCacheKey = () => `pack${side}`;
    return m;
  }
}
