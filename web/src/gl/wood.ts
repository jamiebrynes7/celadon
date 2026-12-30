/** The wood of the bookcase and the table: `vec3 wood(vec2 q, float seed)`, in linear light, for a plank of its own per seed. */
export const WOOD = /* glsl */ `
float hash(vec2 p){ p=fract(p*vec2(123.34,456.21)); p+=dot(p,p+45.32); return fract(p.x*p.y); }
float noise(vec2 p){ vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f); return mix(mix(hash(i),hash(i+vec2(1.,0.)),f.x),mix(hash(i+vec2(0.,1.)),hash(i+vec2(1.,1.)),f.x),f.y); }
// A plank sawn out of a trunk, whose rings show as long arches. The grain runs along x, and y is 0 in its middle.
vec3 wood(vec2 q,float seed){
  float own=hash(vec2(seed,1.7)), deep=sin(q.x*.11+own*40.)*1.5+.5*sin(q.x*.047+own*17.);
  float across=q.y-(own-.5)*1.5+(noise(vec2(q.x*.22,seed))-.5)*.5;
  float r=(sqrt(across*across*1.8+deep*deep*.35+.02)+noise(q*vec2(.35,1.5)+seed)*.13)*5.5;
  // Every ring darkens slowly and ends at once. Where they are too fine to draw they blend.
  float f=fract(r), wide=fwidth(r)+1e-4, ring=smoothstep(.25,.93,f)*(1.-smoothstep(1.-min(wide*1.5,.4),1.,f));
  ring=mix(ring,.35,smoothstep(.25,.7,wide));
  float pores=smoothstep(.62,.85,noise(q*vec2(2.2,60.)+seed*3.))*.5+noise(q*vec2(.9,26.)+seed)*.3;
  vec3 col=mix(vec3(.235,.112,.052),vec3(.098,.041,.018),ring*.68);
  return col*(1.12-.42*pores)*(.82+.36*own);
}`;
