struct SpriteInstance {
    float2 position;
    float2 axis;         // half extent along the sprite's x axis, rotated
    float halfHeight;
    float opacity;
    float param;         // age 0...1 for effects
    float seed;
    float4 color;
    uint sprite;
    uint mode;           // 0 snow, 1 flame, 2 steam/dust, 3 glow, 4 droplet, 5 streak
    uint2 pad;
};

struct SpriteVarying {
    float4 position [[position]];
    float2 uv;
    float2 world;
    float opacity;
    float param;
    float seed;
    float4 color;
    uint sprite [[flat]];
    uint mode [[flat]];
};

vertex SpriteVarying spriteVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                                  const device SpriteInstance *instances [[buffer(0)]],
                                  constant FrameUniforms &f [[buffer(1)]]) {
    SpriteInstance s = instances[iid];
    float2 c = float2(vid & 1, vid >> 1) * 2 - 1;
    float2 up = normalize(float2(-s.axis.y, s.axis.x) + 1e-6) * s.halfHeight;
    SpriteVarying o;
    o.world = s.position + s.axis * c.x + up * c.y;
    o.position = toClip(o.world, f);
    o.uv = c * 0.5 + 0.5;
    o.opacity = s.opacity;
    o.param = s.param;
    o.seed = s.seed;
    o.color = s.color;
    o.sprite = s.sprite;
    o.mode = s.mode;
    return o;
}

fragment float4 spriteFragment(SpriteVarying in [[stage_in]],
                               texture2d_array<float> atlas [[texture(0)]],
                               constant FrameUniforms &f [[buffer(1)]]) {
    constexpr sampler smp(filter::linear, mip_filter::linear, address::clamp_to_zero);
    float2 uv = in.uv;

    if (in.mode == 1) {
        // Flame: turbulent edges, colour by heat (young and central = hot).
        float t = in.param;
        float2 q = in.world * 0.045 + float2(in.seed * 40, -f.time * 5.5);
        float n = fbm(q);
        uv += (float2(n, fbm(q + 31)) - 0.5) * (0.22 + 0.4 * t);
        float a = atlas.sample(smp, uv, in.sprite).a;
        a = smoothstep(0.04 + 0.26 * t, 0.62, a * (0.6 + 0.85 * n));
        float heat = saturate((1 - t) * 1.05 * (0.4 + 0.8 * a));
        float3 red = float3(0.78, 0.10, 0.03), orange = float3(1.0, 0.42, 0.06);
        float3 yellow = float3(1.0, 0.80, 0.28), white = float3(1.0, 0.97, 0.82);
        float3 col = mix(red, orange, smoothstep(0.08, 0.38, heat));
        col = mix(col, yellow, smoothstep(0.36, 0.66, heat));
        col = mix(col, white, smoothstep(0.66, 0.95, heat));
        float k = a * in.opacity * (1 - smoothstep(0.45, 1.0, t));
        // Partly additive: glows on dark backgrounds, still visible on white ones.
        return float4(col * k, k * 0.62);
    }

    float4 tex = atlas.sample(smp, uv, in.sprite);
    if (in.mode == 2) {
        float a = tex.a * in.opacity;
        return float4(in.color.rgb * a, a);
    }
    if (in.mode == 3) {
        float a = tex.a * in.opacity;
        return float4(in.color.rgb * a, a * in.color.a);
    }
    float4 c = tex * in.opacity;
    c.rgb *= in.color.rgb;
    if (in.mode == 0 && f.light.z > 0) {
        float d = distance(in.world, f.light.xy) / f.lightRadius;
        c.rgb += f.lightColor.rgb * (c.a * f.light.z * 0.5 * exp(-d * d * 3));
    }
    return c;
}
