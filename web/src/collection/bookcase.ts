import * as THREE from 'three';
import { WOOD } from '../gl/wood.ts';
import { PLANK, type ShelfLayout } from './layout.ts';

/** How deep a board is, and how far the binders stand from its front edge, in world units. */
export const DEPTH = 5.4, INSET = 0.5;

/** A wooden bookcase, lit from above like the store's wall. It's wider than the screen. */
export class Bookcase {
  readonly group = new THREE.Group();
  private u = {
    uBoards: { value: new THREE.Vector2() }, uTall: { value: 1 }, uPitch: { value: 1 }, uHalf: { value: 1 },
  };
  private back = new THREE.Mesh(new THREE.PlaneGeometry(1, 1), new THREE.ShaderMaterial({ uniforms: this.u, vertexShader: PLACE, fragmentShader: BACK }));
  private boards = [0, 1].map(() => new THREE.Mesh(new THREE.BoxGeometry(1, 1, 1), new THREE.ShaderMaterial({ uniforms: this.u, vertexShader: PLACE, fragmentShader: PLANKS })));

  constructor() {
    this.back.renderOrder = -90;
    this.group.add(this.back, ...this.boards);
    for (const mesh of this.group.children) mesh.frustumCulled = false;
  }

  /** tall is how high a binder is. */
  place(view: { w: number; h: number }, { boards, pitch }: ShelfLayout, tall: number, middle: number) {
    const { u, back } = this, wide = view.w * 2;
    back.position.set(0, middle, -DEPTH + INSET);
    back.scale.set(wide, view.h * 1.6, 1);
    this.boards.forEach((board, i) => {
      board.visible = boards[i] !== undefined;
      if (!board.visible) return;
      board.position.set(0, boards[i] - PLANK / 2, INSET - DEPTH / 2);
      board.scale.set(wide, PLANK, DEPTH);
    });
    u.uBoards.value.set(boards[0], boards[1] ?? -99);
    u.uTall.value = tall;
    u.uPitch.value = pitch;
    u.uHalf.value = pitch * 6;
  }
}

const PLACE = /* glsl */ `
varying vec3 p; varying vec3 side;
void main(){
  // The bookcase's own space, so that the grain and the light stay with it.
  p=position*vec3(length(modelMatrix[0].xyz),length(modelMatrix[1].xyz),length(modelMatrix[2].xyz));
  p+=vec3(0.,modelMatrix[3].y,${(INSET - DEPTH / 2).toFixed(2)});
  side=normal;
  gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);
}`;

const SHELF = /* glsl */ `
uniform vec2 uBoards; uniform float uTall,uPitch,uHalf; varying vec3 p; varying vec3 side;
${WOOD}
// A lamp above each binder throws a scallop of light down the wall, like those in the store.
float lamp(vec2 q,float top){
  float w=uPitch*2.6, x=(fract(q.x/w+.5)-.5)*w/uTall*9., y=(top-q.y)/uTall*9.+1.4;
  if(y<0.) return 0.;
  float wide=1.7+y*.5;
  return exp(-x*x/(wide*wide))*exp(-y*.13)*smoothstep(0.,1.6,y);
}`;

const BACK = /* glsl */ `${SHELF}
void main(){
  // Upright planks.
  float plank=2.9, id=floor(p.x/plank), in_=fract(p.x/plank)-.5;
  vec3 col=wood(vec2(p.y,in_*plank),id*7.3);
  float gap=(.5-abs(in_))*plank*22.; col*=1.-.8*exp(-gap*gap);
  bool above=p.y>uBoards.x-.2; float floor_=above?uBoards.x:uBoards.y, top=floor_+uTall*1.22;
  float light=lamp(p.xy,top);
  col*=mix(vec3(.09,.11,.11),vec3(1.75,1.6,1.34),light);
  // Below a board it's dark, and behind the binders too.
  if(!above) col*=1.-.75*exp(-max(uBoards.x-p.y-.4,0.)*1.5);
  float in2=smoothstep(uHalf+.6,uHalf-.4,abs(p.x))*smoothstep(floor_+uTall*1.12,floor_+uTall*.95,p.y)*step(floor_-.2,p.y);
  col*=1.-.62*in2;
  if(p.y<floor_-.2) col*=.5;
  gl_FragColor=vec4(col,1.);
  #include <colorspace_fragment>
}`;

const PLANKS = /* glsl */ `${SHELF}
void main(){
  bool isTop=side.y>.5, isFront=side.z>.5;
  // Along the edge of a board the rings are nearly straight.
  vec3 col=wood(vec2(p.x*.3,(isFront?p.y*2.2:p.z*.7)+4.),3.1)*1.25;
  float along=(fract(p.x/(uPitch*2.6)+.5)-.5)*2.;
  float lit=.42+.75*exp(-along*along*2.6);
  if(isTop) col*=vec3(1.,.93,.82)*lit*mix(.18,1.1,smoothstep(${(INSET - 1.6).toFixed(2)},${INSET.toFixed(2)},p.z));
  else if(isFront){
    // The upper edge is worn and catches the light.
    float y=fract((p.y-uBoards.x)/${PLANK.toFixed(2)}+1.); if(p.y<uBoards.y+.01) y=fract((p.y-uBoards.y)/${PLANK.toFixed(2)}+1.);
    col*=vec3(1.05,.97,.86)*lit*(.72+.5*y)+vec3(.3,.24,.16)*smoothstep(.86,.97,y);
  } else col*=.1;
  gl_FragColor=vec4(col,1.);
  #include <colorspace_fragment>
}`;
