struct SurfaceUniforms {
    float2 origin;       // left end of the edge
    float width;
    float cornerRadius;
    float bandHeight;    // how far the quad reaches above the edge
    float bandDrop;      // and below it
    float seed;
    float isFloor;
    uint cellOffset;
    int cellCount;
    float cellWidth;
    uint occluderCount;
    float4 occluders[12];
    float4 occluderRadius;
};

struct SurfaceVarying {
    float4 position [[position]];
    float2 local;        // x along the edge, y up from the straight edge
    float2 world;
};

vertex SurfaceVarying surfaceVertex(uint vid [[vertex_id]],
                                    constant SurfaceUniforms &s [[buffer(0)]],
                                    constant FrameUniforms &f [[buffer(1)]]) {
    float2 c = float2(vid & 1, vid >> 1);
    SurfaceVarying o;
    float x = mix(-14.0, s.width + 14.0, c.x);
    float y = mix(-s.bandDrop, s.bandHeight, c.y);
    o.local = float2(x, y);
    o.world = float2(s.origin.x + x, s.origin.y - y);
    o.position = toClip(o.world, f);
    return o;
}

// height, moisture, heat, compaction
static inline float4 cellAt(const device float4 *cells, constant SurfaceUniforms &s, int i) {
    if (i < 0 || i >= s.cellCount) {
        if (s.isFloor > 0.5) return cells[s.cellOffset + clamp(i, 0, s.cellCount - 1)];
        return float4(0);
    }
    return cells[s.cellOffset + i];
}

// Uniform cubic B-spline: smooth, and never overshoots into spikes.
static inline float4 profile(const device float4 *cells, constant SurfaceUniforms &s, float x, thread float &slope) {
    float p = x / s.cellWidth - 0.5;
    float i = floor(p), t = p - i, t2 = t * t, t3 = t2 * t;
    int k = int(i);
    float4 a = cellAt(cells, s, k - 1), b = cellAt(cells, s, k), c = cellAt(cells, s, k + 1), d = cellAt(cells, s, k + 2);
    float w0 = (1 - 3 * t + 3 * t2 - t3) / 6, w1 = (4 - 6 * t2 + 3 * t3) / 6;
    float w2 = (1 + 3 * t + 3 * t2 - 3 * t3) / 6, w3 = t3 / 6;
    float d0 = -(1 - 2 * t + t2) / 2, d1 = (-4 * t + 3 * t2) / 2, d2 = (1 + 2 * t - 3 * t2) / 2, d3 = t2 / 2;
    slope = (a.x * d0 + b.x * d1 + c.x * d2 + d.x * d3) / s.cellWidth;
    return a * w0 + b * w1 + c * w2 + d * w3;
}

