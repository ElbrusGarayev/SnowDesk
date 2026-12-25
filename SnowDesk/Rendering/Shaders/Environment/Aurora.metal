// Sky: gradient, clouds, moon, stars, meteors, and ray-marched aurora curtains.

static float curtain(float2 p, float t, int i, float bend) {
    float f = i * 1.7;
    float w = (efbm(float2(p.x * .16 + f, t * .018 + f), 4) - .5) * 7 + sin(p.x * .3 + t * .05 + f) * .9 + (enoise(float2(p.x * .9 + t * .06, f)) - .5) * .8;
    return (p.y - (3.6 + i * 3.1 + w * (.5 + i * .22) + bend)) / (1 + i * .4);
}
static float3 aurora(constant EnvUniforms &u, float3 dir, float2 uv, float jitter) {
    if (dir.y < .02) return 0;
    float t = u.eye.w; float3 sum = 0; const int steps = 36;
    float2 toPointer = (uv - u.pointer.xy) * float2(u.size.x / u.size.y, 1);
    float bend = u.pointer.z * exp(-dot(toPointer, toPointer) * 22) * 1.5;
    for (int s = 0; s < steps; s++) {
        float h = (s + jitter) / steps;                 // 0 at the lower rim
        float3 p = dir * ((1.6 + h * 1.5) / (dir.y + .06));
        float2 q = float2(p.x, -p.z) * .95;
        for (int i = 0; i < 4; i++) {
            float d = curtain(q, t, i, bend), body = exp(-d * d * 15);
            if (body < .01) continue;
            float rays = .12 + 1.5 * pow(enoise(float2(q.x * 5.2 / (1 + i * .3) + i * 9, t * .22 + i)), 2.0) + .5 * enoise(float2(q.x * 15, t * .5 + i * 3));
            float vertical = smoothstep(0.0, .07, h) * exp(-h * (2.3 + 1.6 * enoise(float2(q.x * .8 + i, t * .05))));
            float patchy = smoothstep(.1, .5, efbm(float2(q.x * .21 - t * .012, i * 5 + t * .02), 3));
            float3 c = mix(float3(.12, 1, .42), float3(.1, .75, .85), smoothstep(.1, .45, h));
            c = mix(c, float3(.62, .2, 1), smoothstep(.35, .85, h + (enoise(float2(q.x * .3, t * .03 + i)) - .5) * .3));
            c += float3(.9, .15, .4) * smoothstep(.06, .0, h) * .5;
            sum += c * body * rays * vertical * patchy * (i == 0 ? 1 : .75);
        }
    }
    return sum * (6.2 / steps) * smoothstep(.02, .14, dir.y);
}

static float cloudCover(constant EnvUniforms &u, float3 d, thread float &lit) {
    float2 q = d.xz / (d.y + .13) * .55; q.x -= u.wind.z * .006 + u.eye.w * .0018;
    float a = efbm(q * 1.7 + efbm(q * 3.1, 3) * .55, 6), b = efbm(q * 1.7 + .12 + efbm(q * 3.1, 3) * .55, 4);
    lit = .5 + .5 * tanh((a - b) * 5);
    return smoothstep(.78 - u.skyHorizon.w * .62, 1.02 - u.skyHorizon.w * .5, a + .12) * smoothstep(-.02, .12, d.y);
}

