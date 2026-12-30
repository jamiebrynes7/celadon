import * as THREE from 'three';
import { ease } from '../easing.ts';
import { CARD_H, CARD_W, light } from '../gl/card.ts';
import { foilPattern } from '../gl/foils.ts';
import { CELL_H, CELL_W, GUTTER, OUTER, PAGE_H, PAGE_W, RIM, STRIP } from './layout.ts';
import { BACKING, type PageArt } from './page-art.ts';
import { PER_PAGE } from './pages.ts';
import { BENT, type Leaf } from './turning.ts';

/** How far apart the leaves lie. */
const APART = 0.07;

const n = (x: number) => x.toFixed(3);

const VERT = /* glsl */ `
uniform float uRoot,uTip,uTwist,uLift;
varying vec2 sheet; varying vec3 toEye;
${BENT}
// The leaf's angle at a part of the way from the rings to the outer edge.
float angle(float w,float y){ return clamp(bent(uRoot,uTip,w)+uTwist*w*y/${n(PAGE_H / 2)},0.,${n(Math.PI)}); }
vec3 place(float along,float y){
  vec2 at=${n(GUTTER)}*vec2(cos(uRoot),sin(uRoot));
  for(int i=0;i<12;i++){ float a=angle((float(i)+.5)/12.*along/${n(PAGE_W)},y); at+=vec2(cos(a),sin(a))*along/12.; }
  return vec3(at.x,y,at.y);
}
void main(){
  float along=position.x, a=angle(along/${n(PAGE_W)},position.y);
  vec3 at=place(along,position.y), right=vec3(cos(a),0.,sin(a)), away=normalize(cross(right,place(along,position.y+.1)-at));
  at+=uLift*away;
  sheet=vec2(along,position.y+${n(PAGE_H / 2)});
  vec4 world=modelMatrix*vec4(at,1.);
  vec3 eye=(inverse(modelMatrix)*vec4(cameraPosition,1.)).xyz-at;
  // As seen from the sheet itself: along it, up, and away from it.
  toEye=vec3(dot(eye,right),dot(eye,cross(away,right)),dot(eye,away));
  gl_Position=projectionMatrix*viewMatrix*world;
}`;

const frag = (foil: string) => /* glsl */ `
uniform sampler2D map,uMask;
uniform float uSide,uHolo,uReady,uOut[${PER_PAGE}];
uniform vec2 uLight,uLean,uCast;
varying vec2 sheet; varying vec3 toEye;
${foil}
float bell(float x){ return exp(-x*x); }
float wave(vec2 p){ return sin(p.x*1.7+sin(p.y*1.1)*1.3)*sin(p.y*1.3+sin(p.x*.9)); }
void main(){
  // x runs to the right of whoever reads the page, which is uSide 1 for a front and -1 for a back.
  vec2 at=vec2(uSide>0.?sheet.x:${n(PAGE_W)}-sheet.x,sheet.y);
  vec3 col=texture2D(map,at/vec2(${n(PAGE_W)},${n(PAGE_H)})).rgb;
  vec3 v=normalize(toEye*vec3(uSide,1.,uSide));
  vec2 t=v.xy+uLight+uLean;

  vec2 cell=(at-vec2(uSide>0.?${n(STRIP)}:${n(OUTER)},${n(RIM)}))/vec2(${n(CELL_W)},${n(CELL_H)}), id=floor(cell), in_=fract(cell)-.5;
  bool pocket=id.x>=0.&&id.x<3.&&id.y>=0.&&id.y<3.;
  vec2 q=in_*vec2(${n(CELL_W)},${n(CELL_H)}), edge=vec2(${n(CELL_W / 2)},${n(CELL_H / 2)})-abs(q);
  vec3 backing=vec3(${new THREE.Color(BACKING).toArray().map(n).join()});
  if(pocket){
    int index=int(id.x+(2.-id.y)*3.+.5);
    col=mix(col,backing*.62,uOut[index]*step(abs(q.x),${n(CARD_W / 2 + 0.2)})*step(abs(q.y),${n(CARD_H / 2 + 0.2)}));
    if(uHolo>.5){
      vec2 uv=at/vec2(${n(PAGE_W)},${n(PAGE_H)}); float where_=texture2D(uMask,uv).r*(1.-uOut[index]);
      if(where_>.02){
        vec3 shine=foilLight(q/${n(CARD_W)},t+(id-1.)*.05,col)*where_;
        col=1.-(1.-col)*(1.-min(shine,1.));
      }
    }
  }
  col=mix(backing,col,uReady);

  // The film: every pocket bulges and lies a little differently, so the light runs over them one by one.
  float own=hash(id+floor(uSide)*3.7);
  vec2 slope=vec2(0.);
  if(pocket){
    vec2 r=q/vec2(${n(CELL_W / 2)},${n(CELL_H / 2)});
    slope=r*r*r*vec2(.16,.13)+vec2(wave(q*.6+own*9.),wave(q.yx*.5+own*5.))*.016+(own-.5)*.08;
  }
  vec2 lit=t+slope*2.;
  float across=dot(at/${n(PAGE_W)}-vec2(.5,.64),vec2(.80,-.60));
  float band=across*.9+dot(lit,vec2(1.25,-1.05));
  float glare=bell((band-.30)*4.6)*.075+bell((band-.47)*17.)*.07+bell((band+.42)*6.)*.04;
  // Welded seams, and the opening at the top of each pocket.
  if(pocket){
    float weld=min(edge.x,q.y>0.?9.:edge.y);
    col*=1.-.38*exp(-weld*weld*70.);
    glare+=bell((weld-.17)*26.)*(.035+.25*glare);
    float lip=q.y-${n(CELL_H / 2 - 0.42)};
    glare+=exp(-lip*lip*900.)*(.055+.9*glare);
    col*=1.-.16*smoothstep(.0,.03,lip)*exp(-lip*lip*20.);
    if(lip>0.) glare*=.35;
  } else glare*=.6;
  float facing=clamp(v.z,0.,1.);
  // The film mirrors more the flatter it is looked at.
  float flat_=1.-facing;
  glare+=.16*flat_*flat_*flat_;
  col=1.-(1.-col)*(1.-vec3(.93,.98,1.)*glare);
  col*=.50+.52*facing;
  // The shadow of a leaf that is turning above.
  col*=1.-uCast.y*(1.-smoothstep(uCast.x-2.5,uCast.x+2.5,sheet.x));
  // It gets darker towards the rings.
  col*=.72+.28*smoothstep(0.,2.6,sheet.x);
  gl_FragColor=vec4(col,1.);
  #include <colorspace_fragment>
}`;

