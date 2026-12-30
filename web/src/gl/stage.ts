import * as THREE from 'three';
import { ease } from '../easing.ts';

const rand = (a: number, b: number) => a + Math.random() * (b - a);

/** Full-screen backdrop: a coloured pool of light, faint shafts and drifting bokeh. */
export class Backdrop {
  tint = new THREE.Color(0.18, 0.42, 0.36); private now = this.tint.clone();
  dark = 0; flash = 0;
  private u = { uTint: { value: this.now }, uTime: { value: 0 }, uAspect: { value: 1 }, uTilt: { value: new THREE.Vector2() }, uDark: { value: 0 }, uFlash: { value: 0 } };
  mesh = new THREE.Mesh(new THREE.PlaneGeometry(2, 2), new THREE.ShaderMaterial({
    depthTest: false, depthWrite: false, uniforms: this.u,
    vertexShader: 'varying vec2 q;void main(){q=position.xy;gl_Position=vec4(position.xy,0.,1.);}',
    fragmentShader: /* glsl */ `
uniform vec3 uTint; uniform float uTime,uAspect,uDark,uFlash; uniform vec2 uTilt; varying vec2 q;
float hash(vec2 p){ p=fract(p*vec2(123.34,456.21)); p+=dot(p,p+45.32); return fract(p.x*p.y); }
float bokeh(vec2 p,float n,float seed){
  p*=n; vec2 id=floor(p),f=fract(p)-.5; float h=hash(id+seed);
  if(h<.55) return 0.;
  f-=(vec2(hash(id+seed+2.),hash(id+seed+5.))-.5)*.45;
  float r=.12+.13*hash(id+seed+9.),d=length(f);
  return smoothstep(r,r*.72,d)*(.55+.45*smoothstep(r*.55,r,d))*(.5+.5*sin(uTime*.35+h*50.));
}
// Four-pointed stars that come and go, like the ones printed on Base Set's foil.
float glints(vec2 p,float n,float seed){
  p*=n; vec2 id=floor(p),f=fract(p)-.5; float h=hash(id+seed);
  if(h<.8) return 0.;
  f-=(vec2(hash(id+seed+3.),hash(id+seed+6.))-.5)*.5;
  float arms=exp(-abs(f.x)*70.)*exp(-abs(f.y)*13.)+exp(-abs(f.y)*70.)*exp(-abs(f.x)*13.);
  return arms*pow(.5+.5*sin(uTime*(.3+h*.4)+h*90.),3.);
}
void main(){
  vec2 p=q*vec2(min(uAspect,1.),1./max(uAspect,1.)); if(uAspect<1.) p=vec2(q.x*uAspect,q.y);
  vec2 c=p-vec2(0.,.06);
  float pool=exp(-dot(c,c)*vec2(1.9,0.).x);
  vec3 col=mix(uTint*.10+vec3(.008,.014,.016),uTint*.72,pool*pool);
  float a=atan(p.x-uTilt.x*.3,1.55-p.y);
  float shafts=(.5+.5*sin(a*17.+uTime*.11))*(.5+.5*sin(a*29.-uTime*.17+1.))*smoothstep(-1.1,1.,p.y);
  col+=uTint*shafts*.035;
  float b=bokeh(p+uTilt*.10+vec2(uTime*.006,uTime*.004),2.6,1.)*.10+bokeh(p+uTilt*.18+vec2(-uTime*.008,uTime*.007),4.3,7.)*.075;
  col+=(uTint*1.3+.10)*b;
  col+=(uTint*.7+.25)*(glints(p+uTilt*.12,3.4,2.)*.55+glints(p+uTilt*.2,6.1,8.)*.35);
  // A floor shadow anchors whatever is floating in front.
  vec2 s=(p-vec2(-uTilt.x*.2,-.80))*vec2(1.5,7.); col*=1.-.45*exp(-dot(s,s));
  col*=1.-uDark*(.45+.4*(1.-pool));
  col+=(uTint*.6+vec3(.5,.46,.36))*uFlash*exp(-dot(c,c)*1.5);
  col*=1.-.30*smoothstep(.6,1.5,length(q));
  col+=(hash(gl_FragCoord.xy+fract(uTime))-.5)/190.;
  gl_FragColor=vec4(col,1.);
}` }));
  constructor() { this.mesh.renderOrder = -10; this.mesh.frustumCulled = false; }
  step(dt: number, time: number, aspect: number, tx: number, ty: number) {
    const u = this.u; this.now.lerp(this.tint, ease(2.6, dt)); this.flash *= Math.exp(-4.2 * dt);
    u.uTime.value = time; u.uAspect.value = aspect; u.uTilt.value.set(tx, ty); u.uFlash.value = this.flash;
    u.uDark.value += (this.dark - u.uDark.value) * ease(6, dt);
  }
}

