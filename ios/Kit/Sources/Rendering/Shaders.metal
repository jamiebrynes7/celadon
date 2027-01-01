// The web game's shaders (web/src/gl), and the parts of Three.js's standard material that its wrapper uses. NOTICE.md has
// Three.js's notice. The structs are mirrored in Renderer.swift. Everything is in one file, so that it can also be compiled
// at run time.
#include <metal_stdlib>
using namespace metal;

struct Frame {
  float4x4 viewProjection;
  float4x4 environment; // from a direction in the world to one in the studio
  float4 eye;           // w is the width of a pixel of the web game, in those of the screen
  float4 light;         // xy is where the light on the cards comes from, z the time, w the pixels of a point of size 1
};

constant float2 PACK = float2(7.0, 11.6);
constant float2 CARD = float2(6.3, 8.8);
constant float RADIUS = 0.3;

constexpr sampler artSampler(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(4));
constexpr sampler tableSampler(filter::linear, address::clamp_to_edge);
constexpr sampler studioSampler(filter::linear, mip_filter::linear);

/// GLSL's smoothstep, which the web game also uses with the edges the other way round. Metal leaves that undefined.
static float smooth_(float a, float b, float x) { float t = saturate((x - a) / (b - a)); return t * t * (3.0 - 2.0 * t); }
static float square(float x) { return x * x; }
static float hash(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
/// Images are stored from the top, and the game counts from the bottom.
static float2 fromTop(float2 uv) { return float2(uv.x, 1.0 - uv.y); }
/// The canvas takes display values, and blends them as such. So does the layer, which has no sRGB format for that reason.
static float3 display(float3 c) { return select(pow(c, 0.41666) * 1.055 - 0.055, c * 12.92, c <= 0.0031308); }

// MARK: Cards

struct CardVertex { float4 position; float4 uv; };
struct CardLook {
  float4x4 model;
  float4 eye;  // the camera in the card's own space
  float4 look; // bend, dim, holo
};
struct FaceOut { float4 position [[position]]; float2 uv; float3 view; };

static float3 bend(float3 p, float by) { p.z -= by * p.x * p.x * 0.06; return p; }

vertex FaceOut face_vertex(uint i [[vertex_id]], const device CardVertex *v [[buffer(0)]], constant Frame &frame [[buffer(1)]], constant CardLook &card [[buffer(2)]]) {
  float3 p = bend(v[i].position.xyz, card.look.x);
  return { frame.viewProjection * card.model * float4(p, 1.0), v[i].uv.xy, card.eye.xyz - p };
}

static float3 spectrum(float t) { return saturate(0.5 + 0.5 * cos(6.28318 * (t + float3(0.0, 0.33, 0.67)))); }

static float stars(float2 p, float2 t, float scale, float seed, float size) {
  float2 g = p * scale, id = floor(g), f = fract(g) - 0.5;
  float h = hash(id + seed), h2 = hash(id + seed + 7.3);
  if (h < 0.45) return 0.0;
  f -= (float2(h2, hash(id + seed + 3.1)) - 0.5) * 0.5;
  float r = length(f), arm = exp(-abs(f.x) * 30.0 / size) * exp(-abs(f.y) * 7.0 / size) + exp(-abs(f.y) * 30.0 / size) * exp(-abs(f.x) * 7.0 / size);
  float shape = exp(-r * r * 160.0 / (size * size)) + arm * step(0.7, h);
  float a = h2 * 6.283;
  float flash = pow(0.5 + 0.5 * cos(dot(t, float2(cos(a), sin(a))) * 16.0 + h * 40.0), 5.0);
  return shape * flash;
}

static float3 starlight(float2 p, float2 t, float3 base) {
  float2 axis = normalize(float2(1.0, 0.55));
  float along = dot(p, axis);
  float glare = exp(-pow((along + dot(t, float2(1.5, -1.3))) * 2.6, 2.0));
  float glare2 = exp(-pow((along - 0.75 + dot(t, float2(1.5, -1.3))) * 4.0, 2.0));
  float3 rain = spectrum(along * 1.15 + dot(t, float2(2.1, 1.5)));
  float streak = 0.7 + 0.6 * hash(floor(float2(p.x * 34.0, p.y * 260.0)));
  float lum = dot(base, float3(0.3, 0.59, 0.11));
  float3 foil = rain * streak * (0.10 + 0.85 * glare + 0.5 * glare2);
  foil *= 0.35 + 1.5 * base + 0.25 * lum;
  float st = stars(p, t, 9.0, 1.0, 1.0) + 0.8 * stars(p, t, 17.0, 5.0, 0.9) + 0.6 * stars(p, t, 31.0, 9.0, 0.8);
  return foil + mix(float3(1.0), rain, 0.45) * st * (0.45 + 1.3 * glare);
}

fragment float4 face_fragment(FaceOut in [[stage_in]], constant Frame &frame [[buffer(1)]], constant CardLook &card [[buffer(2)]],
                              texture2d<float> art [[texture(0)]], texture2d<float> mask [[texture(1)]]) {
  float2 half_ = CARD / 2.0;
  float2 q = abs((in.uv - 0.5) * 2.0 * half_) - half_ + RADIUS;
  float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - RADIUS;
  float alpha = saturate(0.5 - d / max(fwidth(d), 1e-4));
  float3 base = art.sample(artSampler, fromTop(in.uv)).rgb;
  float foiled = mask.sample(artSampler, fromTop(in.uv)).r;
  if (alpha < 0.01) discard_fragment();
  float3 v = normalize(in.view);
  float2 t = v.xy + frame.light.xy;
  float2 p = (in.uv - 0.5) * float2(1.0, 1.397);
  float3 col = base;
  if (card.look.z > 0.0) {
    float3 foil = starlight(p, t, base) * foiled;
    col = 1.0 - (1.0 - col) * (1.0 - min(foil, 1.0));
  }
  // Varnish: a soft highlight across the whole card.
  float gloss = exp(-pow((dot(p, normalize(float2(1.0, -0.7))) + dot(t, float2(1.3, -1.5)) - 0.55) * 3.2, 2.0));
  col += gloss * 0.11 * (1.0 - 0.5 * col);
  col *= (0.80 + 0.22 * saturate(v.z)) * card.look.y;
  return float4(display(col), alpha);
}

vertex float4 edge_vertex(uint i [[vertex_id]], const device CardVertex *v [[buffer(0)]], constant Frame &frame [[buffer(1)]], constant CardLook &card [[buffer(2)]]) {
  return frame.viewProjection * card.model * float4(bend(v[i].position.xyz, card.look.x), 1.0);
}
fragment float4 edge_fragment() { return float4(0.80, 0.79, 0.74, 1.0); }

// MARK: The wrapper

struct SheetLook {
  float4x4 model;
  float4 look; // how far across it is torn: 0 or 1.06
};
struct SheetOut {
  float4 position [[position]];
  float2 artUv, packUv;
  float3 normal, view; // in the world. view goes to the camera
  float behind, edge;
};

static float tearLine(float u) {
  return 0.922 + 0.0035 * sin(u * 17.0) + 0.0022 * sin(u * 61.0 + 1.0) + 0.0018 * (fract(u * 37.0) - 0.5) + 0.0016 * sin(u * 151.0);
}
static float behindTear(float u, float tear) { return (tear - u) * PACK.x; }
static float rim(float t) { t = saturate(t); return sqrt(1.0 - (1.0 - t) * (1.0 - t)); }

static float3 sheet(float2 q, float side, float tear) {
  float u = q.x, v = q.y;
  float3 p = float3((u - 0.5) * PACK.x, (v - 0.5) * PACK.y, 0.0);
  float ends = smooth_(0.045, 0.17, v) * smooth_(0.045, 0.17, 1.0 - v);
  float sides = rim(min(u, 1.0 - u) / 0.085);
  float plump = ends * sides;
  float dents = 0.05 * sin(u * 9.0 + v * 5.0) * sin(v * 13.0 - u * 4.0) + 0.03 * sin(u * 21.0 - v * 17.0);
  p.z = plump * (0.42 + 0.16 * sin(3.1416 * u) * sin(3.1416 * v) + dents);
  p.z += (1.0 - ends) * 0.012;
  p.z *= side;
  p.z += (1.0 - ends) * 0.07 * sin(u * 6.3 + 1.0) * (v > 0.5 ? 1.0 : -1.0);
  p.x *= 1.0 - 0.022 * ends;
  // The mouth of a torn one gapes.
  float o = smooth_(0.0, 2.6, behindTear(u, tear)) * smooth_(0.66, 0.93, v) * pow(max(0.0, sin(3.1416 * u)), 0.6);
  p.z += side * o * (side > 0.0 ? 0.75 : 0.4);
  p.y -= o * (side > 0.0 ? 0.28 : 0.08);
  return p;
}

/// A vertex is only u, v, the side (1 or -1) and whether it is on the strip above the line where packs are torn.
vertex SheetOut sheet_vertex(uint i [[vertex_id]], const device float4 *v [[buffer(0)]], constant Frame &frame [[buffer(1)]], constant SheetLook &pack [[buffer(2)]]) {
  float4 at = v[i];
  float side = at.z, strip = at.w, tear = pack.look.x;
  float line = tearLine(at.x);
  float2 q = float2(at.x, strip > 0.5 ? mix(line, 1.0, at.y) : at.y * line);
  const float e = 0.004;
  float3 p = sheet(q, side, tear);
  float3 pu = sheet(q + float2(e, 0.0), side, tear) - sheet(q - float2(e, 0.0), side, tear);
  float3 pv = sheet(q + float2(0.0, e), side, tear) - sheet(q - float2(0.0, e), side, tear);
  float4 world = pack.model * float4(p, 1.0);
  SheetOut out;
  out.position = frame.viewProjection * world;
  out.artUv = float2(side > 0.0 ? q.x : 1.0 - q.x, q.y);
  out.packUv = q;
  // The scale is the same along every axis, so the model turns normals like anything else. Only a pack that is almost light is squeezed.
  out.normal = (pack.model * float4(normalize(cross(pu, pv)) * side, 0.0)).xyz;
  out.view = frame.eye.xyz - world.xyz;
  out.behind = behindTear(q.x, tear);
  out.edge = abs(q.y - line);
  return out;
}

/// Fdez-Agüera's multiple scattering, as in Three.js: what is reflected at once, plus what it takes a few bounces for.
static float3 scattered(float2 dfg, float3 f0) {
  float3 once = f0 * dfg.x + dfg.y;
  float lost = 1.0 - (dfg.x + dfg.y);
  float3 average = f0 + (1.0 - f0) * 0.047619;
  return once + once * average / (1.0 - lost * average) * lost;
}

/// What Three.js's standard material looks like in the studio. n0 is the surface's own normal, and n the one with its wrinkles.
static float3 reflected(constant Frame &frame, texturecube<float> studio, texture2d<float> dfgTable, float3 colour, float roughness, float metalness, float3 n0, float3 n, float3 v) {
  float3 dn = max(abs(dfdx(n0)), abs(dfdy(n0)));
  roughness = min(max(roughness, 0.045) + max(max(dn.x, dn.y), dn.z), 1.0);

  const float maxLod = 5.0;
  float r2 = roughness * roughness;
  float3 r = normalize(mix(reflect(-v, n), n, r2 * r2));
  float3 radiance = studio.sample(studioSampler, (frame.environment * float4(r, 0.0)).xyz, level(maxLod * roughness * (2.0 - roughness))).rgb;
  float3 irradiance = studio.sample(studioSampler, (frame.environment * float4(n, 0.0)).xyz, level(maxLod)).rgb;
  float2 dfg = dfgTable.sample(tableSampler, float2(roughness, saturate(dot(n, v)))).rg;
  float3 dielectric = scattered(dfg, float3(0.04)), metallic = scattered(dfg, colour);
  float3 diffuse = irradiance * colour * (1.0 - metalness) * (1.0 - dielectric);
  float3 specular = radiance * mix(dielectric, metallic, metalness);
  return diffuse + specular;
}

fragment float4 sheet_fragment(SheetOut in [[stage_in]], bool isFront [[front_facing]], constant Frame &frame [[buffer(1)]],
                               texture2d<float> map [[texture(0)]], texture2d<float> wrinkle [[texture(1)]],
                               texturecube<float> studio [[texture(2)]], texture2d<float> dfgTable [[texture(3)]]) {
  float3 art = map.sample(artSampler, fromTop(in.artUv)).rgb;
  float3 mapN = wrinkle.sample(artSampler, fromTop(in.artUv)).xyz * 2.0 - 1.0;
  float bare = max(smooth_(0.052, 0.046, in.packUv.y), smooth_(0.948, 0.954, in.packUv.y));
  float inside = isFront ? 0.0 : 1.0;
  float torn = step(0.0, in.behind) * smooth_(0.006, 0.0035, in.edge);
  const float3 foil = float3(0.86, 0.88, 0.9);
  float3 colour = mix(art * 1.25, max(art, foil * 0.62), bare * 0.6);
  colour = mix(colour, foil * 0.75, inside);
  colour = mix(colour, float3(0.95), torn);
  float roughness = mix(mix(0.3, 0.2, max(bare, inside)), 0.7, torn);
  float metalness = mix(mix(0.5, 0.95, max(bare, inside)), 0.1, torn);

  float faces = isFront ? 1.0 : -1.0;
  float3 n0 = normalize(in.normal) * faces;
  // The frame of the normal map, from how the picture lies on screen. Metal's y goes down where WebGL's goes up.
  float3 q0 = dfdx(-in.view), q1 = -dfdy(-in.view);
  float2 st0 = dfdx(in.artUv), st1 = -dfdy(in.artUv);
  float3 q1perp = cross(q1, n0), q0perp = cross(n0, q0);
  float3 T = q1perp * st0.x + q0perp * st1.x, B = q1perp * st0.y + q0perp * st1.y;
  float det = max(dot(T, T), dot(B, B)), scale = det == 0.0 ? 0.0 : rsqrt(det);
  mapN.xy *= 0.55;
  float3 n = normalize((T * mapN.x + B * mapN.y) * scale * faces + n0 * mapN.z);

  return float4(display(reflected(frame, studio, dfgTable, colour, roughness, metalness, n0, n, normalize(in.view))), 1.0);
}

// MARK: The studio that the wrapper reflects

struct Softbox { float4 centre; float4 x; float4 y; float4 colour; }; // x and y are the sides' directions, with half the length in w

static float3 radiance(float3 d, constant Softbox *boxes, uint count, float3 walls) {
  float3 seen = walls;
  float nearest = 1e9;
  for (uint i = 0; i < count; i++) {
    float3 c = boxes[i].centre.xyz;
    float towards = dot(d, c);
    if (towards <= 0.0) continue;
    float t = dot(c, c) / towards;
    float3 h = d * t - c;
    if (t < nearest && abs(dot(h, boxes[i].x.xyz)) < boxes[i].x.w && abs(dot(h, boxes[i].y.xyz)) < boxes[i].y.w) { nearest = t; seen = boxes[i].colour.rgb; }
  }
  return seen;
}

static float3 cubeDirection(uint3 at, float size) {
  float2 st = (float2(at.xy) + 0.5) / size * 2.0 - 1.0;
  float s = st.x, t = st.y;
  switch (at.z) {
    case 0: return normalize(float3(1.0, -t, -s));
    case 1: return normalize(float3(-1.0, -t, s));
    case 2: return normalize(float3(s, 1.0, t));
    case 3: return normalize(float3(s, -1.0, -t));
    case 4: return normalize(float3(s, -t, 1.0));
    default: return normalize(float3(-s, -t, -1.0));
  }
}
static void basis(float3 n, thread float3 &x, thread float3 &y) {
  x = normalize(cross(abs(n.z) < 0.999 ? float3(0.0, 0.0, 1.0) : float3(1.0, 0.0, 0.0), n));
  y = cross(n, x);
}

/// Draws the studio, blurred by 0.02 radians.
kernel void studio_draw(uint3 at [[thread_position_in_grid]], texture2d_array<float, access::write> out [[texture(0)]],
                        constant Softbox *boxes [[buffer(0)]], constant uint &count [[buffer(1)]], constant float4 &walls [[buffer(2)]]) {
  float3 n = cubeDirection(at, out.get_width()), x, y, sum = 0.0;
  basis(n, x, y);
  const int samples = 96;
  for (int i = 0; i < samples; i++) {
    float theta = 0.02 * sqrt(-2.0 * log(1.0 - (i + 0.5) / samples * 0.98889)), phi = i * 2.39996322973;
    sum += radiance(normalize(n * cos(theta) + (x * cos(phi) + y * sin(phi)) * sin(theta)), boxes, count, walls.rgb);
  }
  out.write(float4(sum / samples, 1.0), at.xy, at.z);
}

static float2 hammersley(uint i, uint n) { return float2(float(i) / float(n), float(reverse_bits(i)) * 2.3283064365386963e-10); }

/// A sharp mip level: samples of the GGX lobe, each from the mip that covers what it stands for.
kernel void studio_sharp(uint3 at [[thread_position_in_grid]], texture2d_array<float, access::write> out [[texture(0)]], texturecube<float> source [[texture(1)]], constant float &roughness [[buffer(0)]]) {
  float3 n = cubeDirection(at, out.get_width()), x, y, sum = 0.0;
  if (roughness < 0.001) { out.write(source.sample(studioSampler, n, level(0.0)), at.xy, at.z); return; }
  basis(n, x, y);
  const uint samples = 256;
  float alpha = roughness * roughness, alpha2 = alpha * alpha, weight = 0.0;
  float bias = log2(float(source.get_width())) + 0.5 * log2(6.0 / (samples * alpha2)) + 0.5;
  for (uint i = 0; i < samples; i++) {
    float2 xi = hammersley(i, samples);
    float q = 1.0 / (1.0 - xi.x + alpha2 * xi.x), nl = (1.0 - xi.x - alpha2 * xi.x) * q;
    if (nl <= 0.0) continue;
    float phi = 2.0 * M_PI_F * xi.y, sine = 2.0 * alpha * sqrt(xi.x * (1.0 - xi.x)) * q;
    float3 l = n * nl + (x * cos(phi) + y * sin(phi)) * sine;
    sum += source.sample(studioSampler, l, level(max(log2(alpha2 * q) + bias, 0.0))).rgb * nl;
    weight += nl;
  }
  out.write(float4(sum / weight, 1.0), at.xy, at.z);
}

/// A rough one: all 16 by 16 texels of each face of a small mip, weighted by the lobe.
kernel void studio_rough(uint3 at [[thread_position_in_grid]], texture2d_array<float, access::write> out [[texture(0)]], texturecube<float> source [[texture(1)]], constant float &roughness [[buffer(0)]]) {
  float3 n = cubeDirection(at, out.get_width()), sum = 0.0;
  const uint size = 16;
  float alpha = roughness * roughness, alpha2 = alpha * alpha, total = 0.0, lod = log2(float(source.get_width()) / size);
  for (uint face = 0; face < 6; face++) for (uint j = 0; j < size; j++) for (uint i = 0; i < size; i++) {
    float2 uv = (float2(i, j) + 0.5) * 2.0 / size - 1.0;
    float3 l = cubeDirection(uint3(i, j, face), size);
    float nl = dot(n, l);
    if (nl <= 0.0) continue;
    float distance = rsqrt(1.0 + dot(uv, uv)), d = 1.0 + alpha2 + (alpha2 - 1.0) * nl;
    float weight = nl * distance * distance * distance / (d * d);
    sum += source.sample(studioSampler, l, level(lod)).rgb * weight;
    total += weight;
  }
  out.write(float4(sum / total, 1.0), at.xy, at.z);
}

/// How much of the light GGX reflects, as a scale and an offset of the colour head-on: by roughness across, and n·v down.
kernel void dfg_draw(uint2 at [[thread_position_in_grid]], texture2d<float, access::write> out [[texture(0)]]) {
  float2 uv = (float2(at) + 0.5) / float2(out.get_width(), out.get_height());
  float alpha = uv.x * uv.x, alpha2 = alpha * alpha, nv = uv.y;
  float3 v = float3(sqrt(1.0 - nv * nv), 0.0, nv);
  const uint samples = 4096;
  float2 sum = 0.0;
  for (uint i = 0; i < samples; i++) {
    float2 xi = hammersley(i, samples);
    float phi = 2.0 * M_PI_F * xi.x, c = sqrt((1.0 - xi.y) / (1.0 + (alpha2 - 1.0) * xi.y)), s = sqrt(1.0 - c * c);
    float3 h = float3(cos(phi) * s, sin(phi) * s, c);
    float vh = dot(v, h), nl = 2.0 * vh * h.z - v.z;
    if (nl <= 0.0) continue;
    vh = max(vh, 0.0);
    float visible = 0.5 / (nl * sqrt(nv * nv * (1.0 - alpha2) + alpha2) + nv * sqrt(nl * nl * (1.0 - alpha2) + alpha2));
    float share = visible * nl * vh * 4.0 / c, fresnel = pow(1.0 - vh, 5.0);
    sum += float2(1.0 - fresnel, fresnel) * share;
  }
  out.write(float4(sum / samples, 0.0, 1.0), at);
}

// MARK: Everything behind and around

/// Puts the depth back to the far end in the middle of a pass, which Metal has no command for.
vertex float4 screen_far(uint i [[vertex_id]]) { return float4(float2((i << 1) & 2, i & 2) * 2.0 - 1.0, 1.0, 1.0); }
fragment float4 nothing() { return float4(0.0); }

struct ScreenOut { float4 position [[position]]; float2 q; };
vertex ScreenOut screen_vertex(uint i [[vertex_id]]) {
  float2 q = float2((i << 1) & 2, i & 2) * 2.0 - 1.0;
  return { float4(q, 0.0, 1.0), q };
}

struct BackdropLook {
  float4 tint;
  float4 state; // time, aspect, dark, flash
  float4 tilt;
};

static float bokeh(float2 p, float n, float seed, float time) {
  p *= n; float2 id = floor(p), f = fract(p) - 0.5; float h = hash(id + seed);
  if (h < 0.55) return 0.0;
  f -= (float2(hash(id + seed + 2.0), hash(id + seed + 5.0)) - 0.5) * 0.45;
  float r = 0.12 + 0.13 * hash(id + seed + 9.0), d = length(f);
  return smooth_(r, r * 0.72, d) * (0.55 + 0.45 * smooth_(r * 0.55, r, d)) * (0.5 + 0.5 * sin(time * 0.35 + h * 50.0));
}
static float glints(float2 p, float n, float seed, float time) {
  p *= n; float2 id = floor(p), f = fract(p) - 0.5; float h = hash(id + seed);
  if (h < 0.8) return 0.0;
  f -= (float2(hash(id + seed + 3.0), hash(id + seed + 6.0)) - 0.5) * 0.5;
  float arms = exp(-abs(f.x) * 70.0) * exp(-abs(f.y) * 13.0) + exp(-abs(f.y) * 70.0) * exp(-abs(f.x) * 13.0);
  return arms * pow(0.5 + 0.5 * sin(time * (0.3 + h * 0.4) + h * 90.0), 3.0);
}
fragment float4 backdrop_fragment(ScreenOut in [[stage_in]], constant BackdropLook &look [[buffer(0)]]) {
  float3 tint = look.tint.rgb;
  float time = look.state.x, aspect = look.state.y, dark = look.state.z, flash = look.state.w;
  float2 tilt = look.tilt.xy, q = in.q;
  float2 p = q * float2(min(aspect, 1.0), 1.0 / max(aspect, 1.0)); if (aspect < 1.0) p = float2(q.x * aspect, q.y);
  float2 c = p - float2(0.0, 0.06);
  float pool = exp(-dot(c, c) * 1.9);
  float3 col = mix(tint * 0.10 + float3(0.008, 0.014, 0.016), tint * 0.72, pool * pool);
  float a = atan2(p.x - tilt.x * 0.3, 1.55 - p.y);
  float shafts = (0.5 + 0.5 * sin(a * 17.0 + time * 0.11)) * (0.5 + 0.5 * sin(a * 29.0 - time * 0.17 + 1.0)) * smooth_(-1.1, 1.0, p.y);
  col += tint * shafts * 0.035;
  float b = bokeh(p + tilt * 0.10 + float2(time * 0.006, time * 0.004), 2.6, 1.0, time) * 0.10 + bokeh(p + tilt * 0.18 + float2(-time * 0.008, time * 0.007), 4.3, 7.0, time) * 0.075;
  col += (tint * 1.3 + 0.10) * b;
  col += (tint * 0.7 + 0.25) * (glints(p + tilt * 0.12, 3.4, 2.0, time) * 0.55 + glints(p + tilt * 0.2, 6.1, 8.0, time) * 0.35);
  float2 s = (p - float2(-tilt.x * 0.2, -0.80)) * float2(1.5, 7.0); col *= 1.0 - 0.45 * exp(-dot(s, s));
  col *= 1.0 - dark * (0.45 + 0.4 * (1.0 - pool));
  col += (tint * 0.6 + float3(0.5, 0.46, 0.36)) * flash * exp(-dot(c, c) * 1.5);
  col *= 1.0 - 0.30 * smooth_(0.6, 1.5, length(q));
  col += (hash(in.position.xy + fract(time)) - 0.5) / 190.0;
  return float4(col, 1.0);
}

struct GlowLook {
  float4x4 model;
  float4 colour;
  float4 state; // mouth: from, to, strength, time. burst: t, charge, strength, time
};
struct GlowOut { float4 position [[position]]; float2 q; };
static float2 corner(uint i) { return float2(i & 1, i >> 1) - 0.5; }

vertex GlowOut mouth_vertex(uint i [[vertex_id]], constant Frame &frame [[buffer(1)]], constant GlowLook &glow [[buffer(2)]]) {
  float2 p = corner(i) * 9.0;
  return { frame.viewProjection * glow.model * float4(p, 0.0, 1.0), p + float2(0.0, 4.5) };
}
/// Light escaping through the torn mouth of the pack.
fragment float4 mouth_fragment(GlowOut in [[stage_in]], constant GlowLook &glow [[buffer(2)]]) {
  float from = glow.state.x, to = glow.state.y, k = glow.state.z, time = glow.state.w; float2 q = in.q;
  float sp = 0.25 + q.y * 0.16;
  float x = smooth_(from - sp, from + sp + 0.3, q.x) * smooth_(to + sp, to - sp - 0.3, q.x);
  float a = q.x / (2.6 + q.y);
  float rays = 0.62 + 0.38 * sin(a * 31.0 + time * 1.7) * sin(a * 17.0 - time * 1.1);
  float g = x * (exp(-q.y * 1.05) * 0.95 * rays + exp(-q.y * 5.0) * 0.6) * smooth_(8.8, 6.0, q.y);
  return float4(glow.colour.rgb * g * k, 1.0);
}

vertex GlowOut burst_vertex(uint i [[vertex_id]], constant Frame &frame [[buffer(1)]], constant GlowLook &glow [[buffer(2)]]) {
  float2 p = corner(i) * 36.0;
  return { frame.viewProjection * glow.model * float4(p, 0.0, 1.0), p };
}
/// Glow, rays and shock ring behind the last card.
fragment float4 burst_fragment(GlowOut in [[stage_in]], constant GlowLook &glow [[buffer(2)]]) {
  float t = glow.state.x, charge = glow.state.y, k = glow.state.z, time = glow.state.w; float2 q = in.q;
  float2 b = abs(q) - float2(2.9, 4.1); float d = max(length(max(b, 0.0)) + min(max(b.x, b.y), 0.0), 0.0);
  float r = length(q), a = atan2(q.y, q.x);
  float halo = exp(-d * mix(1.5, 0.75, charge)) * (0.22 + 0.9 * charge);
  float rays = pow(0.5 + 0.5 * sin(a * 9.0 + time * 0.25) * sin(a * 5.0 - time * 0.18), 1.6) + 0.35 * pow(0.5 + 0.5 * sin(a * 23.0 - time * 0.3), 4.0);
  float on = smooth_(0.0, 0.12, t) * mix(1.0, 0.34, smooth_(0.25, 2.0, t));
  float fan = rays * exp(-r * r * 0.012) * on * 0.8;
  float ring = exp(-pow((r - t * 26.0) * 0.9, 2.0)) * exp(-t * 4.0) * step(0.0, t);
  float3 c = mix(glow.colour.rgb, float3(1.0, 0.95, 0.84), 0.35);
  return float4(c * (halo + fan * k + ring * k) * smooth_(18.0, 11.0, r), 1.0);
}

// MARK: The table, the ball and their light on the packs

static float2 corner(uint i);

static float noise(float2 p) {
  float2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + float2(1.0, 0.0)), f.x), mix(hash(i + float2(0.0, 1.0)), hash(i + float2(1.0, 1.0)), f.x), f.y);
}
/// A plank sawn out of a trunk, whose rings show as long arches, in linear light (web/src/gl/wood.ts). The grain runs along
/// x, and y is 0 in its middle. Each seed has a plank of its own.
static float3 wood(float2 q, float seed) {
  float own = hash(float2(seed, 1.7)), deep = sin(q.x * 0.11 + own * 40.0) * 1.5 + 0.5 * sin(q.x * 0.047 + own * 17.0);
  float across = q.y - (own - 0.5) * 1.5 + (noise(float2(q.x * 0.22, seed)) - 0.5) * 0.5;
  float r = (sqrt(across * across * 1.8 + deep * deep * 0.35 + 0.02) + noise(q * float2(0.35, 1.5) + seed) * 0.13) * 5.5;
  // Every ring darkens slowly and ends at once. Where they are too fine to draw they blend.
  float f = fract(r), wide = fwidth(r) + 1e-4, ring = smooth_(0.25, 0.93, f) * (1.0 - smooth_(1.0 - min(wide * 1.5, 0.4), 1.0, f));
  ring = mix(ring, 0.35, smooth_(0.25, 0.7, wide));
  float pores = smooth_(0.62, 0.85, noise(q * float2(2.2, 60.0) + seed * 3.0)) * 0.5 + noise(q * float2(0.9, 26.0) + seed) * 0.3;
  float3 col = mix(float3(0.235, 0.112, 0.052), float3(0.098, 0.041, 0.018), ring * 0.68);
  return col * (1.12 - 0.42 * pores) * (0.82 + 0.36 * own);
}

