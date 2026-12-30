import * as THREE from 'three';
import { foilPattern } from './foils.ts';
import { TRAVEL } from './size.ts';

// Everything here is in the ball's own size: its radius is 1, and it lies on z = 0.

/** Half of the slit between the halves, the width of the gold rim, how high the halves stand, and how much the enamel bulges. */
const SLIT = 0.03, RIM = 0.072, TALL = 0.11, DOME = 0.27;
/** How far the straight edge of each half tips up as it slides away. */
const TIP = 0.3;
const HUB = 0.295;

/** One line around a shape: inset from its outline, at a height. enamel is how far it is inside an enamelled field, and negative on gold. */
type Row = { inset: number; z: number; enamel: number };
/** A side of an outline, walked with the shape on the left. */
type Side = { columns: number; at: (inset: number, part: number) => [number, number]; along: (inset: number, part: number) => [number, number] };

const dome = (x: number, y: number) => DOME * (1 - x * x - y * y);

/** Lays bands of rows over every side. Within a band the surface is smooth, and between two there is an edge. */
function surface(sides: Side[], bands: Row[][], lift: (x: number, y: number) => number, slope: (x: number, y: number) => [number, number]) {
  const position: number[] = [], normal: number[] = [], enamel: number[] = [], index: number[] = [];
  const v = new THREE.Vector3(), a = new THREE.Vector3(), b = new THREE.Vector3();
  for (const { columns, at, along } of sides) for (const rows of bands) {
    const start = position.length / 3;
    rows.forEach(({ inset, z, enamel: e }, j) => {
      const before = rows[Math.max(0, j - 1)], after = rows[Math.min(rows.length - 1, j + 1)], dInset = after.inset - before.inset, dz = after.z - before.z;
      for (let i = 0; i <= columns; i++) {
        const [x, y] = at(inset, i / columns), [tx, ty] = along(inset, i / columns), [gx, gy] = slope(x, y);
        position.push(x, y, z + lift(x, y));
        enamel.push(e);
        // Inwards is to the left of the way along.
        a.set(tx, ty, gx * tx + gy * ty);
        b.set(-ty * dInset, tx * dInset, dz + (gx * -ty + gy * tx) * dInset);
        v.crossVectors(a, b).normalize();
        normal.push(v.x, v.y, v.z);
        if (i === columns || j === rows.length - 1) continue;
        const k = start + j * (columns + 1) + i, up = k + columns + 1;
        index.push(k, k + 1, up + 1, k, up + 1, up);
      }
    });
  }
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(position, 3));
  g.setAttribute('normal', new THREE.Float32BufferAttribute(normal, 3));
  g.setAttribute('aEnamel', new THREE.Float32BufferAttribute(enamel, 1));
  g.setIndex(index);
  return g;
}

const steps = (n: number, make: (part: number) => Row) => Array.from({ length: n + 1 }, (_, i) => make(i / n));
/** A rounded rim of gold that starts at an inset. */
const bead = (from: number, wide: number, z: number, high: number) => steps(8, (part) => {
  const turn = part * Math.PI, inset = from + (wide / 2) * (1 - Math.cos(turn));
  return { inset, z: z + high * Math.sin(turn), enamel: Math.max(from - inset, inset - from - wide) };
});

function halfGeometry() {
  const angle = (inset: number) => Math.asin((SLIT + inset) / (1 - inset));
  const turn = (inset: number, part: number) => THREE.MathUtils.lerp(angle(inset), Math.PI - angle(inset), part);
  const sides: Side[] = [
    { columns: 28, at: (inset, part) => [Math.cos(angle(inset)) * (1 - inset) * (part * 2 - 1), SLIT + inset], along: () => [1, 0] },
    {
      columns: 72, at: (inset, part) => [Math.cos(turn(inset, part)) * (1 - inset), Math.sin(turn(inset, part)) * (1 - inset)],
      along: (inset, part) => [-Math.sin(turn(inset, part)), Math.cos(turn(inset, part))],
    },
  ];
  // The rows of enamel close in on the point that is furthest from the outline.
  const deepest = (1 - SLIT) / 2 - 1e-4;
  return surface(sides, [
    steps(1, (part) => ({ inset: 0, z: part * TALL, enamel: -RIM })),
    bead(0, RIM, TALL, 0.036),
    steps(12, (part) => {
      const inset = RIM + (deepest - RIM) * part ** 1.6;
      return { inset, z: TALL - 0.004 + 0.018 * (1 - Math.exp(-(inset - RIM) * 40)), enamel: inset - RIM };
    }),
  ], dome, (x, y) => [-2 * DOME * x, -2 * DOME * y]);
}

