import * as THREE from 'three';
import { ease, smooth } from '../easing.ts';
import { FONT } from '../font.ts';
import { PACK_H, PACK_W } from '../gl/size.ts';
import type { StoreLayout } from './layout.ts';
import { COIN, TICKET, type Icon } from './icons.ts';

/** How far behind the packs the wall is, in the packs' own size, and how far the pegs stick out before them. */
export const WALL = -5, TIP = 1.7;
const TAG_W = 5.9, TAG_H = 2.35;

/** The pegboard, lit from above each lane. It stays where it is, and what's on it scrolls. */
export class Wall {
  private u = {
    uScroll: { value: 0 }, uPitch: { value: 1 }, uSize: { value: 1 }, uFloor: { value: 0 },
    uRows: { value: new THREE.Vector2() },
  };
  readonly mesh = new THREE.Mesh(new THREE.PlaneGeometry(1, 1), new THREE.ShaderMaterial({
    uniforms: this.u,
    vertexShader: 'varying vec2 p;void main(){vec4 w=vec4(position,1.);p=vec2(position.x*length(modelMatrix[0].xyz),position.y*length(modelMatrix[1].xyz));gl_Position=projectionMatrix*modelViewMatrix*w;}',
    fragmentShader: /* glsl */ `
uniform float uScroll,uPitch,uSize,uFloor; uniform vec2 uRows; varying vec2 p;
float hash(vec2 p){ p=fract(p*vec2(123.34,456.21)); p+=dot(p,p+45.32); return fract(p.x*p.y); }
// A lamp above each peg throws a scallop of light down the wall.
float lamp(vec2 q,float peg){
  float x=(fract(q.x/uPitch+.5)-.5)*uPitch/uSize, y=(peg-q.y)/uSize+4.2;
  if(y<0.) return 0.;
  float wide=1.5+y*.42;
  return exp(-x*x/(wide*wide))*exp(-y*.105)*smoothstep(0.,1.6,y);
}
void main(){
  vec2 q=vec2(p.x+uScroll,p.y);
  float light=lamp(q,uRows.x); if(uRows.y>-90.) light=max(light,lamp(q,uRows.y));
  // Holes in a square grid, that line up with the pegs. Their lower lip catches the light.
  float grid=uPitch/max(1.,floor(uPitch/uSize/1.15+.5)); vec2 h=(fract(vec2(q.x,q.y-uRows.x)/grid+.5)-.5)*grid/uSize;
  float d=length(h), aa=fwidth(d)*1.2+1e-4, hole=1.-smoothstep(.17-aa,.17+aa,d);
  float lip=smoothstep(.11+aa,.19,d)*(1.-smoothstep(.19,.25+aa,d))*(.5-h.y*3.);
  vec3 dark=vec3(.052,.128,.112), board=mix(dark,vec3(.30,.60,.51),light);
  board*=.985+.03*hash(floor(q*24.));
  vec3 col=mix(board,board*.16,hole)+board*lip*.42;
  // The edge between two boards, every third peg.
  float bay=uPitch*3., b=abs(fract((q.x+uPitch*.5)/bay+.5)-.5)*bay/uSize;
  col*=1.-.55*(1.-smoothstep(.05,.09+aa,b)); col+=board*.35*(1.-smoothstep(.03,.06,abs(b-.13)));
  // It gets darker towards the floor.
  col*=mix(1.,smoothstep(uFloor-1.,uFloor+4.,q.y)*.75+.25,.8);
  gl_FragColor=vec4(col,1.);
}` }));

  constructor() {
    this.mesh.frustumCulled = false;
    this.mesh.renderOrder = -90;
  }

  place(view: { w: number; h: number }, { s, pitch, pegs }: Pick<StoreLayout, 's' | 'pitch' | 'pegs'>, scroll: number, middle: number) {
    const { u, mesh } = this;
    mesh.position.set(0, middle, WALL * s);
    mesh.scale.set(view.w * 1.8, view.h * 1.5, 1);
    u.uScroll.value = scroll;
    u.uPitch.value = pitch;
    u.uSize.value = s;
    u.uFloor.value = -view.h / 2;
    u.uRows.value.set(pegs[0] - middle, (pegs[1] ?? -99) - middle);
  }
}