/// A flat thing: the table, the veil, and what is laid on a pack or lies under the ball.
struct FlatLook {
  float4x4 model;
  float4 size;    // xy
  float4 a, b, c; // see each fragment
};
struct FlatOut { float4 position [[position]]; float2 p; };
vertex FlatOut flat_vertex(uint i [[vertex_id]], constant Frame &frame [[buffer(1)]], constant FlatLook &look [[buffer(2)]]) {
  float2 p = corner(i) * look.size.xy;
  return { frame.viewProjection * look.model * float4(p, 0.0, 1.0), p };
}

/// a is the ball and its radius, b the packs' middle and size, c how far the ball is open, has rolled, and shines.
fragment float4 table_fragment(FlatOut in [[stage_in]], constant FlatLook &look [[buffer(2)]]) {
  float2 p = in.p, ball = look.a.xy; float r = look.a.z, lit = look.c.z;
  float plank = 2.35, id = floor(p.x / plank + 0.5), in_ = fract(p.x / plank + 0.5) - 0.5;
  float3 col = wood(float2(p.y + id * 3.7, in_ * plank), id * 5.3 + 2.0);
  float gap = (0.5 - abs(in_)) * plank * 26.0; col *= 1.0 - 0.8 * exp(-gap * gap);
  // One edge of each plank catches the light.
  float lip = ((in_ + 0.5) * plank - 0.075) * 30.0; col *= 1.0 + 0.55 * exp(-lip * lip);
  float2 lamp = (p - ball - float2(0.0, r * 0.25)) / (r * float2(1.55, 1.7)), other = (p - look.b.xy) / look.b.zw;
  float light = min(1.0, 0.12 + 0.62 * exp(-dot(lamp, lamp)) + 0.34 * exp(-dot(other, other)));
  col *= mix(float3(0.10, 0.11, 0.11), float3(1.6, 1.45, 1.2), light);
  // The shadow of the ball, whose halves may be apart, and its light.
  float2 b = p - ball - float2(look.c.y, 0.0); b.y = sign(b.y) * max(abs(b.y) - look.c.x, 0.0);
  float out = length(b) - r, shade = max(length(b + float2(-0.03, 0.13) * r) - r * 0.98, 0.0) / (r * 0.17);
  col *= 1.0 - 0.86 * exp(-shade * shade);
  col *= 1.0 + lit * float3(6.0, 3.9, 1.7) * exp(-max(out, 0.0) / (r * 0.42));
  return float4(display(col), 1.0);
}

