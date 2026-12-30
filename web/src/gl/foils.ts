// A foil pattern defines `vec3 foilLight(vec2 p, vec2 t, vec3 base)`: the light
// the foil adds at p on the card, seen and lit from t, over the printed colour.

// Base Set's printed starlight.
const STARLIGHT = /* glsl */ `
float hash(vec2 p){ p = fract(p*vec2(123.34,456.21)); p += dot(p,p+45.32); return fract(p.x*p.y); }
vec3 spectrum(float t){ return clamp(.5+.5*cos(6.28318*(t+vec3(0.,.33,.67))),0.,1.); }
// Each star is a facet that flashes at its own angle.
float stars(vec2 p, vec2 t, float scale, float seed, float size){
  vec2 g = p*scale, id = floor(g), f = fract(g)-.5;
  float h = hash(id+seed), h2 = hash(id+seed+7.3);
  if (h < .45) return 0.;
  f -= (vec2(h2, hash(id+seed+3.1))-.5)*.5;
  float r = length(f), arm = exp(-abs(f.x)*30./size)*exp(-abs(f.y)*7./size)+exp(-abs(f.y)*30./size)*exp(-abs(f.x)*7./size);
  float shape = exp(-r*r*160./(size*size)) + arm*step(.7,h);
  float a = h2*6.283;
  float flash = pow(.5+.5*cos(dot(t,vec2(cos(a),sin(a)))*16.+h*40.), 5.);
  return shape*flash;
}
vec3 foilLight(vec2 p, vec2 t, vec3 base){
  vec2 axis = normalize(vec2(1.,.55));
  float along = dot(p,axis);
  float glare = exp(-pow((along + dot(t,vec2(1.5,-1.3)))*2.6,2.));
  float glare2 = exp(-pow((along - .75 + dot(t,vec2(1.5,-1.3)))*4.,2.));
  vec3 rain = spectrum(along*1.15 + dot(t,vec2(2.1,1.5)));
  float streak = .7 + .6*hash(floor(vec2(p.x*34.,p.y*260.)));
  float lum = dot(base,vec3(.3,.59,.11));
  vec3 foil = rain*streak*(.10 + .85*glare + .5*glare2);
  foil *= .35 + 1.5*base + .25*lum;
  float st = stars(p,t,9.,1.,1.) + .8*stars(p,t,17.,5.,.9) + .6*stars(p,t,31.,9.,.8);
  return foil + mix(vec3(1.),rain,.45)*st*(.45+1.3*glare);
}`;

const FOILS: Record<string, string> = { starlight: STARLIGHT };

export const FOIL_NAMES = Object.keys(FOILS);

export function foilPattern(name: string) {
  if (!(name in FOILS)) console.warn(`unknown foil ${name}, using starlight`);
  return FOILS[name] ?? STARLIGHT;
}
