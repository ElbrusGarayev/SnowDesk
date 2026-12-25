struct ToolLayer {
    float2 position;     // world position of the anchor
    float2 axisX;        // world vector of one art point to the right
    float2 axisY;        // and down
    float2 size;         // art size in points
    float2 anchor;       // anchor in art points
    float bend;          // sideways deflection of the lower end, art points
    float bendStart;     // 0...1 of the height where bending begins
    float opacity;
    float shadow;        // > 0: draw as a blurred drop shadow
    float glow;          // emission of the bright accents
    float clipTop;       // hides everything above this art y (container level)
    float2 pad;
};

struct ToolVarying {
    float4 position [[position]];
    float2 uv;
    float artY;
};

constant int toolRows = 14;

vertex ToolVarying toolVertex(uint vid [[vertex_id]], constant ToolLayer &l [[buffer(0)]],
                              constant FrameUniforms &f [[buffer(1)]]) {
    float2 uv = float2(vid & 1, float(vid >> 1) / float(toolRows));
    float2 art = uv * l.size - l.anchor;
    float k = saturate((uv.y - l.bendStart) / max(1 - l.bendStart, 0.001));
    art.x += l.bend * k * k;
    art.y -= abs(l.bend) * 0.22 * k * k;
    ToolVarying o;
    float2 p = l.position + l.axisX * art.x + l.axisY * art.y;
    o.position = toClip(p, f);
    o.uv = uv;
    o.artY = uv.y * l.size.y;
    return o;
}

fragment float4 toolFragment(ToolVarying in [[stage_in]], constant ToolLayer &l [[buffer(0)]],
                             texture2d<float> tex [[texture(0)]]) {
    constexpr sampler smp(filter::linear, mip_filter::linear, address::clamp_to_zero, max_anisotropy(4));
    if (in.artY < l.clipTop) discard_fragment();
    if (l.shadow > 0) {
        float a = tex.sample(smp, in.uv, level(3.6)).a;
        return float4(float3(0.02, 0.04, 0.09), 1) * a * l.shadow;
    }
    float4 c = tex.sample(smp, in.uv);
    // Warm accents light up while the tool is hot.
    float warm = saturate((c.r - c.b) * 1.6 - 0.35 * c.a);
    c.rgb += float3(1.0, 0.45, 0.12) * warm * l.glow * 0.55 * c.a;
    return c * l.opacity;
}

struct RingUniforms {
    float2 center;
    float radius;
    float opacity;
    float2 direction;    // cone axis
    float halfAngle;     // >= pi for a full circle
    float phase;
};

struct RingVarying {
    float4 position [[position]];
    float2 d;
};

vertex RingVarying ringVertex(uint vid [[vertex_id]], constant RingUniforms &r [[buffer(0)]],
                              constant FrameUniforms &f [[buffer(1)]]) {
    float2 c = float2(vid & 1, vid >> 1) * 2 - 1;
    RingVarying o;
    o.d = c * (r.radius + 4);
    o.position = toClip(r.center + o.d, f);
    return o;
}

// Subtle interaction radius: a thin dashed arc that fades towards the edges of the cone.
fragment float4 ringFragment(RingVarying in [[stage_in]], constant RingUniforms &r [[buffer(0)]]) {
    float dist = length(in.d);
    float line = 1 - smoothstep(0.5, 1.5, abs(dist - r.radius));
    float2 n = in.d / max(dist, 0.001);
    float ang = acos(clamp(dot(n, r.direction), -1.0, 1.0));
    float cone = r.halfAngle >= 3.1 ? 1 : 1 - smoothstep(r.halfAngle * 0.7, r.halfAngle, ang);
    float dash = smoothstep(-0.2, 0.2, sin(atan2(in.d.y, in.d.x) * r.radius * 0.35 + r.phase));
    float a = line * cone * (0.35 + 0.65 * dash) * r.opacity;
    // White core with a cool dark edge, visible on any background.
    float rim = (1 - smoothstep(1.0, 3.0, abs(dist - r.radius))) * cone * r.opacity * 0.25;
    return float4(float3(a) + float3(0.1, 0.16, 0.26) * rim * (1 - a), a + rim * (1 - a));
}