function hubGeometry() {
  const circle: Side = {
    columns: 64, at: (inset, part) => [Math.cos(part * Math.PI * 2) * (HUB - inset), Math.sin(part * Math.PI * 2) * (HUB - inset)],
    along: (_, part) => [-Math.sin(part * Math.PI * 2), Math.cos(part * Math.PI * 2)],
  };
  const field = (from: number, to: number, z: number, high: number) => steps(6, (part) => ({ inset: from + (to - from) * part, z: z + high * Math.sin((part * Math.PI) / 2), enamel: Math.min(part * (to - from), to === HUB ? 1 : (1 - part) * (to - from)) }));
  return surface([circle], [
    steps(1, (part) => ({ inset: 0, z: -0.16 + part * 0.2, enamel: -RIM })),
    bead(0, 0.07, 0.04, 0.032),
    field(0.07, 0.137, 0.036, 0.004),
    bead(0.137, 0.03, 0.04, 0.022),
    field(0.167, HUB, 0.042, 0.03),
  ], () => 0, () => [0, 0]);
}

/** What all parts of the ball share. */
const shared = {
  /** The light inside, and that of the button. */
  uLit: { value: 0 }, uButton: { value: 0 }, uTime: { value: 0 }, uOpen: { value: 0 }, uTilt: { value: new THREE.Vector2() },
  /** The light out of the slit, and out of the whole ball as it bursts. */
  uFan: { value: 0 }, uBurst: { value: 0 },
};

/** Gold with fields of enamel. */
function enamelled(colour: string, isHub: boolean) {
  const m = new THREE.MeshStandardMaterial({ color: colour, metalness: 1, roughness: 0.25 });
  m.onBeforeCompile = (s) => {
    Object.assign(s.uniforms, shared, { uGold: { value: new THREE.Color('#ffc84e') } });
    s.vertexShader = s.vertexShader
      .replace('#include <common>', '#include <common>\nattribute float aEnamel; varying float vEnamel; varying vec2 vAt;')
      .replace('#include <begin_vertex>', '#include <begin_vertex>\nvEnamel=aEnamel; vAt=position.xy;');
    s.fragmentShader = s.fragmentShader
      .replace('#include <common>', '#include <common>\nuniform vec3 uGold; uniform float uLit,uButton; varying float vEnamel; varying vec2 vAt; float isEnamel;')
      .replace('#include <map_fragment>', /* glsl */ `
        float soft=fwidth(vEnamel)*.8+1e-5;
        isEnamel=smoothstep(-soft,soft,vEnamel);
        diffuseColor.rgb=mix(uGold,diffuseColor.rgb*${isHub ? '1.25' : '(.95+.5*vAt.y)'},isEnamel);
        // The enamel lies a little below the gold.
        float groove=vEnamel/.007; diffuseColor.rgb*=1.-.6*exp(-groove*groove);`)
      .replace('#include <roughnessmap_fragment>', 'float roughnessFactor=mix(.3,.13,isEnamel);')
      .replace('#include <metalnessmap_fragment>', 'float metalnessFactor=mix(.92,.05,isEnamel);')
      .replace('#include <opaque_fragment>', isHub ? /* glsl */ `
        outgoingLight+=diffuseColor.rgb*vec3(.20,.17,.12);
        float d=length(vAt);
        outgoingLight+=uButton*(vec3(1.,.80,.36)*(1.1*smoothstep(.16,.10,d)+.55*smoothstep(${HUB.toFixed(3)},.1,d))+vec3(.5,.42,.2)*smoothstep(.09,.0,d));
        #include <opaque_fragment>` : /* glsl */ `
        // The warm light of the lamp above.
        outgoingLight+=diffuseColor.rgb*vec3(.20,.17,.12);
        // The light inside catches the straight edge, and wells up over it.
        float edge=vAt.y-${SLIT.toFixed(3)};
        outgoingLight+=uLit*vec3(1.,.56,.20)*(.95*exp(-edge*26.)+.34*exp(-edge*5.)*(.4+.6*isEnamel));
        outgoingLight+=uButton*vec3(1.,.62,.2)*.5*exp(-max(length(vAt)-${HUB.toFixed(2)},0.)*11.);
        #include <opaque_fragment>`);
  };
  m.customProgramCacheKey = () => `enamel ${isHub}`;
  return m;
}

const AT = 'varying vec2 q;void main(){q=position.xy;gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}';

/** What the pack lies on in the ball: a lining of foil, with the light below it. */
const BED = /* glsl */ `
uniform float uLit,uTime,uOpen; uniform vec2 uTilt; varying vec2 q;
${foilPattern('starlight')}
void main(){
  float r=length(q), soft=fwidth(r); vec2 t=uTilt+vec2(sin(uTime*.9),cos(uTime*.7))*.16;
  vec3 gold=vec3(.74,.47,.13)*(.55+.45*pow(.5+.5*cos(atan(q.y,q.x)*2.-1.2+t.x*3.),2.))*(1.-.35*r);
  vec3 col=gold*.85+foilLight(q*1.3+.5,t,vec3(.80,.66,.40))*.62;
  // The light wells up from the middle.
  col=col*(.35+.95*uLit)+vec3(1.,.80,.42)*uLit*exp(-r*r*3.4)*.75;
  float rim=smoothstep(.93-soft,.93,r); col=mix(col,vec3(.93,.68,.24)*(.7+.4*q.y),rim);
  col*=1.-.5*exp(-pow((r-.925)/.012,2.));
  // Through the slit of the shut ball only its light can be seen.
  col=mix(vec3(.045,.028,.012)+vec3(1.,.72,.32)*uLit,col,smoothstep(.02,.16,uOpen));
  gl_FragColor=vec4(col,1.);
  if(r>.985) discard;
}`;

