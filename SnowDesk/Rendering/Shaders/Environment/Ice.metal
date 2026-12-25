// Frozen water: clear ice with cracks and bubbles, frosted ice, and melted patches.

struct IceLook { float3 color; float reflectivity; float roughness; float3 normal; };

static IceLook iceLook(float3 p, float frozen, float wet, float snow) {
    float2 q = p.xz; IceLook o;
    float2 warp = float2(efbm(q * .35, 4), efbm(q * .35 + 9, 4)) * 2.6;
    float2 a = ecells(q * .17 + warp * .22), b = ecells(q * .55 + warp * .5 + 3), c = ecells(q * 1.9 + warp + 7);
    float crack = smoothstep(.02, .0, a.x) + .6 * smoothstep(.022, .0, b.x) + .22 * smoothstep(.03, .0, c.x);
    float depth = smoothstep(.2, .0, a.x) * .35 + smoothstep(.12, .0, b.x) * .2;   // light caught in the crack walls
    float bubbles = smoothstep(.75, .95, enoise(q * 13)) * smoothstep(.45, .7, efbm(q * .9, 3));
    float cloud = efbm(q * .6 + 4, 5), frost = smoothstep(.42, .75, efbm(q * 1.4 + 11, 5));
    float3 deep = mix(float3(.004, .02, .035), float3(.012, .075, .1), cloud);
    o.color = deep + float3(.32, .5, .58) * saturate(crack) * .55 + float3(.1, .24, .3) * depth + float3(.3, .42, .48) * bubbles * .35;
    o.color = mix(o.color, float3(.3, .4, .46), frost * .28);
    o.roughness = mix(.035, .2, frost) + crack * .1;
    o.reflectivity = 1 - frost * .5;
    o.normal = normalize(float3((enoise(q * 3) - .5) * .02, 1, (enoise(q * 3 + 5) - .5) * .02));
    // Melted: dark open water on top.
    float melt = saturate(1 - frozen);
    o.color = mix(o.color, float3(.004, .018, .026), melt);
    o.roughness = mix(o.roughness, .02, max(melt, saturate(wet))); o.reflectivity = mix(o.reflectivity, 1, max(melt, saturate(wet)));
    return o;
}