const geometry = new THREE.PlaneGeometry(PAGE_W, PAGE_H, 28, 8).translate(PAGE_W / 2, 0, 0);
const blank = new THREE.DataTexture(new Uint8Array([0, 0, 0, 255]), 1, 1);
blank.needsUpdate = true;

/** A page on one side of a leaf. */
export class PageMesh {
  readonly mesh: THREE.Mesh<THREE.PlaneGeometry, THREE.ShaderMaterial>;
  private u;
  private art?: PageArt;

  constructor(foil: string, side: 1 | -1, lean: { value: THREE.Vector2 }) {
    this.u = {
      map: { value: blank as THREE.Texture }, uMask: { value: blank as THREE.Texture }, uHolo: { value: 0 }, uReady: { value: 0 }, uSide: { value: side },
      uRoot: { value: 0 }, uTip: { value: 0 }, uTwist: { value: 0 }, uLift: { value: 0 }, uCast: { value: new THREE.Vector2() }, uOut: { value: Array<number>(PER_PAGE).fill(0) },
      uLean: lean, ...light,
    };
    this.mesh = new THREE.Mesh(geometry, new THREE.ShaderMaterial({ uniforms: this.u, vertexShader: VERT, fragmentShader: frag(foilPattern(foil)), side: side > 0 ? THREE.FrontSide : THREE.BackSide }));
    this.mesh.frustumCulled = false;
  }

  /** Without art there is only the backing. */
  show(art: PageArt | undefined) {
    if (art === this.art) return;
    // A page that is painted anew changes at once, and one that wasn't there yet fades in.
    if (!this.art) this.u.uReady.value = 0;
    this.art = art;
    this.u.map.value = art?.map ?? blank;
    this.u.uMask.value = art?.mask ?? blank;
    this.u.uHolo.value = art?.mask ? 1 : 0;
    if (!art) this.u.uReady.value = 0;
  }

  /** Whether the card in a pocket is out of it. */
  takeOut(pocket: number, isOut: boolean) {
    this.u.uOut.value[pocket] = isOut ? 1 : 0;
  }

  /** depth is how many leaves lie above it, and cast the reach and strength of the shadow on it. */
  step(dt: number, { root, tip, twist }: Leaf, depth: number, cast: { reach: number; strength: number }) {
    const { u } = this;
    u.uRoot.value = root;
    u.uTwist.value = twist;
    u.uTip.value = tip.x;
    u.uLift.value = -depth * APART;
    u.uCast.value.set(cast.reach, cast.strength);
    if (this.art) u.uReady.value += (1 - u.uReady.value) * ease(9, dt);
  }

  dispose() {
    this.mesh.removeFromParent();
    this.mesh.material.dispose();
  }
}