/// a is the colour, b the ball's radius, how far the corners are, how dark it is and how much is covered. c.x is how far the halves slide.
fragment float4 veil_fragment(FlatOut in [[stage_in]], constant FlatLook &look [[buffer(2)]]) {
  float2 p = in.p; float ball = look.b.x, covered = look.b.w;
  // What stays lit is as tall as the open ball.
  float r = length(float2(p.x, max(abs(p.y) - ball * look.c.x, 0.0))) / ball;
  float dark = look.b.z * (0.80 * smooth_(1.02, 1.62, r) + 0.14 * smooth_(1.5, 2.4, r));
  // It spreads from the ball.
  float cover = smooth_(0.0, 1.0, covered * 2.0 - length(p) / look.b.y * (1.0 - covered) * 1.4);
  float a = max(dark, cover);
  return float4(mix(float3(0.012, 0.022, 0.022), look.a.rgb, cover / max(a, 1e-4)), a);
}

/// The shadow that a pack casts on whatever lies below it, which is multiplied by this. a is its lift and how dark it is.
fragment float4 shadow_fragment(FlatOut in [[stage_in]], constant FlatLook &look [[buffer(2)]]) {
  float2 b = abs(in.p) - (PACK / 2.0 - 0.55); float d = length(max(b, 0.0)), w = mix(0.8, 1.9, look.a.x);
  return float4(float3(1.0 - look.a.y * mix(0.72, 0.36, look.a.x) * exp(-d * d / (w * w))), 1.0);
}

