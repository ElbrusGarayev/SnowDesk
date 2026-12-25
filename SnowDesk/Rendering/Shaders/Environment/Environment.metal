// Shared types and noise, procedural materials, and the passes that turn a scene's geometry
// into surface maps (albedo, normal, depth, object, sky light, shadows).
#include <metal_stdlib>
using namespace metal;

struct MeshVertex { packed_float3 p; packed_float3 n; packed_float2 uv; uint attributes; uchar4 tint; };
struct MeshInstance { float4x4 m; float4 tint; float4 data; };
struct EnvLight { float4 position; float4 color; };   // w: radius; w: 1 = moving light

struct EnvUniforms {
    float4x4 viewProjection;
    float4 eye;          // w: time
    float4 right;        // xyz scaled to the image edge, w: focal length in output pixels
    float4 up;           // w: water level
    float4 forward;      // w: scene kind
    float4 size;         // output pixels, 1 / output pixels
    float4 sunDirection; // w: intensity
    float4 sunColor;     // w: disc visibility
    float4 moonDirection;// w: intensity
    float4 moonColor;    // w: phase
    float4 skyTop;       // w: stars
    float4 skyHorizon;   // w: cloud cover
    float4 ambient;      // w: ambient strength
    float4 fogColor;     // w: density
    float4 wind;         // x: velocity, y: gust, z: travelled distance, w: turbulence
    float4 sunShadow;    // weights of the baked shadow directions
    float4 moonShadow;
    float4 atmosphere;   // x: aurora, y: snowfall, z: ground mist, w: sparkle
    float4 pointer;      // xy: uv, z: strength, w: hovered object
    float4 grade;        // exposure, saturation, vignette, warmth
    float4 meteor;       // xy: uv, z: angle, w: progress (negative = none)
    float4 quality;      // x: reflection steps, y: light count, z: snow steps, w: light shafts
    float4 map;          // surface map size, 1 / size
};

constant uint kWood = 0, kMetal = 1, kRock = 2, kIce = 3, kVegetation = 4, kWater = 5, kSoil = 6, kAsphalt = 7, kPlaster = 8,
              kTile = 9, kGlass = 10, kPaper = 11, kBark = 12, kPaint = 13, kFacade = 14, kStone = 15;

constexpr sampler nearestClamp(filter::nearest, address::clamp_to_edge);
constexpr sampler linearClamp(filter::linear, address::clamp_to_edge);

// MARK: Noise

static float ehash(float2 p) { float3 q = fract(float3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
static float ehash3(float3 p) { p = fract(p * .1031); p += dot(p, p.zyx + 31.32); return fract((p.x + p.y) * p.z); }
static float enoise(float2 p) {
    float2 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f);
    return mix(mix(ehash(i), ehash(i + float2(1, 0)), f.x), mix(ehash(i + float2(0, 1)), ehash(i + 1), f.x), f.y);
}
static float enoise3(float3 p) {
    float3 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f);
    float a = mix(mix(ehash3(i), ehash3(i + float3(1, 0, 0)), f.x), mix(ehash3(i + float3(0, 1, 0)), ehash3(i + float3(1, 1, 0)), f.x), f.y);
    float b = mix(mix(ehash3(i + float3(0, 0, 1)), ehash3(i + float3(1, 0, 1)), f.x), mix(ehash3(i + float3(0, 1, 1)), ehash3(i + 1), f.x), f.y);
    return mix(a, b, f.z);
}
static float efbm(float2 p, int n) { float a = .5, s = 0; for (int i = 0; i < n; i++) { s += a * enoise(p); p = float2(1.6 * p.x + 1.2 * p.y, 1.6 * p.y - 1.2 * p.x) + 3.1; a *= .5; } return s; }
static float efbm3(float3 p, int n) { float a = .5, s = 0; for (int i = 0; i < n; i++) { s += a * enoise3(p); p = float3(1.6 * p.x + 1.2 * p.z, p.y * 2, 1.6 * p.z - 1.2 * p.x) + 3.1; a *= .5; } return s; }
/// x: distance to the nearest cell border, y: cell hash
static float2 ecells(float2 p) {
    float2 i = floor(p), f = fract(p); float d1 = 8, d2 = 8, id = 0;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
        float2 g = float2(x, y), o = float2(ehash(i + g), ehash(i + g + 17.3)) * .8 + .1;
        float d = length(g + o - f);
        if (d < d1) { d2 = d1; d1 = d; id = ehash(i + g + 5.7); } else if (d < d2) d2 = d;
    }
    return float2(d2 - d1, id);
}

