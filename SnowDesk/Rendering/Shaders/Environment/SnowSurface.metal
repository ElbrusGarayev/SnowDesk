// Settled snow on the environment: which pixels it covers, how high it stands and its normal.

struct SnowCover { float amount; float3 normal; float thickness; float wet; float frozen; float raised; };

/// `state`: thickness in metres, wetness, frozen share, disturbance.
static SnowCover snowCover(constant EnvUniforms &u, float2 uv, float4 g, float2 sky, float3 p, float3 n, uint mat,
                           texture2d<float> state, texture2d<float> geometry, bool plant) {
    SnowCover c; float4 s = state.sample(linearClamp, uv);
    c.wet = s.y; c.frozen = s.z; c.raised = 0;
    float grain = efbm(p.xz * 9 + p.y * 7, 3) - .45, lumps = efbm(p.xz * 1.9 + p.y * 1.3, 4) - .45;
    float open = smoothstep(.1, .75, sky.y);
    float accept = plant ? smoothstep(-.1, .75, n.y) : smoothstep(.22, .62, n.y + grain * .22);
    float t = s.x * accept * mix(.0, 1.0, open);
    float patchy = mat == kRock || mat == kStone ? .05 : mat == kIce ? .02 : .012;
    float thick = t + lumps * patchy + grain * .012;
    c.amount = smoothstep(.006, plant ? .05 : .032, thick) * step(.0008, t);
    // Seen from afar, a snowy tree is still mostly dark needles.
    if (plant) c.amount *= 1 - smoothstep(12.0, 34.0, g.z) * (.35 + .65 * smoothstep(.1, .8, enoise(uv * u.map.xy * .16)));
    c.thickness = t;
    float3 base = normalize(mix(n, float3(0, 1, 0), plant ? .35 : .55 * c.amount));
    // Snow standing on a surface lower in the image rises over what lies behind it.
    if (!plant) {
        float focal = u.right.w, rise = 0, bestEdge = 0; int steps = int(u.quality.z);
        float reach = min(.34 * focal / max(g.z, .7), 74.0) * u.size.w, dv = reach / steps;
        for (int i = 1; i <= steps; i++) {
            float2 q = uv + float2(0, dv * i); if (q.y > 1) break;
            float4 h = geometry.sample(nearestClamp, q); if (h.z <= 0) continue;
            float gap = g.z <= 0 ? 1e4 : g.z - h.z; if (gap < .04) continue;
            float3 hn = octDecode(h.xy); if (hn.y < .3) continue;
            float px = state.sample(linearClamp, q).x * .82 * focal / h.z * u.size.w * smoothstep(.3, .6, hn.y);
            float over = px * (1 + grain * .25) - dv * i;
            if (over > rise) { rise = over; bestEdge = saturate(over / max(px, 1e-5)); }
        }
        if (rise > 0) {
            float k = smoothstep(0.0, 1.2 * u.size.w, rise);
            c.raised = k; c.amount = max(c.amount, k);
            // Rounded shoulder: facing the viewer low down, upwards near its top.
            float3 toEye = normalize(float3(-u.forward.x, 0, -u.forward.z));
            base = normalize(mix(base, normalize(mix(float3(0, 1, 0), toEye, smoothstep(.05, .75, bestEdge) * .8)), k));
            c.thickness = max(c.thickness, .06);
        }
    }
    // Relief from the thickness itself: tracks, sweeping marks and piles catch the light.
    float2 e = float2(1.6 / 448, 1.6 / 448 * u.size.x / u.size.y);
    float dx = state.sample(linearClamp, uv + float2(e.x, 0)).x - state.sample(linearClamp, uv - float2(e.x, 0)).x;
    float dy = state.sample(linearClamp, uv + float2(0, e.y)).x - state.sample(linearClamp, uv - float2(0, e.y)).x;
    float scale = g.z > 0 ? clamp(5.5 / (g.z * .12 + .35), .6, 9.0) : 0;
    float3 rx = normalize(float3(u.right.x, 0, u.right.z)), fw = normalize(float3(u.forward.x, 0, u.forward.z));
    float2 b = float2(efbm(p.xz * 2.6 + .11 + p.y, 4) - efbm(p.xz * 2.6 - .11 + p.y, 4), efbm(p.zx * 2.6 + .11 - p.y, 4) - efbm(p.zx * 2.6 - .11 - p.y, 4));
    float fine = saturate(1 - g.z / 45);
    float3 tilt = -rx * dx * scale + fw * dy * scale * .8 + float3(b.x, 0, b.y) * .55 * fine;
    float flatness = plant ? .3 : 1;
    c.normal = normalize(base + tilt * flatness);
    return c;
}