/// The light that leaks from the two ends of a pack near the ball, and into which it turns. a is how strongly it leaks, how far
/// it has risen, how far the pack has turned and how far it is drawn in. b.x is the time.
fragment float4 leak_fragment(FlatOut in [[stage_in]], constant FlatLook &look [[buffer(2)]]) {
  float leak = look.a.x, rise = look.a.y, turned = look.a.z, drawn = look.a.w, time = look.b.x; float2 q = in.p;
  float2 half_ = float2(PACK.x / 2.0 - 0.1, PACK.y / 2.0), b = abs(q) - half_; float d = length(max(b, 0.0));
  float on = smooth_(0.06, -0.06, max(b.x, b.y)), side = q.y < 0.0 ? 2.3 : 0.0;
  const float3 gold = float3(1.0, 0.82, 0.46);
  // On the foil, towards its ends, with a faint sheen.
  float ends = exp(b.y / (1.1 + 3.4 * rise)) * leak * 0.95 + rise * rise * 0.8;
  float sheen = (fract(time * 0.55) * 1.6 - 0.3) * 22.0 - 11.0, s = (q.x + q.y * 0.35 - sheen) / 1.6;
  float3 col = on * (mix(gold, float3(1.0, 0.97, 0.86), 0.55) * ends + float3(0.16) * exp(-s * s) * leak);
  // Past them it fans out in rays.
  float far = max(b.y, 0.0), u = q.x / (half_.x * (1.0 + far * 0.13));
  float rays = square(0.5 + 0.5 * sin(u * 14.0 + side + sin(time * 2.1 + side) * 0.6)) * (0.6 + 0.4 * sin(time * 9.0 + u * 9.0 + side * 2.0));
  col += (1.0 - on) * step(0.0, b.y) * gold * rays * smooth_(1.0, 0.86, abs(u)) * exp(-far / (0.9 + 1.9 * leak + 2.0 * rise)) * 0.75 * max(leak, rise);
  // And a little all around.
  col += (1.0 - on) * gold * exp(-d * d * 1.4) * 0.30 * max(leak, rise);
  // Once it has turned into light, only its outline is left of it.
  if (turned > 0.0) {
    // It melts from the pack's outline into a flickering spindle.
    float melt = smooth_(0.0, 0.22, drawn), v = saturate(abs(q.y) / (half_.y * (1.0 + 0.12 * melt)));
    float flicker = 1.0 + melt * (0.10 * sin(q.y * 1.7 + time * 31.0) + 0.07 * sin(q.y * 3.9 - time * 47.0));
    float wide = half_.x * mix(1.0, pow(1.0 - v * v, 0.8) * 1.12, melt) * flicker, x = abs(q.x) - wide, y = max(abs(q.y) - half_.y * (1.0 + 0.12 * melt), 0.0);
    float off = length(float2(max(x, 0.0), y)), soft = mix(0.06, 0.55, melt);
    float core = smooth_(soft, -soft, max(x, y > 0.0 ? y : -1.0));
    float3 rainbow = 0.5 + 0.5 * cos(6.283 * (off * 0.45 + q.y * 0.09 - time * 0.9 + float3(0.0, 0.33, 0.67)));
    // The leaking rays give way to it.
    col *= 1.0 - turned * melt;
    col += turned * (core * float3(1.25, 1.2, 1.05) + (1.0 - core) * (mix(gold, rainbow, 0.6 * melt + 0.2) * exp(-off * off * 0.8) * 0.75 + float3(1.0, 0.95, 0.85) * exp(-off * off * 7.0) * 0.7));
  }
  return float4(col * smooth_(PACK.y * 1.3, PACK.y, abs(q.y)), 1.0);
}

