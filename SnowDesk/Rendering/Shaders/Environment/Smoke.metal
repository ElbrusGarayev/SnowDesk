// Falling snow (stateless, wrapped around the view) and simulated particles: smoke, steam,
// powder, clumps, drops and leaves.

struct EnvParticle { packed_float3 p; float size; packed_float3 color; float alpha; float kind; float rotation; float seed; float stretch; };
struct ParticleOut { float4 clip [[position]]; float2 q; float4 color; float kind [[flat]]; float seed [[flat]]; float depth; };

static float3 lampLight(constant EnvUniforms &u, constant EnvLight *lights, float3 p) {
    float3 c = 0; for (int i = 0; i < int(u.quality.y); i++) { float3 d = lights[i].position.xyz - p; float r2 = dot(d, d), r = lights[i].position.w; if (r2 < r * r) { float f = 1 - r2 / (r * r); c += lights[i].color.rgb * f * f / (r2 * .55 + .5); } }
    return min(c, 1.1);
}
static float3 airLight(constant EnvUniforms &u) { return u.ambient.rgb * u.ambient.w * 1.1 + u.sunColor.rgb * u.sunDirection.w * .5 + u.moonColor.rgb * u.moonDirection.w * .6; }

vertex ParticleOut fallingVertex(uint vid [[vertex_id]], uint iid [[instance_id]], constant EnvUniforms &u [[buffer(0)]], constant EnvLight *lights [[buffer(1)]]) {
    float a = ehash(float2(iid, 1.3)), b = ehash(float2(iid, 7.9)), c = ehash(float2(iid, 3.7)), s = ehash(float2(iid, 11.1));
    int shell = iid % 3; float near = shell == 0 ? 1.0 : shell == 1 ? 3.5 : 11, far = shell == 0 ? 3.6 : shell == 1 ? 12 : 42, z = mix(near, far, c);
    float t = u.eye.w, w = length(u.right.xyz) * z * 1.25, h = length(u.up.xyz) * z * 1.25, fall = .75 + .5 * s;
    // Wrapped in a box as large as the view at this depth.
    float x = a * 2 * w + u.wind.z * (.8 + .4 * s) + sin(t * (.5 + s) + a * 40) * (.12 + u.wind.w * .12), y = b * 2 * h - t * fall + sin(t * .7 + b * 30) * .05;
    x = fract(x / (2 * w)) * 2 * w - w; y = fract(y / (2 * h)) * 2 * h - h;
    float3 r = normalize(u.right.xyz), up = normalize(u.up.xyz), p = u.eye.xyz + u.forward.xyz * z + r * x + up * y;
    float size = mix(.005, .012, s) * (shell == 2 ? 1.6 : shell == 0 ? .6 : 1), px = size * u.right.w / z, grow = max(1.0, 1.1 / px);
    float2 q = float2(vid & 1, vid >> 1) * 2 - 1; float2 v = float2(u.wind.x, -fall), dir = normalize(v); float smear = 1 + min(2.2, length(v) * .16);
    float3 along = r * dir.x + up * dir.y, side = r * -dir.y + up * dir.x;
    ParticleOut o; o.clip = u.viewProjection * float4(p + (along * q.y * smear + side * q.x) * size * grow, 1); o.q = q; o.kind = 0; o.seed = s; o.depth = z;
    float blur = shell == 0 ? .3 : 1; o.color = float4(airLight(u) + lampLight(u, lights, p) * .55 + .015, saturate(.95 / (grow * grow)) * blur * smoothstep(far, far * .8, z)); return o;
}
vertex ParticleOut particleVertex(uint vid [[vertex_id]], uint iid [[instance_id]], constant EnvUniforms &u [[buffer(0)]], constant EnvLight *lights [[buffer(1)]], const device EnvParticle *ps [[buffer(2)]]) {
    EnvParticle a = ps[iid]; float2 q = float2(vid & 1, vid >> 1) * 2 - 1; float c = cos(a.rotation), s = sin(a.rotation); float2 e = float2(q.x, q.y * a.stretch); e = float2(e.x * c - e.y * s, e.x * s + e.y * c);
    float3 p = float3(a.p); ParticleOut o; o.depth = dot(p - u.eye.xyz, u.forward.xyz);
    o.clip = u.viewProjection * float4(p + (normalize(u.right.xyz) * e.x + normalize(u.up.xyz) * e.y) * a.size, 1); o.q = q; o.kind = a.kind; o.seed = a.seed;
    o.color = float4(float3(a.color) * (airLight(u) + lampLight(u, lights, p) * .8), a.alpha); return o;
}
fragment float4 particleFragment(ParticleOut in [[stage_in]], constant EnvUniforms &u [[buffer(0)]], texture2d<float> depthMap [[texture(0)]]) {
    float scene = depthMap.sample(nearestClamp, in.clip.xy * u.size.zw).x, r = length(in.q); float a; float3 c = in.color.rgb;
    if (in.kind < .5) a = smoothstep(1.0, .25, r);
    else if (in.kind < 1.5) {                          // smoke, steam, powder clouds
        float2 q = in.q * 1.7 + in.seed * 37 + float2(0, u.eye.w * .08); float n = efbm(q + (efbm(q * .9 + 4, 3) - .5) * 1.4, 4); a = smoothstep(1.0, .0, r + (n - .5) * 2.4) * smoothstep(1.0, .6, r) * smoothstep(.3, .72, n) * 1.25; c *= .75 + .5 * saturate(in.q.y * .5 + .5);
    } else if (in.kind < 2.5) { float n = efbm(in.q * 2.4 + in.seed * 19, 3); a = smoothstep(.95, .7, r + (n - .5) * .55); c *= .7 + .4 * saturate(in.q.y * .5 + .6); }   // clump
    else if (in.kind < 3.5) a = smoothstep(1.0, .55, r);                                                // drop
    else a = smoothstep(.05, -.05, abs(in.q.x) * 1.5 + abs(in.q.y) * .9 - .8);                              // leaf
    float soft = in.kind > .5 && in.kind < 1.5 ? .6 : .05; a *= in.color.a * saturate((scene - in.depth) / soft);
    if (a < .002) discard_fragment();
    float f = fogAmount(u, u.eye.xyz + normalize(rayDirection(u, in.clip.xy * u.size.zw)) * in.depth, in.depth); return float4(mix(c, u.fogColor.rgb, f * .7) * a, a);
}
