// Flowing water and wet surfaces: moving normals, ripples and screen-space reflections.

static float waterHeight(float2 q, float t, float flow) {
    float2 a = float2(q.x * 1.3, q.y * .8 + t * flow), b = float2(q.x * 2.7 + t * .13, q.y * 1.9 + t * flow * 1.6);
    return efbm(a * 1.2 + efbm(b, 2) * .8, 4) * .6 + enoise(b * 2.3) * .22 + enoise(float2(q.x * 9, q.y * 5 + t * flow * 5)) * .1;
}
static float3 waterNormal(float3 p, float t, float flow, float strength) {
    float e = .04; float2 q = p.xz; float h = waterHeight(q, t, flow);
    return normalize(float3((h - waterHeight(q + float2(e, 0), t, flow)) / e * strength, 1, (h - waterHeight(q + float2(0, e), t, flow)) / e * strength));
}

/// Marches the reflected ray through the depth map. Returns colour and hit flag.
static float4 reflection(constant EnvUniforms &u, float3 p, float3 r, texture2d<float> lit, texture2d<float> glow, texture2d<float> geometry,
                         texture2d<float> plants, texture2d<float> plantGeometry, texture2d<float> sky, float jitter) {
    int steps = int(u.quality.x); float t = .12; float3 q = 0;
    for (int i = 0; i < steps; i++) {
        t *= 1.0 + 2.9 / steps * (1.1 + jitter * .25) * 1.15; t += .05;
        q = project(u, p + r * t);
        if (q.z < .1 || q.x < 0 || q.x > 1 || q.y < 0) break;
        if (q.y > 1) return 0;
        float d = geometry.sample(nearestClamp, q.xy).z, dp = plantGeometry.sample(nearestClamp, q.xy).z;
        if (dp > 0 && q.z > dp && q.z < dp + max(.8, t * .25)) { float4 c = plants.sample(linearClamp, q.xy); if (c.a > .4) return float4(c.rgb / max(c.a, .01), 1); }
        if (d > 0 && q.z > d && q.z < d + max(.9, t * .34)) return float4(lit.sample(linearClamp, q.xy).rgb + glow.sample(linearClamp, q.xy).rgb, 1);
    }
    float3 s = project(u, u.eye.xyz + r * 4000);
    return float4(sky.sample(linearClamp, saturate(s.xy)).rgb, .5);
}