/// What the pack lies on in the ball: a lining of foil, with the light below it. a is the light, the time, how far it is open,
/// and nothing. b.xy is the tilt.
fragment float4 bed_fragment(FlatOut in [[stage_in]], constant FlatLook &look [[buffer(2)]]) {
  float2 q = in.p; float lit = look.a.x, time = look.a.y;
  float r = length(q), soft = fwidth(r); float2 t = look.b.xy + float2(sin(time * 0.9), cos(time * 0.7)) * 0.16;
  float3 gold = float3(0.74, 0.47, 0.13) * (0.55 + 0.45 * square(0.5 + 0.5 * cos(atan2(q.y, q.x) * 2.0 - 1.2 + t.x * 3.0))) * (1.0 - 0.35 * r);
  float3 col = gold * 0.85 + starlight(q * 1.3 + 0.5, t, float3(0.80, 0.66, 0.40)) * 0.62;
  // The light wells up from the middle.
  col = col * (0.35 + 0.95 * lit) + float3(1.0, 0.80, 0.42) * lit * exp(-r * r * 3.4) * 0.75;
  float rim = smooth_(0.93 - soft, 0.93, r); col = mix(col, float3(0.93, 0.68, 0.24) * (0.7 + 0.4 * q.y), rim);
  col *= 1.0 - 0.5 * exp(-square((r - 0.925) / 0.012));
  // Through the slit of the shut ball only its light can be seen.
  col = mix(float3(0.045, 0.028, 0.012) + float3(1.0, 0.72, 0.32) * lit, col, smooth_(0.02, 0.16, look.a.z));
  if (r > 0.985) discard_fragment();
  return float4(col, 1.0);
}