fragment float4 skyFragment(FullOut in [[stage_in]], constant EnvUniforms &u [[buffer(0)]]) {
    float3 d = normalize(rayDirection(u, in.uv)); float h = saturate(d.y);
    float3 c = mix(u.skyHorizon.rgb, u.skyTop.rgb, pow(h, .55));
    float sun = saturate(dot(d, u.sunDirection.xyz)), moon = saturate(dot(d, u.moonDirection.xyz));
    c += u.sunColor.rgb * u.sunDirection.w * (pow(sun, 9.0) * .16 + pow(sun, 90.0) * .4);
    c += u.moonColor.rgb * u.moonDirection.w * (pow(moon, 24.0) * .09 + pow(moon, 300.0) * .22);
    if (u.atmosphere.x > .005) c += aurora(u, d, in.uv, ehash(in.clip.xy)) * u.atmosphere.x;
    float lit; float k = cloudCover(u, d, lit);
    float3 shade = mix(u.skyHorizon.rgb * .5 + u.ambient.rgb * .1, u.skyHorizon.rgb * 1.05 + u.sunColor.rgb * u.sunDirection.w * (.12 + .45 * pow(sun, 5.0)) + u.moonColor.rgb * u.moonDirection.w * (.05 + .35 * pow(moon, 10.0)), lit);
    c = mix(c, shade, k * .85);
    float veil = 1 - exp(-pow(70 * u.fogColor.w, 1.6));      // in thick weather the sky is the same grey as the distance
    c = mix(c, fogColor(u, d), veil); return float4(c, (1 - k) * (1 - veil));
}

/// Small, sharp things that need full resolution.
static float3 skyDetails(constant EnvUniforms &u, float2 uv, float3 d, float clear) {
    float3 c = 0;
    if (u.skyTop.w > .01 && d.y > 0) {
        float a = u.eye.w * .00035; float3 r = float3(d.x * cos(a) - d.y * sin(a), d.x * sin(a) + d.y * cos(a), d.z);
        for (int l = 0; l < 2; l++) {
            float s = l == 0 ? 95 : 210; float2 q = float2(atan2(r.x, -r.z), asin(clamp(r.y, -1.0, 1.0))) * s, i = floor(q), f = fract(q) - .5;
            float h = ehash(i + l * 71); if (h < .93) continue;
            float2 o = (float2(ehash(i + 3), ehash(i + 9)) - .5) * .6; float e = length(f - o), b = pow((h - .93) / .07, 5.0);
            float twinkle = .75 + .25 * sin(u.eye.w * (1 + 3 * ehash(i + 2)) + h * 90);
            c += mix(float3(1, .82, .66), float3(.7, .84, 1), ehash(i + 5)) * smoothstep(.1 + .14 * b, .0, e) * (.12 + 1.5 * b) * twinkle;
        }
        c *= u.skyTop.w * smoothstep(.0, .22, d.y);
    }
    float m = acos(clamp(dot(d, u.moonDirection.xyz), -1.0, 1.0)), size = .021;
    if (u.moonDirection.w > .01 && m < size * 1.1) {
        float3 x = normalize(cross(u.moonDirection.xyz, float3(0, 1, 0))), y = cross(x, u.moonDirection.xyz); float2 q = float2(dot(d, x), dot(d, y)) / size;
        float z = sqrt(max(0.0, 1 - dot(q, q))), maria = efbm(q * 2.1 + 3, 5), day = smoothstep(-.12, .3, dot(float3(q, z), normalize(float3(.55, .3, .75))));
        c = mix(c, float3(1, .96, .88) * mix(.45, 1.1, maria) * (.03 + day) * 2.2, smoothstep(size, size * .96, m) * saturate(u.moonDirection.w * 3));
    }
    float s = acos(clamp(dot(d, u.sunDirection.xyz), -1.0, 1.0));
    c += u.sunColor.rgb * smoothstep(.0125, .0105, s) * 22 * u.sunColor.w;
    if (u.meteor.w >= 0) {
        float2 q = (uv - u.meteor.xy) * float2(u.size.x / u.size.y, 1), a = float2(cos(u.meteor.z), sin(u.meteor.z));
        float x = dot(q, a), y = abs(dot(q, float2(-a.y, a.x))), head = u.meteor.w * .42, tail = head - .16;
        float on = smoothstep(tail, head, x) * step(x, head) * smoothstep(.0014, .0, y) * sin(min(1.0, u.meteor.w) * 3.14159);
        c += float3(.85, .95, 1) * on * 2.4;
    }
    return c * clear;
}