static float2 octEncode(float3 n) { n /= abs(n.x) + abs(n.y) + abs(n.z); float2 e = n.xy; if (n.z < 0) e = (1 - abs(n.yx)) * select(float2(-1), float2(1), n.xy >= 0); return e; }
static float3 octDecode(float2 e) { float3 n = float3(e, 1 - abs(e.x) - abs(e.y)); if (n.z < 0) n.xy = (1 - abs(n.yx)) * select(float2(-1), float2(1), n.xy >= 0); return normalize(n); }

static float3 rayDirection(constant EnvUniforms &u, float2 uv) { float2 n = float2(uv.x * 2 - 1, 1 - uv.y * 2); return u.forward.xyz + u.right.xyz * n.x + u.up.xyz * n.y; }
/// World position to uv; z: depth along the view axis.
static float3 project(constant EnvUniforms &u, float3 p) {
    float3 d = p - u.eye.xyz; float z = dot(d, u.forward.xyz);
    float2 n = float2(dot(d, u.right.xyz) / dot(u.right.xyz, u.right.xyz), dot(d, u.up.xyz) / dot(u.up.xyz, u.up.xyz)) / max(z, 1e-3);
    return float3(n.x * .5 + .5, .5 - n.y * .5, z);
}

// MARK: Materials

struct Material { float3 albedo; float roughness; float height; float light; };

static bool needleGap(float2 uv, float footprint) {
    if (uv.x > 5) return false;                      // solid leaf
    float x = abs(uv.x);
    if (x < .07) return false;                       // stem
    float k = uv.y * 95 - x * 3.2 + (uv.x > 0 ? .5 : 0);
    float open = mix(.34, .2, x);
    float w = footprint * 95;
    if (w > .7) return ehash(floor(uv * float2(30, 120))) > .8 - x * .3;
    return abs(fract(k) - .5) > open || x > .8 + .2 * ehash(float2(floor(k), 3));
}