/** One pool of soft additive points for dust and sparks. */
export class Sparks {
  private static N = 260; private static DUST = 46;
  private p = new Float32Array(Sparks.N * 3); private c = new Float32Array(Sparks.N * 3); private s = new Float32Array(Sparks.N);
  private item = Array.from({ length: Sparks.N }, () => ({ v: new THREE.Vector3(), life: 0, span: 1, size: 0, drag: 0, fall: 0, r: 1, g: 1, b: 1, seed: Math.random() * 9, to: undefined as THREE.Vector3 | undefined }));
  private next = Sparks.DUST;
  points: THREE.Points; private geo = new THREE.BufferGeometry(); private u = { uPx: { value: 1 } };
  constructor() {
    this.geo.setAttribute('position', new THREE.BufferAttribute(this.p, 3));
    this.geo.setAttribute('aColor', new THREE.BufferAttribute(this.c, 3));
    this.geo.setAttribute('aSize', new THREE.BufferAttribute(this.s, 1));
    this.points = new THREE.Points(this.geo, new THREE.ShaderMaterial({
      transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, uniforms: this.u,
      vertexShader: 'attribute vec3 aColor;attribute float aSize;uniform float uPx;varying vec3 k;void main(){k=aColor;vec4 m=modelViewMatrix*vec4(position,1.);gl_Position=projectionMatrix*m;gl_PointSize=aSize*uPx/-m.z;}',
      fragmentShader: 'varying vec3 k;void main(){vec2 q=gl_PointCoord*2.-1.;float r=dot(q,q);float star=exp(-abs(q.x*q.y)*60.)*.5;float g=exp(-r*7.)+star*exp(-r*4.);gl_FragColor=vec4(k*g*smoothstep(1.,.7,r),1.);}',
    }));
    this.points.frustumCulled = false; this.points.renderOrder = 20;
    for (let i = 0; i < Sparks.DUST; i++) this.p.set([rand(-9, 9), rand(-9, 9), rand(-7, 5)], i * 3);
  }
  resize(projectionScale: number) { this.u.uPx.value = projectionScale; }
  /** Sparks with a to are pulled there, also while it moves, and go out in it. */
  emit(n: number, at: () => [number, number, number], v: () => [number, number, number], colour: THREE.Color, o: { size?: number; span?: number; drag?: number; fall?: number; to?: THREE.Vector3 } = {}) {
    for (let k = 0; k < n; k++) {
      const i = this.next; this.next = i + 1 < Sparks.N ? i + 1 : Sparks.DUST;
      const it = this.item[i], w = Math.random() * 0.6;
      this.p.set(at(), i * 3); it.v.set(...v()); it.life = it.span = (o.span ?? 0.9) * rand(0.5, 1.2);
      it.size = (o.size ?? 0.5) * rand(0.4, 1.4); it.drag = o.drag ?? 2; it.fall = o.fall ?? 6; it.to = o.to;
      it.r = colour.r + (1 - colour.r) * w; it.g = colour.g + (1 - colour.g) * w; it.b = colour.b + (1 - colour.b) * w;
    }
  }
  step(dt: number, time: number, tint: THREE.Color) {
    const { p, c, s } = this;
    for (let i = 0; i < Sparks.N; i++) {
      const it = this.item[i], j = i * 3;
      if (i < Sparks.DUST) {
        p[j] += Math.sin(time * 0.3 + it.seed) * 0.12 * dt; p[j + 1] += (0.10 + it.seed * 0.02) * dt; if (p[j + 1] > 9) p[j + 1] = -9;
        const k = (0.5 + 0.5 * Math.sin(time * 0.9 + it.seed * 7)) * 0.30; s[i] = 0.22 + it.seed * 0.025;
        c[j] = (tint.r + 0.5) * k; c[j + 1] = (tint.g + 0.5) * k; c[j + 2] = (tint.b + 0.4) * k; continue;
      }
      if (it.life <= 0) { s[i] = 0; continue; }
      it.life -= dt; const f = Math.exp(-it.drag * dt); it.v.multiplyScalar(f); it.v.y -= it.fall * dt;
      if (it.to) this.pull(it, j, dt);
      p[j] += it.v.x * dt; p[j + 1] += it.v.y * dt; p[j + 2] += it.v.z * dt;
      const a = Math.max(0, it.life / it.span), k = Math.min(1, a * 1.8) * (0.7 + 0.3 * Math.sin(time * 30 + it.seed * 9));
      s[i] = it.size * (0.5 + 0.5 * a); c[j] = it.r * k; c[j + 1] = it.g * k; c[j + 2] = it.b * k;
    }
    for (const n of ['position', 'aColor', 'aSize']) this.geo.attributes[n].needsUpdate = true;
  }
  private pull({ v, to }: { v: THREE.Vector3; to?: THREE.Vector3 }, j: number, dt: number) {
    const { p } = this, x = to!.x - p[j], y = to!.y - p[j + 1], z = to!.z - p[j + 2], far = Math.hypot(x, y, z) + 0.02;
    v.x += (x / far) * 21 * dt; v.y += (y / far) * 21 * dt; v.z += (z / far) * 21 * dt;
    if (far < 0.5) this.item[j / 3].life = 0;
  }
}