const wire = (points: [number, number, number][], thick: number) => new THREE.TubeGeometry(
  new THREE.CatmullRomCurve3(points.map((p) => new THREE.Vector3(...p)), false, 'catmullrom', 0.12), 28, thick, 10,
);
const pegGeometry = wire([[0, 0, WALL], [0, 0, 0], [0, 0, TIP - 0.45], [0, 0.18, TIP - 0.08], [0, 0.6, TIP]], 0.13);
const holderGeometry = wire([[0, 0.95, WALL], [0, 0.95, 0], [0, 0.95, TIP - 0.15]], 0.085);
const tagGeometry = new THREE.PlaneGeometry(TAG_W, TAG_H);
const shadowGeometry = new THREE.PlaneGeometry(PACK_W * 1.7, PACK_H * 1.45);
const chrome = new THREE.MeshStandardMaterial({ color: 0xdfe6ea, metalness: 1, roughness: 0.22 });

/** What a tag says below the set's name. A number is the price in coins. */
export type Label = number | 'gift' | 'coming';

/** A chrome peg with the holder of its price tag. Its parts are placed from where a pack hangs. */
export class Peg {
  readonly group = new THREE.Group();
  private tag: THREE.Mesh<THREE.PlaneGeometry, THREE.MeshBasicMaterial>;
  private shadow = new THREE.Mesh(shadowGeometry, new THREE.ShaderMaterial({
    transparent: true, depthWrite: false, uniforms: { uDark: { value: 1 } },
    vertexShader: 'varying vec2 q;void main(){q=(uv-.5)*vec2(1.7,1.45);gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}',
    fragmentShader: 'uniform float uDark;varying vec2 q;void main(){vec2 b=abs(q)-vec2(.36,.38);float d=length(max(b,0.));gl_FragColor=vec4(0.,.012,.012,uDark*0.72*exp(-d*d*90.));}',
  }));

  private name: string;
  /** How far the tag has turned over to its next label, from 0 to 1. */
  private turned = 1;
  private next?: THREE.Texture;

  /** what hangs on it. */
  constructor(name: string, what: THREE.Group, label: Label) {
    this.name = name;
    this.tag = new THREE.Mesh(tagGeometry, new THREE.MeshBasicMaterial({ map: drawTag(name, label), transparent: true }));
    this.tag.position.set(0, 0.95 + TAG_H / 2 - 0.35, TIP);
    this.shadow.position.set(0.5, 0, WALL + 0.12);
    this.shapeShadow(label === 'coming');
    this.group.add(what, new THREE.Mesh(pegGeometry, chrome), new THREE.Mesh(holderGeometry, chrome), this.shadow, this.tag);
  }

  /** A hanger is smaller than a pack, and so is its shadow. */
  private shapeShadow(ofHanger: boolean) {
    const { scale, position } = this.shadow;
    if (ofHanger) scale.set(0.8, 0.62, 1);
    else scale.setScalar(1);
    position.y = (-PACK_H / 2 - 0.9) * scale.y;
  }

  /** The tag turns over, and says something else. */
  relabel(label: Label) {
    this.next?.dispose();
    this.next = drawTag(this.name, label);
    this.turned = 0;
  }

  /** The tag swings along with the pack, a little. shown is how much of it is there. The shadow is gone while the peg is bare. */
  step(dt: number, swing: number, shown: number, isBare: boolean) {
    const { tag } = this, dark = this.shadow.material.uniforms.uDark;
    dark.value += ((isBare ? 0 : 1) - dark.value) * ease(isBare ? 9 : 5, dt);
    // After a hanger come packs, never the other way round.
    if (isBare) this.shapeShadow(false);
    tag.material.opacity = shown;
    tag.visible = shown > 0.01;
    tag.rotation.z = swing * 0.35;
    if (this.turned === 1) return;
    this.turned = Math.min(1, this.turned + dt / 0.5);
    // It is edge-on halfway, where the new label takes the old one's place.
    const turn = smooth(0, 1, this.turned);
    if (turn >= 0.5 && this.next) {
      tag.material.map?.dispose();
      tag.material.map = this.next;
      this.next = undefined;
    }
    tag.rotation.x = (turn < 0.5 ? turn : turn - 1) * Math.PI;
  }