static Material materialAt(uint mat, float2 uv, float3 p, float3 n, float3 tint, float seed) {
    Material m; m.albedo = tint; m.roughness = .8; m.height = 0; m.light = -1;
    switch (mat) {
    case kWood: {
        float2 q = float2(uv.x * 26, uv.y * 1.6) + seed * 7;
        float g = efbm(q, 5), ring = efbm(float2(uv.x * 90, uv.y * 2.2) + g * 2, 3), knot = smoothstep(.1, .0, ecells(uv * float2(2.4, .7) + seed).x) * 0;
        m.albedo *= mix(.45, 1.35, g) * mix(.8, 1.12, ring) * (1 - knot);
        m.albedo = mix(m.albedo, float3(dot(m.albedo, 1.0 / 3)) * float3(.95, 1, 1.06), .35 * efbm(p.xz * 1.3 + p.y, 3));
        m.height = (g * .5 + ring * .5) * .006; m.roughness = .72; break; }
    case kMetal: m.albedo *= .75 + .4 * efbm(uv * 9 + p.xy, 4); m.roughness = .38; m.height = efbm(uv * 30, 3) * .0008; break;
    case kRock: {
        float f = efbm3(p * 1.7 + seed, 6), g = efbm3(p * float3(5, 11, 5), 4), lichen = smoothstep(.55, .72, efbm3(p * 3.1 + 9, 4));
        m.albedo *= mix(.5, 1.45, f) * mix(.75, 1.2, g);
        m.albedo = mix(m.albedo, float3(.24, .25, .15), lichen * .35);
        m.height = f * .14 + g * .035; m.roughness = .88; break; }
    case kStone: {
        float2 c = ecells(uv * 2.7 + seed); float joint = smoothstep(.03, .12, c.x), f = efbm(uv * 11, 5);
        m.albedo *= mix(.55, 1.3, c.y) * mix(.65, 1.25, f); m.albedo = mix(m.albedo * float3(.45, .43, .4), m.albedo, joint);
        m.height = joint * .035 + f * .012; m.roughness = .85; break; }
    case kSoil: {
        float f = efbm(p.xz * 3, 5), grass = smoothstep(.36, .6, efbm(p.xz * .8 + 4, 4)), blades = efbm(float2(p.x * 60 + p.z * 13, p.z * 24), 3);
        float3 dirt = float3(.13, .09, .06) * mix(.6, 1.4, f), g = mix(float3(.1, .12, .04), float3(.26, .2, .09), f) * mix(.4, 1.5, blades);
        m.albedo = mix(dirt, g, grass) * tint; m.height = f * .05 + blades * .02 * grass; m.roughness = .95; break; }
    case kAsphalt: {
        float f = efbm(p.xz * 2.2, 5), s = ehash(floor(p.xz * 260)), crack = smoothstep(.012, .0, ecells(p.xz * .55 + efbm(p.xz * 2, 3) * .6).x);
        m.albedo *= mix(.7, 1.25, f) * mix(.75, 1.3, s) * (1 - .6 * crack); m.height = s * .002 + f * .012 - crack * .008; m.roughness = mix(.85, .6, f); break; }
    case kPlaster: {
        float f = efbm(uv * 1.7 + seed, 5), d = efbm(float2(uv.x * 6, uv.y * .7), 4);
        m.albedo *= mix(.75, 1.12, f) * mix(.8, 1.08, d); m.height = efbm(uv * 28, 3) * .003; break; }
    case kTile: {
        float2 q = float2(uv.x * 4.2, uv.y * 3.6); float col = fract(q.x) - .5, row = fract(q.y), id = ehash(floor(q) + seed);
        m.albedo *= mix(.65, 1.3, id) * mix(.8, 1.1, efbm(uv * 14, 3)) * (row < .08 ? .45 : 1) * (abs(col) > .44 ? .55 : 1);
        m.height = (sqrt(max(0.0, 1 - col * col * 3.6)) * .05) + row * .018; m.roughness = .5; break; }
    case kGlass: m.roughness = .06; break;
    case kPaper: m.albedo *= .82 + .3 * efbm(uv * float2(6, 40), 3); m.roughness = .8; break;
    case kBark: {
        float f = efbm(float2(uv.x * 22 + efbm(uv * 6, 3) * 2.5, uv.y * 3.4), 5), r = abs(f - .5) * 2;
        m.albedo *= float3(.2, .155, .12) * mix(.35, 1.7, f) * 1.25; m.height = (1 - r) * .016 + f * .012; m.roughness = .92; break; }
    case kPaint: m.roughness = .22; m.albedo *= .96 + .06 * enoise(uv * 40); break;
    case kFacade: {
        float2 cell = float2(2.35, 3.5), c = floor(uv / cell), f = uv / cell - c;
        float2 lo = float2(.24, .22), hi = float2(.76, .8);
        float2 e = min(f - lo, hi - f) * cell; float d = min(e.x, e.y);
        float brick = 0; float2 b = float2(uv.x / .23, uv.y / .075); b.x += .5 * fmod(floor(b.y), 2.0);
        float2 bf = fract(b); float2 dw = fwidth(uv); float fine = smoothstep(.0095, .004, max(dw.x, dw.y)); brick = mix(.86, step(.06, bf.x) * step(.13, bf.y), fine);
        float stain = efbm(float2(uv.x * .9, uv.y * .12) + seed, 4);
        m.albedo *= mix(.7, 1, brick) * mix(.975, mix(.8, 1.15, ehash(floor(b))), fine) * mix(.6, 1.2, stain);
        m.height = brick * .006 * fine; m.roughness = .85;
        if (f.y < .2 && f.y > .15 && f.x > .19 && f.x < .81) { m.albedo = tint * 1.5 + .05; m.height = .09; }
        if (d > 0) {
            float h = ehash(c + seed * 31.7), h2 = ehash(c + seed * 7.1 + 40);
            float bar = min(abs(f.x - .5) * cell.x, abs(f.y - .52) * cell.y);
            if (d < .05 || bar < .03) { m.albedo = float3(.09, .09, .1); m.height = -.06; m.roughness = .5; }
            else {
                // Room behind the glass: warm or cool light, curtains, blinds, a ceiling gradient.
                float3 room = h2 < .72 ? mix(float3(1, .62, .27), float3(1, .78, .5), h) : mix(float3(.75, .88, 1), float3(1, .95, .85), h);
                float curtain = h < .4 ? smoothstep(.0, .12, abs(f.x - .5) - .1) * .55 : 0, blind = h > .75 ? .35 * step(.5, fract(uv.y * 14)) * step(.55, f.y) : 0;
                float inside = mix(.55, 1.15, smoothstep(.2, .8, f.y)) * (1 - curtain) * (1 - blind) * mix(.55, 1.1, enoise(uv * 3.1 + seed));
                m.albedo = room * inside; m.roughness = .07; m.height = -.16; m.light = 1 + floor(ehash(c * 1.31 + seed) * 249);
            }
        }
        break; }
    case kVegetation: m.albedo *= mix(.65, 1.35, ehash(floor(uv * float2(3, 60)))); m.roughness = .7; break;
    default: m.roughness = .1; break;
    }
    return m;
}

