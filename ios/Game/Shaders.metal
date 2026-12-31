// The web game's shaders (web/src/gl), and the parts of Three.js's standard material that its wrapper uses.
// The structs are mirrored in Renderer.swift. Everything is in one file, so that it can also be compiled at run time.
#include <metal_stdlib>
using namespace metal;

struct Frame {
  float4x4 viewProjection;
  float4x4 environment; // from a direction in the world to one in the studio
  float4 eye;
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
  float4 look; // tear, open, the direction of the tear (1 is to the right), how much the line to tear along shimmers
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
static float behindTear(float u, float tear, float dir) { return (tear - (dir > 0.0 ? u : 1.0 - u)) * PACK.x; }
static float rim(float t) { t = saturate(t); return sqrt(1.0 - (1.0 - t) * (1.0 - t)); }

static float3 sheet(float2 q, float side, float strip, float tear, float open, float dir) {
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
  float s = behindTear(u, tear, dir);
  if (strip < 0.5) {
    float o = smooth_(0.0, 2.6, s) * open * smooth_(0.66, 0.93, v) * pow(max(0.0, sin(3.1416 * u)), 0.6);
    p.z += side * o * (side > 0.0 ? 0.75 : 0.4);
    p.y -= o * (side > 0.0 ? 0.28 : 0.08);
  } else if (s > 0.0) {
    float R = 1.15, maxA = 2.05, a = min(s / R, maxA), rest = max(0.0, s - R * maxA);
    float cx = R * sin(a) + rest * cos(a), cz = R * (1.0 - cos(a)) + rest * sin(a);
    float front = p.x + dir * s;
    p.x = front - dir * (cx - p.z * sin(a));
    p.z = cz + p.z * cos(a);
    p.y += 0.05 * s * s * 0.6 + 0.12 * s;
  }
  return p;
}

/// A vertex is only u, v, the side (1 or -1) and whether it is on the strip.
vertex SheetOut sheet_vertex(uint i [[vertex_id]], const device float4 *v [[buffer(0)]], constant Frame &frame [[buffer(1)]], constant SheetLook &pack [[buffer(2)]]) {
  float4 at = v[i];
  float side = at.z, strip = at.w, tear = pack.look.x, open = pack.look.y, dir = pack.look.z;
  float line = tearLine(at.x);
  float2 q = float2(at.x, strip > 0.5 ? mix(line, 1.0, at.y) : at.y * line);
  const float e = 0.004;
  float3 p = sheet(q, side, strip, tear, open, dir);
  float3 pu = sheet(q + float2(e, 0.0), side, strip, tear, open, dir) - sheet(q - float2(e, 0.0), side, strip, tear, open, dir);
  float3 pv = sheet(q + float2(0.0, e), side, strip, tear, open, dir) - sheet(q - float2(0.0, e), side, strip, tear, open, dir);
  float4 world = pack.model * float4(p, 1.0);
  SheetOut out;
  out.position = frame.viewProjection * world;
  out.artUv = float2(side > 0.0 ? q.x : 1.0 - q.x, q.y);
  out.packUv = q;
  // The scale is the same along every axis, so the model turns normals like anything else.
  out.normal = (pack.model * float4(normalize(cross(pu, pv)) * side, 0.0)).xyz;
  out.view = frame.eye.xyz - world.xyz;
  out.behind = behindTear(q.x, tear, dir);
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

fragment float4 sheet_fragment(SheetOut in [[stage_in]], bool isFront [[front_facing]], constant Frame &frame [[buffer(1)]], constant SheetLook &pack [[buffer(2)]],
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

  float3 dn = max(abs(dfdx(n0)), abs(dfdy(n0)));
  roughness = min(max(roughness, 0.045) + max(max(dn.x, dn.y), dn.z), 1.0);

  const float maxLod = 5.0;
  float3 v = normalize(in.view);
  float r2 = roughness * roughness;
  float3 r = normalize(mix(reflect(-v, n), n, r2 * r2));
  float3 radiance = studio.sample(studioSampler, (frame.environment * float4(r, 0.0)).xyz, level(maxLod * roughness * (2.0 - roughness))).rgb;
  float3 irradiance = studio.sample(studioSampler, (frame.environment * float4(n, 0.0)).xyz, level(maxLod)).rgb;
  float2 dfg = dfgTable.sample(tableSampler, float2(roughness, saturate(dot(n, v)))).rg;
  float3 dielectric = scattered(dfg, float3(0.04)), metallic = scattered(dfg, colour);
  float3 diffuse = irradiance * colour * (1.0 - metalness) * (1.0 - dielectric);
  float3 specular = radiance * mix(dielectric, metallic, metalness);
  // A dotted line shows where to tear, and a glint runs along it.
  float sweep = fract(frame.light.z * 0.45) * 1.5 - 0.25;
  float dots = smooth_(0.35, 0.5, abs(fract(in.packUv.x * 26.0) - 0.5));
  float hint = pack.look.w * (1.0 - inside) * smooth_(0.0042, 0.002, in.edge) * (0.12 * dots + 0.75 * dots * exp(-pow((in.packUv.x - sweep) * 6.0, 2.0)));
  return float4(display(diffuse + specular + hint), 1.0);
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

/// A fleck of foil, thrown off the tear.
vertex float4 fleck_vertex(uint i [[vertex_id]], uint n [[instance_id]], constant float4x4 *flecks [[buffer(0)]], constant Frame &frame [[buffer(1)]]) {
  return frame.viewProjection * flecks[n] * float4(corner(i) * float2(0.11, 0.07), 0.0, 1.0);
}
fragment float4 fleck_fragment() { return float4(0.910, 0.933, 0.941, 1.0); }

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