/** Light fans out over the table, sideways through the slit and all around in the burst. */
const FAN = /* glsl */ `
uniform float uFan,uBurst,uOpen,uTime; varying vec2 q;
vec3 spectrum(float t){ return clamp(.5+.5*cos(6.28318*(t+vec3(0.,.33,.67))),0.,1.); }
void main(){
  float r=length(q), a=atan(q.y,abs(q.x)), side=q.x<0.?1.7:0.;
  float spread=.12+.42*min(uOpen,1.);
  float rays=pow(.5+.5*sin(a/spread*11.+side+sin(uTime*1.3+side)*.8),2.)*(.72+.28*sin(uTime*5.+a/spread*7.+side*3.));
  float slit=smoothstep(spread,spread*.55,abs(a))*rays*smoothstep(.55,1.,r)*exp(-max(r-.9,0.)*(3.4-1.5*uFan))*uFan;
  float b=atan(q.y,q.x), all=pow(.5+.5*sin(b*13.+uTime*.8)*sin(b*7.-uTime*.6),1.5)*exp(-max(r-.8,0.)*1.1)*uBurst;
  vec3 gold=vec3(1.,.80,.42), rainbow=mix(gold,spectrum(r*.55-uTime*.35+b*.32),.72);
  // In the slit the light stays gold, and has only a tint of the foil.
  vec3 col=mix(gold,rainbow,.45)*slit*.95+rainbow*all*1.3+gold*exp(-pow(r-1.,2.)*9.)*uFan*.12;
  gl_FragColor=vec4(col*smoothstep(2.6,1.7,r),1.);
}`;

/** The Poké Ball that catches packs: a badge of enamel and gold, whose halves slide apart over a lining of foil. */
export class Ball {
  readonly group = new THREE.Group();
  readonly u = shared;
  /** What turns as the ball wobbles, around the point where it touches the table. */
  private body = new THREE.Group();
  private halves = ['#c22a22', '#f0e3c3'].map((colour, i) => {
    const pivot = new THREE.Group(), side = new THREE.Group(), half = new THREE.Mesh(halfGeometry(), enamelled(colour, false));
    half.position.y = -1;
    pivot.add(half);
    side.add(pivot);
    side.rotation.z = i * Math.PI;
    return { side, pivot };
  });
  private hub = new THREE.Mesh(hubGeometry(), enamelled('#f0e3c3', true));

  constructor() {
    const bed = new THREE.Mesh(new THREE.CircleGeometry(1, 72), new THREE.ShaderMaterial({ uniforms: this.u, vertexShader: AT, fragmentShader: BED }));
    // Opaque, although it adds light: it is drawn before the halves and the packs, whatever they did to the depth.
    const fan = new THREE.Mesh(new THREE.PlaneGeometry(5.2, 5.2), new THREE.ShaderMaterial({
      transparent: false, depthTest: false, depthWrite: false, blending: THREE.AdditiveBlending, uniforms: this.u, vertexShader: AT, fragmentShader: FAN,
    }));
    bed.position.z = 0.01;
    fan.renderOrder = -2;
    bed.renderOrder = -1;
    this.hub.position.set(0, -1, TALL + DOME);
    this.halves[0].pivot.add(this.hub);
    this.body.add(bed, fan, ...this.halves.map(({ side }) => side));
    this.group.add(this.body);
    this.pose(0, 0);
  }

  /** Three.js sorts by the innermost group. */
  setOrder(order: number) {
    this.group.traverse((o) => { if (o instanceof THREE.Group) o.renderOrder = order; });
  }

  /** How far the halves are apart, and how far the ball has wobbled to a side, from -1 to 1. */
  pose(open: number, wobble: number) {
    shared.uOpen.value = open;
    for (const { pivot } of this.halves) {
      pivot.position.y = 1 + TRAVEL * open;
      pivot.rotation.x = -TIP * open;
    }
    // It rolls on its lower edge, and rocks.
    const angle = wobble * 0.2, low = 0.9;
    this.body.position.set(low * Math.sin(angle) + angle * 0.53, low * (Math.cos(angle) - 1), 0);
    this.body.rotation.set(0, angle * 0.8, -angle);
  }

  /** How far it has rolled to the side. */
  get shift() {
    return this.body.position.x;
  }
}