// MARK: Surface maps

struct MeshOut {
    float4 clip [[position]];
    float3 world; float3 normal; float2 uv; float4 tint;
    uint attributes [[flat]]; float seed [[flat]]; float4 data [[flat]];
};

vertex MeshOut surfaceMapVertex(uint vid [[vertex_id]], uint iid [[instance_id]], const device MeshVertex *v [[buffer(0)]],
                                const device MeshInstance *inst [[buffer(1)]], constant float4x4 &vp [[buffer(2)]]) {
    MeshVertex a = v[vid]; MeshInstance k = inst[iid]; MeshOut o;
    float4 w = k.m * float4(float3(a.p), 1);
    o.world = w.xyz; o.clip = vp * w; o.normal = (k.m * float4(float3(a.n), 0)).xyz; o.uv = a.uv;
    o.tint = float4(a.tint) / 255 * float4(k.tint.rgb, 1); o.attributes = a.attributes + (uint(k.data.x) << 16); o.seed = k.data.w; o.data = k.data;
    return o;
}

struct SurfaceMaps { float4 albedo [[color(0)]]; float4 geometry [[color(1)]]; float2 extra [[color(2)]]; };

fragment SurfaceMaps surfaceMapFragment(MeshOut in [[stage_in]], bool front [[front_facing]], constant EnvUniforms &u [[buffer(0)]]) {
    uint mat = in.attributes & 255, light = (in.attributes >> 8) & 255, object = (in.attributes >> 16) & 127;
    float foot = max(length(dfdx(in.uv)), length(dfdy(in.uv)));
    if (mat == kVegetation && needleGap(in.uv, foot)) discard_fragment();
    float3 n = normalize(in.normal), view = normalize(u.eye.xyz - in.world);
    if (mat != kVegetation && dot(n, view) < 0 && !front) n = -n;
    float seed = in.seed + float(object) * .37;
    Material m = materialAt(mat, in.uv, in.world, n, in.tint.rgb, seed);
    // Bump from the material's height, using screen derivatives.
    float3 dx = dfdx(in.world), dy = dfdy(in.world); float hx = dfdx(m.height), hy = dfdy(m.height);
    float3 r1 = cross(dy, n), r2 = cross(n, dx); float det = dot(dx, r1);
    float depth = dot(in.world - u.eye.xyz, u.forward.xyz);
    if (abs(det) > 1e-12 && mat != kVegetation) {
        float3 g = sign(det) * (hx * r1 + hy * r2);
        n = normalize(abs(det) * n - g * clamp(1.6 - depth / 60, .25, 1.0));
    }
    SurfaceMaps o;
    o.albedo = float4(saturate(m.albedo), m.roughness);
    o.geometry = float4(octEncode(n), depth, float(object + mat * 128));
    o.extra = float2(m.light >= 0 ? m.light / 255 : float(light) / 255, in.tint.a);
    return o;
}

struct ShadowOut { float4 clip [[position]]; float2 uv; uint mat [[flat]]; };
vertex ShadowOut shadowVertex(uint vid [[vertex_id]], uint iid [[instance_id]], const device MeshVertex *v [[buffer(0)]],
                              const device MeshInstance *inst [[buffer(1)]], constant float4x4 &vp [[buffer(2)]]) {
    ShadowOut o; o.clip = vp * (inst[iid].m * float4(float3(v[vid].p), 1)); o.uv = v[vid].uv; o.mat = v[vid].attributes & 255; return o;
}
fragment void shadowFragment(ShadowOut in [[stage_in]]) { if (in.mat == kVegetation && in.uv.x < 5 && needleGap(in.uv, .02)) discard_fragment(); }