/** Light escaping through the torn mouth of the pack. Sits between its two foil sheets. */
export class MouthLight {
  u = { uFrom: { value: 0 }, uTo: { value: 0 }, uK: { value: 0 }, uTime: { value: 0 }, uC: { value: new THREE.Color(1, 0.84, 0.52) } };
  mesh = new THREE.Mesh(new THREE.PlaneGeometry(9, 9), new THREE.ShaderMaterial({
    transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, uniforms: this.u,
    vertexShader: 'varying vec2 q;void main(){q=position.xy+vec2(0.,4.5);gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}',
    fragmentShader: `uniform float uFrom,uTo,uK,uTime;uniform vec3 uC;varying vec2 q;void main(){
      float sp=.25+q.y*.16;float x=smoothstep(uFrom-sp,uFrom+sp+.3,q.x)*smoothstep(uTo+sp,uTo-sp-.3,q.x);
      float a=q.x/(2.6+q.y);float rays=.62+.38*sin(a*31.+uTime*1.7)*sin(a*17.-uTime*1.1);
      float g=x*(exp(-q.y*1.05)*.95*rays+exp(-q.y*5.)*.6)*smoothstep(8.8,6.,q.y);gl_FragColor=vec4(uC*g*uK,1.);}`,
  }));
  constructor() { this.mesh.renderOrder = 10; this.mesh.frustumCulled = false; }
}

/** Glow, rays and shock ring behind the last card. */
export class Burst {
  u = { uT: { value: 9 }, uCharge: { value: 0 }, uC: { value: new THREE.Color() }, uK: { value: 1 }, uTime: { value: 0 } };
  mesh = new THREE.Mesh(new THREE.PlaneGeometry(36, 36), new THREE.ShaderMaterial({
    transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, uniforms: this.u,
    vertexShader: 'varying vec2 q;void main(){q=(uv-.5)*36.;gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}',
    fragmentShader: `uniform float uT,uCharge,uK,uTime;uniform vec3 uC;varying vec2 q;void main(){
      vec2 b=abs(q)-vec2(2.9,4.1);float d=length(max(b,0.))+min(max(b.x,b.y),0.);d=max(d,0.);
      float r=length(q),a=atan(q.y,q.x);
      float halo=exp(-d*mix(1.5,.75,uCharge))*(.22+.9*uCharge);
      float rays=pow(.5+.5*sin(a*9.+uTime*.25)*sin(a*5.-uTime*.18),1.6)+.35*pow(.5+.5*sin(a*23.-uTime*.3),4.);
      float on=smoothstep(0.,.12,uT)*mix(1.,.34,smoothstep(.25,2.,uT));
      float fan=rays*exp(-r*r*.012)*on*.8;
      float ring=exp(-pow((r-uT*26.)*.9,2.))*exp(-uT*4.)*step(0.,uT);
      vec3 c=mix(uC,vec3(1.,.95,.84),.35);
      gl_FragColor=vec4(c*(halo+fan*uK+ring*uK)*smoothstep(18.,11.,r),1.);}`,
  }));
  constructor() { this.mesh.position.set(0, 0.35, -3); this.mesh.renderOrder = -5; this.mesh.visible = false; }
}