/// Light fans out over the table, sideways through the slit and all around in the burst. a is as for the bed, b.zw are the two lights.
fragment float4 fan_fragment(FlatOut in [[stage_in]], constant FlatLook &look [[buffer(2)]]) {
  float2 q = in.p; float time = look.a.y, open = look.a.z, fan = look.b.z, burst = look.b.w;
  float r = length(q), a = atan2(q.y, abs(q.x)), side = q.x < 0.0 ? 1.7 : 0.0;
  float spread = 0.12 + 0.42 * min(open, 1.0);
  float rays = square(0.5 + 0.5 * sin(a / spread * 11.0 + side + sin(time * 1.3 + side) * 0.8)) * (0.72 + 0.28 * sin(time * 5.0 + a / spread * 7.0 + side * 3.0));
  float slit = smooth_(spread, spread * 0.55, abs(a)) * rays * smooth_(0.55, 1.0, r) * exp(-max(r - 0.9, 0.0) * (3.4 - 1.5 * fan)) * fan;
  float b = atan2(q.y, q.x), all = pow(0.5 + 0.5 * sin(b * 13.0 + time * 0.8) * sin(b * 7.0 - time * 0.6), 1.5) * exp(-max(r - 0.8, 0.0) * 1.1) * burst;
  float3 gold = float3(1.0, 0.80, 0.42), rainbow = mix(gold, spectrum(r * 0.55 - time * 0.35 + b * 0.32), 0.72);
  // In the slit the light stays gold, and has only a tint of the foil.
  float3 col = mix(gold, rainbow, 0.45) * slit * 0.95 + rainbow * all * 1.3 + gold * exp(-square(r - 1.0) * 9.0) * fan * 0.12;
  return float4(col * smooth_(2.6, 1.7, r), 1.0);
}

struct EnamelVertex { float4 at; float4 normal; }; // at.w is how far it is inside an enamelled field, and negative on gold
struct EnamelLook {
  float4x4 model;
  float4 colour; // linear. w is 1 for the button in the middle
  float4 state;  // the light inside, and that of the button
};
struct EnamelOut { float4 position [[position]]; float3 normal, view; float2 at; float enamel; };
vertex EnamelOut enamel_vertex(uint i [[vertex_id]], const device EnamelVertex *v [[buffer(0)]], constant Frame &frame [[buffer(1)]], constant EnamelLook &look [[buffer(2)]]) {
  float4 world = look.model * float4(v[i].at.xyz, 1.0);
  return { frame.viewProjection * world, (look.model * float4(v[i].normal.xyz, 0.0)).xyz, frame.eye.xyz - world.xyz, v[i].at.xy, v[i].at.w };
}
/// Gold with fields of enamel.
fragment float4 enamel_fragment(EnamelOut in [[stage_in]], constant Frame &frame [[buffer(1)]], constant EnamelLook &look [[buffer(2)]],
                                texturecube<float> studio [[texture(2)]], texture2d<float> dfgTable [[texture(3)]]) {
  const float hub = 0.295, slit = 0.03;
  const float3 gold = float3(1.0, 0.57758, 0.07619); // #ffc84e
  bool isHub = look.colour.w > 0.5;
  float lit = look.state.x, button = look.state.y;
  float soft = fwidth(in.enamel) * 0.8 + 1e-5, isEnamel = smooth_(-soft, soft, in.enamel);
  float3 colour = mix(gold, look.colour.rgb * (isHub ? 1.25 : 0.95 + 0.5 * in.at.y), isEnamel);
  // The enamel lies a little below the gold.
  colour *= 1.0 - 0.6 * exp(-square(in.enamel / 0.007));
  float3 n = normalize(in.normal);
  float3 light = reflected(frame, studio, dfgTable, colour, mix(0.3, 0.13, isEnamel), mix(0.92, 0.05, isEnamel), n, n, normalize(in.view));
  // The warm light of the lamp above.
  light += colour * float3(0.20, 0.17, 0.12);
  float d = length(in.at);
  if (isHub) {
    light += button * (float3(1.0, 0.80, 0.36) * (1.1 * smooth_(0.16, 0.10, d) + 0.55 * smooth_(hub, 0.1, d)) + float3(0.5, 0.42, 0.2) * smooth_(0.09, 0.0, d));
  } else {
    // The light inside catches the straight edge, and wells up over it.
    float edge = in.at.y - slit;
    light += lit * float3(1.0, 0.56, 0.20) * (0.95 * exp(-edge * 26.0) + 0.34 * exp(-edge * 5.0) * (0.4 + 0.6 * isEnamel));
    light += button * float3(1.0, 0.62, 0.2) * 0.5 * exp(-max(d - 0.29, 0.0) * 11.0);
  }
  return float4(display(light), 1.0);
}

// MARK: The store (web/src/store)

/// A lamp above each peg throws a scallop of light down the wall.
static float lamp(float2 q, float peg, float pitch, float size) {
  float x = (fract(q.x / pitch + 0.5) - 0.5) * pitch / size, y = (peg - q.y) / size + 4.2;
  if (y < 0.0) return 0.0;
  float wide = 1.5 + y * 0.42;
  return exp(-x * x / (wide * wide)) * exp(-y * 0.105) * smooth_(0.0, 1.6, y);
}
/// The pegboard. a is how far it has scrolled, the distance between two pegs, the size of a pack and the height of the floor. b.x is that of the pegs.
fragment float4 wall_fragment(FlatOut in [[stage_in]], constant FlatLook &look [[buffer(2)]]) {
  float pitch = look.a.y, size = look.a.z, ground = look.a.w, peg = look.b.x;
  float2 q = float2(in.p.x + look.a.x, in.p.y);
  // Holes in a square grid, that line up with the pegs. Their lower lip catches the light.
  float grid = pitch / max(1.0, floor(pitch / size / 1.15 + 0.5)); float2 h = (fract(float2(q.x, q.y - peg) / grid + 0.5) - 0.5) * grid / size;
  float d = length(h), aa = fwidth(d) * 1.2 + 1e-4, hole = 1.0 - smooth_(0.17 - aa, 0.17 + aa, d);
  float lip = smooth_(0.11 + aa, 0.19, d) * (1.0 - smooth_(0.19, 0.25 + aa, d)) * (0.5 - h.y * 3.0);
  float3 board = mix(float3(0.052, 0.128, 0.112), float3(0.30, 0.60, 0.51), lamp(q, peg, pitch, size));
  board *= 0.985 + 0.03 * hash(floor(q * 24.0));
  float3 col = mix(board, board * 0.16, hole) + board * lip * 0.42;
  // The edge between two boards, every third peg.
  float bay = pitch * 3.0, b = abs(fract((q.x + pitch * 0.5) / bay + 0.5) - 0.5) * bay / size;
  col *= 1.0 - 0.55 * (1.0 - smooth_(0.05, 0.09 + aa, b)); col += board * 0.35 * (1.0 - smooth_(0.03, 0.06, abs(b - 0.13)));
  // It gets darker towards the floor.
  col *= mix(1.0, smooth_(ground - 1.0, ground + 4.0, q.y) * 0.75 + 0.25, 0.8);
  return float4(col, 1.0);
}

/// The pegs.
fragment float4 chrome_fragment(EnamelOut in [[stage_in]], constant Frame &frame [[buffer(1)]], constant EnamelLook &look [[buffer(2)]],
                                texturecube<float> studio [[texture(2)]], texture2d<float> dfgTable [[texture(3)]]) {
  float3 n = normalize(in.normal);
  return float4(display(reflected(frame, studio, dfgTable, look.colour.rgb, 0.22, 1.0, n, n, normalize(in.view))), 1.0);
}

/// What hangs on a peg casts this on the wall. a.x is how much there is of it.
fragment float4 cast_fragment(FlatOut in [[stage_in]], constant FlatLook &look [[buffer(2)]]) {
  float2 b = abs(in.p / look.size.xy * float2(1.7, 1.45)) - float2(0.36, 0.38); float d = length(max(b, 0.0));
  return float4(0.0, 0.012, 0.012, look.a.x * 0.72 * exp(-d * d * 90.0));
}

/// A pack in the shade: plain foil, because nobody knows its wrapper yet. a.x is how much it covers.
fragment float4 stock_fragment(FlatOut in [[stage_in]], constant FlatLook &look [[buffer(2)]]) {
  float2 q = in.p / look.size.xy + 0.5; float x = (look.model * float4(in.p, 0.0, 1.0)).x;
  float side = min(q.x, 1.0 - q.x), end = min(q.y, 1.0 - q.y);
  float crimp = 1.0 - smooth_(0.044, 0.05, end), ridge = 0.5 + 0.5 * sin(q.x * 400.0), bulge = smooth_(0.0, 0.10, side);
  float3 foil = float3(0.10, 0.15, 0.17) * (0.55 + 0.45 * bulge) + float3(0.16, 0.20, 0.22) * exp(-square((side - 0.035) * 46.0));
  foil += float3(0.07, 0.09, 0.10) * pow(0.5 + 0.5 * sin(q.x * 9.0 + q.y * 5.0 + x * 0.8), 4.0);
  foil = mix(foil, float3(0.13, 0.16, 0.17) + float3(0.26, 0.29, 0.30) * ridge, crimp);
  return float4(foil, look.a.x);
}