struct FullOut { float4 clip [[position]]; float2 uv; };
vertex FullOut fullVertex(uint i [[vertex_id]]) { float2 p = float2((i << 1) & 2, i & 2); FullOut o; o.clip = float4(p * 2 - 1, 0, 1); o.uv = float2(p.x, 1 - p.y); return o; }

struct BakeLight { float4x4 matrix; float4 direction; float4 info; }; // info: weight, mode (0 key, 1 sky, 2 straight down), bias, softness

static float bakedVisibility(constant EnvUniforms &u, constant BakeLight &l, float2 uv, float2 pixel, texture2d<float> geometry, depth2d<float> shadow, thread float3 &n, thread bool &hit) {
    float4 g = geometry.sample(nearestClamp, uv); hit = g.z > 0; if (!hit) return 1;
    n = octDecode(g.xy); float3 p = u.eye.xyz + rayDirection(u, uv) * g.z;
    float3 q = (l.matrix * float4(p + n * (.03 + g.z * .0012), 1)).xyz; q.xy = q.xy * float2(.5, -.5) + .5;
    if (any(q.xy < 0) || any(q.xy > 1) || q.z > 1) return 1;
    constexpr sampler cmp(filter::linear, compare_func::less_equal, address::clamp_to_edge);
    float s = 0; int taps = l.info.w > 0 ? 16 : 1; float spin = ehash(pixel) * 6.283;
    for (int i = 0; i < taps; i++) {
        float r = sqrt((i + .5) / taps) * l.info.w, a = i * 2.399963 + spin;
        s += shadow.sample_compare(cmp, q.xy + float2(cos(a), sin(a)) * r, q.z - l.info.z);
    }
    return s / taps;
}
fragment float4 bakeLightFragment(FullOut in [[stage_in]], constant EnvUniforms &u [[buffer(0)]], constant BakeLight &l [[buffer(1)]],
                                  texture2d<float> geometry [[texture(0)]], depth2d<float> shadow [[texture(1)]]) {
    float3 n = 0; bool hit; float v = bakedVisibility(u, l, in.uv, in.clip.xy, geometry, shadow, n, hit);
    if (!hit) return 0;
    if (l.info.y > 1.5) return float4(0, v * l.info.x, 0, 0);
    if (l.info.y > .5) return float4(v * saturate(dot(n, l.direction.xyz) * .8 + .2) * l.info.x, 0, 0, 0);
    float4 o = 0; o[int(l.info.x)] = v; return o;   // each direction owns a channel
}

/// Condenses the maps to one value per simulation cell. Prefers surfaces that can carry snow,
/// so thin rails and ledges are not lost.
struct Analysis { float4 position [[color(0)]]; float4 surface [[color(1)]]; };
fragment Analysis analysisFragment(FullOut in [[stage_in]], constant EnvUniforms &u [[buffer(0)]], constant float4 &cell [[buffer(1)]], texture2d<float> geometry [[texture(0)]],
                                   texture2d<float> sky [[texture(1)]], texture2d<float> extra [[texture(2)]]) {
    Analysis o; o.position = 0; o.surface = 0; float best = -1e9;
    for (int y = -2; y <= 2; y++) for (int x = -2; x <= 2; x++) {
        float2 q = in.uv + float2(x, y) * .2 * cell.xy; float4 g = geometry.sample(nearestClamp, q); if (g.z <= 0) continue;
        float3 n = octDecode(g.xy); float open = sky.sample(nearestClamp, q).y, score = saturate(n.y) * (.3 + open) - g.z * .02 - (x * x + y * y) * .01;
        if (score > best) { best = score; o.position = float4(u.eye.xyz + rayDirection(u, q) * g.z, g.w); o.surface = float4(n.y, open, g.z, extra.sample(nearestClamp, q).y); }
    }
    if (cell.z < .5) o.surface.w = extra.sample(nearestClamp, in.uv).x * 255;   // rigid surfaces report their lamp instead of flexibility
    return o;
}
fragment float2 packSkyFragment(FullOut in [[stage_in]], texture2d<float> t [[texture(0)]]) { return t.sample(nearestClamp, in.uv).xy; }