fragment float4 surfaceFragment(SurfaceVarying in [[stage_in]],
                                constant SurfaceUniforms &s [[buffer(0)]],
                                constant FrameUniforms &f [[buffer(1)]],
                                const device float4 *cells [[buffer(2)]]) {
    // Per-pixel occlusion by the windows in front.
    float seen = 1;
    for (uint i = 0; i < s.occluderCount; i++) {
        float4 r = s.occluders[i];
        float2 c = (r.xy + r.zw) * 0.5, h = (r.zw - r.xy) * 0.5;
        float rad = min(s.occluderRadius.x, min(h.x, h.y));
        float2 q = abs(in.world - c) - h + rad;
        float dist = length(max(q, 0)) + min(max(q.x, q.y), 0.0) - rad;
        seen *= saturate(dist / max(f.pixel, 0.25) + 0.5);
    }
    if (seen <= 0.002) discard_fragment();

    float x = in.local.x, up = in.local.y;
    float sx = x + s.seed * 531.0;

    float slope;
    float4 cell = profile(cells, s, x, slope);
    // Shimmer of hot air: the snow outline wavers where it is being heated.
    if (cell.z > 0.01) {
        float ignored;
        float wob = sin(up * 0.5 - f.time * 13 + x * 0.09) * 1.6 * cell.z;
        cell = profile(cells, s, x + wob, ignored);
    }
    float h = cell.x;
    if (h < 0.04) discard_fragment();

    // Rounded window corners.
    float drop = 0;
    if (s.cornerRadius > 0) {
        float d = min(x, s.width - x);
        if (d < s.cornerRadius) {
            float k = s.cornerRadius - max(d, 0.0);
            drop = s.cornerRadius - sqrt(max(0.0, s.cornerRadius * s.cornerRadius - k * k));
        }
    }
    up += drop;

    // Fluffy silhouette: small irregularities proportional to the thickness.
    float dry = 1 - 0.7 * saturate(cell.y);
    float rough = min(h * 0.13, 1.7) * dry;
    h += (noise1(sx * 0.115) - 0.45) * rough * 1.6 + (noise1(sx * 0.41) - 0.5) * rough * 0.8
       + (noise1(sx * 1.3) - 0.5) * min(rough, 0.5) * 0.7;
    h = max(h, 0.0);

    // Overhang: soft lobes sagging in front of the window.
    float lip = 0;
    if (s.isFloor < 0.5) {
        float g = smoothstep(0.8, 9.0, cell.x);
        float lobes = noise1(sx * 0.052) * 0.62 + noise1(sx * 0.17) * 0.38;
        lip = 0.6 + g * (0.8 + 7.0 * lobes * lobes) * (0.55 + 0.45 * saturate(cell.x / 25));
    }

    float below = h - up;             // depth under the snow surface
    float above = up + lip;           // height over the lower lip
    float aa = max(f.pixel, 0.5) * 0.9;
    float soft = aa + min(h * 0.04, 0.6);
    float cover = smoothstep(-soft, soft, below) * smoothstep(-aa, aa, above) * smoothstep(0.05, 0.9, cell.x);

    float body = h + lip;
    float bulk = saturate(body / 26);
    float scale = s.isFloor > 0.5 ? min(body, 46.0) : body;
    float t = saturate(below / max(scale, 1.0));

    // Soft volume: puffy lighting from low-frequency noise plus the slope of the surface.
    float2 np = float2(sx * 0.075, up * 0.11);
    float puff = fbm(np), puffL = fbm(np + float2(0.32, -0.42));
    float relief = (puff - puffL) * 2.2 * bulk;
    float3 normal = normalize(float3(-slope * exp(-below * 0.12), 0.75, 0.75));
    float light = saturate(dot(normal, normalize(float3(-0.35, 0.8, 0.55))));

    const float3 fresh = float3(1.0), high = float3(0.973, 0.988, 1.0), mid = float3(0.918, 0.957, 1.0);
    const float3 shade = float3(0.773, 0.847, 0.922), deep = float3(0.663, 0.761, 0.863);
    float3 col = mix(high, mid, smoothstep(0.05, 0.4, t));
    col = mix(col, shade, smoothstep(0.35, 1.0, t) * (0.35 + 0.5 * bulk));
    col = mix(col, shade, saturate((0.86 - light) * 1.5) * 0.75);
    col = mix(col, relief > 0 ? fresh : shade, saturate(abs(relief)) * 0.6);
    // Bright upper rim, and ambient occlusion where the snow meets the window.
    col = mix(col, fresh, exp(-max(below, 0.0) / (1.2 + 2.5 * bulk)) * (0.5 + 0.5 * light));
    float base = s.isFloor > 0.5 ? up : above;
    col = mix(col, deep, exp(-max(base, 0.0) / (1.5 + 3.0 * bulk)) * 0.75 * smoothstep(1.0, 6.0, body));
    // Packed snow is slightly greyer, wet snow bluer and darker.
    col = mix(col, shade, cell.w * 0.15);
    col = mix(col, float3(0.66, 0.79, 0.90), saturate(cell.y) * 0.5);

    // Grain and glinting crystals.
    float2 gp = float2(sx, up);
    col += (hash21(floor(gp * 1.7)) - 0.5) * 0.028;
    float2 g = floor(gp / 3.2);
    float r = hash21(g + 3.7);
    if (r > 0.965 && cell.y < 0.3) {
        float2 gc = (g + 0.5 + (float2(hash21(g + 9.1), hash21(g + 4.3)) - 0.5) * 0.6) * 3.2;
        float tw = pow(0.5 + 0.5 * sin(f.time * (0.7 + 1.8 * hash21(g + 1.3)) + r * 900), 14.0);
        col += exp(-length_squared(gp - gc) * 2.2) * tw * (0.25 + 0.9 * f.sparkle);
    }

    if (f.light.z > 0) {
        float d = distance(in.world, f.light.xy) / f.lightRadius;
        float l = f.light.z * exp(-d * d * 2.6);
        col = col * (1 + f.lightColor.rgb * l * 0.12);
        col = mix(col, col * float3(1.0, 0.76, 0.52), saturate(l * 0.55));
    }
    col = saturate(col);

    // A faint cool halo keeps white snow legible on white windows, and a contact shadow
    // separates it from the window below.
    float strength = smoothstep(0.3, 4.0, cell.x);
    float outline = exp(-max(-below, 0.0) / 1.7) * 0.20 * step(0.0, above);
    float contact = s.isFloor > 0.5 ? 0.0 : exp(-max(-above, 0.0) / (1.6 + 3.2 * bulk)) * (0.16 + 0.18 * bulk) * step(up, h);
    float inside = smoothstep(-14.0, 0.0, x) * smoothstep(-14.0, 0.0, s.width - x);
    float sh = max(outline, contact) * strength * inside * (1 - cover);

    return float4(col * cover + float3(0.05, 0.11, 0.22) * sh, cover + sh) * seen;
}