/// A price tag or a hanger, cut to shape. a is how much its edge is cut off, the radius of its corners and of its hole, and how
/// much of it is there. b.x is how far the hole is above its middle.
fragment float4 sign_fragment(FlatOut in [[stage_in]], constant FlatLook &look [[buffer(2)]], texture2d<float> map [[texture(2)]]) {
  float2 b = abs(in.p) - look.size.xy / 2.0 + look.a.x + look.a.y;
  float d = length(max(b, 0.0)) + min(max(b.x, b.y), 0.0) - look.a.y;
  d = max(d, look.a.z - length(in.p - float2(0.0, look.b.x)));
  float a = saturate(0.5 - d / fwidth(d)) * look.a.w;
  if (a <= 0.0) discard_fragment();
  return float4(display(map.sample(artSampler, fromTop(in.p / look.size.xy + 0.5)).rgb), a);
}

/// Darkens whatever is behind it. a is the colour and how much there is of it.
fragment float4 dark_fragment(constant FlatLook &look [[buffer(2)]]) { return look.a; }

// MARK: The collection (web/src/collection)

constant float2 PAGE = float2(22.85, 29.1), CELL = float2(6.9, 9.4);
constant float STRIP = 1.7, RIM = 0.45, OUTER = 0.45;

constexpr sampler grainSampler(filter::linear, mip_filter::linear, address::repeat);
constexpr sampler pageSampler(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(8));

/// A part of a binder. Its vertices have the uv in the two w.
struct SolidLook {
  float4x4 model;
  float4 colour; // linear. w is the roughness
  float4 state;  // how metallic it is, how high its grain is, and whether it is lit
};
struct SolidOut { float4 position [[position]]; float3 normal, view; float2 uv; };
vertex SolidOut solid_vertex(uint i [[vertex_id]], const device EnamelVertex *v [[buffer(0)]], constant Frame &frame [[buffer(1)]], constant SolidLook &look [[buffer(2)]]) {
  float4 world = look.model * float4(v[i].at.xyz, 1.0);
  // The scale may differ along the axes, and normals take the inverse of it.
  float3 n = v[i].normal.xyz / float3(length_squared(look.model[0].xyz), length_squared(look.model[1].xyz), length_squared(look.model[2].xyz));
  return { frame.viewProjection * world, (look.model * float4(n, 0.0)).xyz, frame.eye.xyz - world.xyz, float2(v[i].at.w, v[i].normal.w) };
}
/// Three.js's bump map: the normal as the heights in the grain turn it.
/// Its strength goes by the size of a pixel, which is that of the web game here. A finer screen would show hardly any of it.
static float3 grained(texture2d<float> grain, float2 uv, float height, float pixel, float3 view, float3 n) {
  float2 across = dfdx(uv) * pixel, up = -dfdy(uv) * pixel;
  float here = grain.sample(grainSampler, uv).r;
  float2 slope = height * float2(grain.sample(grainSampler, uv + across).r - here, grain.sample(grainSampler, uv + up).r - here);
  float3 x = normalize(dfdx(-view)), y = normalize(-dfdy(-view)), r1 = cross(y, n), r2 = cross(n, x);
  float det = dot(x, r1);
  return normalize(abs(det) * n - sign(det) * (slope.x * r1 + slope.y * r2));
}
fragment float4 solid_fragment(SolidOut in [[stage_in]], constant Frame &frame [[buffer(1)]], constant SolidLook &look [[buffer(2)]],
                               texture2d<float> grain [[texture(1)]], texturecube<float> studio [[texture(2)]], texture2d<float> dfgTable [[texture(3)]]) {
  float3 n0 = normalize(in.normal), n = n0;
  if (look.state.y > 0.0) n = grained(grain, in.uv * 0.35, look.state.y, frame.eye.w, in.view, n0);
  float3 lit = reflected(frame, studio, dfgTable, look.colour.rgb, look.colour.w, look.state.x, n0, n, normalize(in.view));
  return float4(display(look.state.z > 0.5 ? lit : look.colour.rgb), 1.0);
}

/// What is printed on a binder, or stands over it.
struct PrintLook {
  float4x4 model;
  float4 state; // the size, how much of it is there, and the roughness, which is negative for what isn't lit
};
struct PrintOut { float4 position [[position]]; float2 uv; float3 normal, view; };
vertex PrintOut print_vertex(uint i [[vertex_id]], constant Frame &frame [[buffer(1)]], constant PrintLook &look [[buffer(2)]]) {
  float2 q = corner(i);
  float4 world = look.model * float4(q * look.state.xy, 0.0, 1.0);
  return { frame.viewProjection * world, q + 0.5, look.model[2].xyz, frame.eye.xyz - world.xyz };
}
fragment float4 print_fragment(PrintOut in [[stage_in]], constant Frame &frame [[buffer(1)]], constant PrintLook &look [[buffer(2)]], texture2d<float> map [[texture(0)]],
                               texturecube<float> studio [[texture(2)]], texture2d<float> dfgTable [[texture(3)]]) {
  float4 ink = map.sample(artSampler, fromTop(in.uv));
  float3 n = normalize(in.normal);
  float3 lit = reflected(frame, studio, dfgTable, ink.rgb, abs(look.state.w), 0.0, n, n, normalize(in.view));
  return float4(display(look.state.w > 0.0 ? lit : ink.rgb), ink.a * look.state.z);
}

/// The wall of the bookcase and its boards.
struct CaseLook {
  float4x4 model;
  float4 size, middle;
  float4 shelf; // the tops of the two boards, how high a binder is, and the distance between two
};
struct CaseOut { float4 position [[position]]; float3 p, side; };
vertex CaseOut case_vertex(uint i [[vertex_id]], const device EnamelVertex *v [[buffer(0)]], constant Frame &frame [[buffer(1)]], constant CaseLook &look [[buffer(2)]]) {
  float3 p = v[i].at.xyz * look.size.xyz + look.middle.xyz;
  return { frame.viewProjection * look.model * float4(p, 1.0), p, v[i].normal.xyz };
}
/// A lamp above each binder throws a scallop of light down the wall, like those in the store.
static float binderLamp(float2 q, float top, float tall, float pitch) {
  float w = pitch * 2.6, x = (fract(q.x / w + 0.5) - 0.5) * w / tall * 9.0, y = (top - q.y) / tall * 9.0 + 1.4;
  if (y < 0.0) return 0.0;
  float wide = 1.7 + y * 0.5;
  return exp(-x * x / (wide * wide)) * exp(-y * 0.13) * smooth_(0.0, 1.6, y);
}
fragment float4 case_fragment(CaseOut in [[stage_in]], constant CaseLook &look [[buffer(2)]]) {
  float3 p = in.p; float2 boards = look.shelf.xy; float tall = look.shelf.z, pitch = look.shelf.w, half_ = pitch * 6.0;
  // Upright planks.
  float plank = 2.9, id = floor(p.x / plank), in_ = fract(p.x / plank) - 0.5;
  float3 col = wood(float2(p.y, in_ * plank), id * 7.3);
  float gap = (0.5 - abs(in_)) * plank * 22.0; col *= 1.0 - 0.8 * exp(-gap * gap);
  bool above = p.y > boards.x - 0.2; float ground = above ? boards.x : boards.y;
  col *= mix(float3(0.09, 0.11, 0.11), float3(1.75, 1.6, 1.34), binderLamp(p.xy, ground + tall * 1.22, tall, pitch));
  // Below a board it's dark, and behind the binders too.
  if (!above) col *= 1.0 - 0.75 * exp(-max(boards.x - p.y - 0.4, 0.0) * 1.5);
  float behind = smooth_(half_ + 0.6, half_ - 0.4, abs(p.x)) * smooth_(ground + tall * 1.12, ground + tall * 0.95, p.y) * step(ground - 0.2, p.y);
  col *= 1.0 - 0.62 * behind;
  if (p.y < ground - 0.2) col *= 0.5;
  return float4(display(col), 1.0);
}
fragment float4 board_fragment(CaseOut in [[stage_in]], constant CaseLook &look [[buffer(2)]]) {
  const float plank = 0.42, inset = 0.5;
  float3 p = in.p; float2 boards = look.shelf.xy;
  bool isTop = in.side.y > 0.5, isFront = in.side.z > 0.5;
  // Along the edge of a board the rings are nearly straight.
  float3 col = wood(float2(p.x * 0.3, (isFront ? p.y * 2.2 : p.z * 0.7) + 4.0), 3.1) * 1.25;
  float along = (fract(p.x / (look.shelf.w * 2.6) + 0.5) - 0.5) * 2.0;
  float lit = 0.42 + 0.75 * exp(-along * along * 2.6);
  if (isTop) col *= float3(1.0, 0.93, 0.82) * lit * mix(0.18, 1.1, smooth_(inset - 1.6, inset, p.z));
  else if (isFront) {
    // The upper edge is worn and catches the light.
    float y = fract((p.y - (p.y < boards.y + 0.01 ? boards.y : boards.x)) / plank + 1.0);
    col *= float3(1.05, 0.97, 0.86) * lit * (0.72 + 0.5 * y) + float3(0.3, 0.24, 0.16) * smooth_(0.86, 0.97, y);
  } else col *= 0.1;
  return float4(display(col), 1.0);
}

