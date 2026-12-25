#include <metal_stdlib>
using namespace metal;

// All positions are in desktop space: points, y down. Output is premultiplied alpha.

struct FrameUniforms {
    float2 origin;       // top-left corner of this display
    float2 size;
    float time;
    float pixel;         // points per pixel
    float sparkle;
    float lightRadius;
    float4 light;        // xy position, z intensity
    float4 lightColor;
};

static inline float4 toClip(float2 p, constant FrameUniforms &f) {
    float2 n = (p - f.origin) / f.size;
    return float4(n.x * 2 - 1, 1 - n.y * 2, 0, 1);
}

static inline float hash11(float p) {
    p = fract(p * 0.1031); p *= p + 33.33; p *= p + p;
    return fract(p);
}
static inline float hash21(float2 p) {
    float3 q = fract(float3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}
static inline float noise1(float x) {
    float i = floor(x), f = fract(x);
    f = f * f * (3 - 2 * f);
    return mix(hash11(i), hash11(i + 1), f);
}
static inline float noise2(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * (3 - 2 * f);
    return mix(mix(hash21(i), hash21(i + float2(1, 0)), f.x),
               mix(hash21(i + float2(0, 1)), hash21(i + float2(1, 1)), f.x), f.y);
}
static inline float fbm(float2 p) {
    return noise2(p) * 0.55 + noise2(p * 2.03 + 17.1) * 0.28 + noise2(p * 4.1 + 5.7) * 0.17;
}