  dispose() {
    this.next?.dispose();
    this.tag.material.map?.dispose();
    this.tag.material.dispose();
    this.shadow.material.dispose();
    this.group.removeFromParent();
  }
}

/** A paper label in a clear holder. */
function drawTag(name: string, label: Label) {
  const k = 100, canvas = document.createElement('canvas'), W = canvas.width = TAG_W * k, H = canvas.height = TAG_H * k;
  const c = canvas.getContext('2d')!, isOn = label !== 'coming';
  c.fillStyle = isOn ? '#fbf8ee' : '#9fb0aa';
  c.beginPath();
  c.roundRect(6, 6, W - 12, H - 12, 16);
  c.fill();
  c.strokeStyle = '#ffffff';
  c.lineWidth = 5;
  c.stroke();
  c.textAlign = 'center';
  c.textBaseline = 'alphabetic';
  c.fillStyle = isOn ? '#17332c' : '#22342f';
  const size = isOn ? 74 : 72;
  c.font = `700 ${size}px ${FONT}`;
  c.fillText(name, W / 2, isOn ? 88 : H / 2 + 25, W - 60);
  if (isOn) {
    c.fillStyle = '#17332c22';
    c.fillRect(40, 112, W - 80, 3);
    c.fillStyle = '#17332c';
    if (label === 'gift') drawGift(c, W / 2, 197);
    else drawPrices(c, String(label), W / 2, 197);
  }
  const texture = new THREE.CanvasTexture(canvas);
  texture.colorSpace = THREE.SRGBColorSpace;
  texture.anisotropy = 8;
  return texture;
}

function drawGift(c: CanvasRenderingContext2D, x: number, baseline: number) {
  c.fillStyle = '#bf3a30';
  c.font = `700 84px ${FONT}`;
  c.fillText('Gift', x, baseline);
}

/** Writes "ticket 1 or coin 60" around x on a baseline. The gaps are between what is inked, because a 1 has more air around it than a 6. */
function drawPrices(c: CanvasRenderingContext2D, price: string, x: number, baseline: number) {
  const ICON = 80, BY_ICON = 20, BY_OR = 38, big = `700 84px ${FONT}`, small = `500 54px ${FONT}`;
  // An icon's picture has an empty edge, 1 of its 24 units wide.
  const edge = ICON / 24, icon = ICON - 2 * edge;
  c.textAlign = 'left';
  const ink = (text: string, font: string) => {
    c.font = font;
    const { actualBoundingBoxLeft: left, actualBoundingBoxRight: right, actualBoundingBoxAscent: tall } = c.measureText(text);
    return { text, font, left, wide: left + right, tall };
  };
  const one = ink('1', big), or = ink('or', small), coins = ink(price, big), middle = baseline - coins.tall / 2;
  let at = x - (2 * (icon + BY_ICON + BY_OR) + one.wide + or.wide + coins.wide) / 2;
  const write = ({ text, font, left, wide }: ReturnType<typeof ink>, gap: number) => {
    c.font = font;
    c.fillText(text, at + left, baseline);
    at += wide + gap;
  };
  const draw = (mark: Icon) => {
    stamp(c, mark, at - edge, middle - ICON / 2, ICON);
    at += icon + BY_ICON;
  };
  draw(TICKET);
  write(one, BY_OR);
  write(or, BY_OR);
  draw(COIN);
  write(coins, 0);
}

function stamp(c: CanvasRenderingContext2D, icon: Icon, x: number, y: number, size: number) {
  c.save();
  c.translate(x, y);
  c.scale(size / 24, size / 24);
  for (const { path, fill, stroke } of icon) {
    const shape = new Path2D(path);
    c.fillStyle = fill;
    c.fill(shape);
    if (!stroke) continue;
    c.strokeStyle = stroke;
    c.lineWidth = 1;
    c.stroke(shape);
  }
  c.restore();
}