/// A page, whose vertices are bent already. at.w is how far along the page it is, away what sticks out of the page there, with the
/// height from its lower edge, and right the way along it.
struct LeafVertex { float4 at, away, right; };
struct LeafLook {
  float4x4 model;
  float4 eye;   // the camera in the model's space. w is 1 for a front, and -1 for a back
  float4 state; // whether it has foil, how much of it is there, and the reach and the strength of the shadow on it
  float4 lean;  // xy. z has a bit for each pocket whose card is out
};
struct LeafOut { float4 position [[position]]; float2 sheet; float3 toEye; };
vertex LeafOut leaf_vertex(uint i [[vertex_id]], const device LeafVertex *v [[buffer(0)]], constant Frame &frame [[buffer(1)]], constant LeafLook &look [[buffer(2)]]) {
  float3 at = v[i].at.xyz, away = v[i].away.xyz, right = v[i].right.xyz, eye = look.eye.xyz - at;
  // As seen from the sheet itself: along it, up, and away from it.
  return { frame.viewProjection * look.model * float4(at, 1.0), float2(v[i].at.w, v[i].away.w), float3(dot(eye, right), dot(eye, cross(away, right)), dot(eye, away)) };
}
static float bell(float x) { return exp(-x * x); }
static float wave(float2 p) { return sin(p.x * 1.7 + sin(p.y * 1.1) * 1.3) * sin(p.y * 1.3 + sin(p.x * 0.9)); }
fragment float4 leaf_fragment(LeafOut in [[stage_in]], constant Frame &frame [[buffer(1)]], constant LeafLook &look [[buffer(2)]],
                              texture2d<float> map [[texture(0)]], texture2d<float> mask [[texture(1)]]) {
  const float3 backing = float3(0.009, 0.012, 0.019); // #171d25
  float side = look.eye.w, hasFoil = look.state.x, ready = look.state.y; uint outs = uint(look.lean.z);
  // x runs to the right of whoever reads the page.
  float2 at = float2(side > 0.0 ? in.sheet.x : PAGE.x - in.sheet.x, in.sheet.y);
  float3 col = map.sample(pageSampler, fromTop(at / PAGE)).rgb;
  float foiled = mask.sample(pageSampler, fromTop(at / PAGE)).r;
  float3 v = normalize(in.toEye * float3(side, 1.0, side));
  float2 t = v.xy + frame.light.xy + look.lean.xy;

  float2 cell = (at - float2(side > 0.0 ? STRIP : OUTER, RIM)) / CELL, id = floor(cell), in_ = fract(cell) - 0.5;
  bool pocket = id.x >= 0.0 && id.x < 3.0 && id.y >= 0.0 && id.y < 3.0;
  float2 q = in_ * CELL, edge = CELL / 2.0 - abs(q);
  if (pocket) {
    float isOut = float((outs >> uint(id.x + (2.0 - id.y) * 3.0 + 0.5)) & 1u);
    col = mix(col, backing * 0.62, isOut * step(abs(q.x), CARD.x / 2.0 + 0.2) * step(abs(q.y), CARD.y / 2.0 + 0.2));
    foiled *= 1.0 - isOut;
    if (hasFoil > 0.5 && foiled > 0.02) {
      float3 shine = starlight(q / CARD.x, t + (id - 1.0) * 0.05, col) * foiled;
      col = 1.0 - (1.0 - col) * (1.0 - min(shine, 1.0));
    }
  }
  col = mix(backing, col, ready);

  // The film: every pocket bulges and lies a little differently, so the light runs over them one by one.
  float own = hash(id + side * 3.7);
  float2 slope = 0.0;
  if (pocket) {
    float2 r = q / (CELL / 2.0);
    slope = r * r * r * float2(0.16, 0.13) + float2(wave(q * 0.6 + own * 9.0), wave(q.yx * 0.5 + own * 5.0)) * 0.016 + (own - 0.5) * 0.08;
  }
  float2 lit = t + slope * 2.0;
  float across = dot(at / PAGE.x - float2(0.5, 0.64), float2(0.80, -0.60));
  float band = across * 0.9 + dot(lit, float2(1.25, -1.05));
  float glare = bell((band - 0.30) * 4.6) * 0.075 + bell((band - 0.47) * 17.0) * 0.07 + bell((band + 0.42) * 6.0) * 0.04;
  // Welded seams, and the opening at the top of each pocket.
  if (pocket) {
    float weld = min(edge.x, q.y > 0.0 ? 9.0 : edge.y);
    col *= 1.0 - 0.38 * exp(-weld * weld * 70.0);
    glare += bell((weld - 0.17) * 26.0) * (0.035 + 0.25 * glare);
    float lip = q.y - (CELL.y / 2.0 - 0.42);
    glare += exp(-lip * lip * 900.0) * (0.055 + 0.9 * glare);
    col *= 1.0 - 0.16 * smooth_(0.0, 0.03, lip) * exp(-lip * lip * 20.0);
    if (lip > 0.0) glare *= 0.35;
  } else glare *= 0.6;
  // The film mirrors more the flatter it is looked at.
  float facing = saturate(v.z), flat = 1.0 - facing;
  glare += 0.16 * flat * flat * flat;
  col = 1.0 - (1.0 - col) * (1.0 - float3(0.93, 0.98, 1.0) * glare);
  col *= 0.50 + 0.52 * facing;
  // The shadow of a page that is turning above.
  col *= 1.0 - look.state.w * (1.0 - smooth_(look.state.z - 2.5, look.state.z + 2.5, in.sheet.x));
  // It gets darker towards the rings.
  col *= 0.72 + 0.28 * smooth_(0.0, 2.6, in.sheet.x);
  return float4(display(col), 1.0);
}

struct Spark { float4 place; float4 colour; }; // place.w is the size
struct SparkOut { float4 position [[position]]; float size [[point_size]]; float3 colour; };
vertex SparkOut spark_vertex(uint i [[vertex_id]], const device Spark *sparks [[buffer(0)]], constant Frame &frame [[buffer(1)]]) {
  float4 p = frame.viewProjection * float4(sparks[i].place.xyz, 1.0);
  return { p, sparks[i].place.w * frame.light.w / p.w, sparks[i].colour.rgb };
}
fragment float4 spark_fragment(SparkOut in [[stage_in]], float2 at [[point_coord]]) {
  float2 q = at * 2.0 - 1.0; float r = dot(q, q);
  float star = exp(-abs(q.x * q.y) * 60.0) * 0.5;
  float g = exp(-r * 7.0) + star * exp(-r * 4.0);
  return float4(in.colour * g * smooth_(1.0, 0.7, r), 1.0);
}
