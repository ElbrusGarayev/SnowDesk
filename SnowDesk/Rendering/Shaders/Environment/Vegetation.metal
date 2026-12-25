// Hierarchical plant motion. Stiffness lives in the flex map (0 at the root, 1 at the tips);
// each plant's own slow sway and snow load come from the simulation.

struct PlantMotion { float4 v; };   // x: sway, y: sag, z: shake, w: stiffness, metres

static float2 plantOffset(constant EnvUniforms &u, float2 uv, texture2d<float> motionMap, const device PlantMotion *motion, texture2d<float> geometry) {
    float4 m = motionMap.sample(linearClamp, uv); float flex = m.x;
    if (flex < .004) return 0;
    uint id = uint(motionMap.sample(nearestClamp, uv).y + .5) & 127; float depth = max(m.z, .5);
    PlantMotion k = motion[id]; float t = u.eye.w;
    // Position in metres on the plant's image plane; neighbours see the same, travelling gusts.
    float2 q = uv * float2(u.size.x / u.size.y, 1) * depth * .75;
    float gust = enoise(float2(q.x * .35 - u.wind.z * .3, q.y * .3 + float(id) * .7)) - .35;
    float speed = abs(u.wind.x), soft = 1 / k.v.w;
    float2 d = float2(k.v.x * flex * flex, k.v.y * flex);
    d += float2(gust * sign(u.wind.x) * speed * .035, abs(gust) * speed * .012) * flex * flex * soft;
    float2 tip = float2(enoise(q * 5 + t * 1.7) - .5, enoise(q * 5 + 40 - t * 1.4) - .5);
    d += tip * flex * flex * (.006 + speed * .012 + k.v.z * .12);
    d.x += sin(t * 21 + q.y * 6) * k.v.z * .05 * flex;
    // metres to uv; y down
    return d * float2(u.right.w * u.size.z, u.right.w * u.size.w) / depth;
}
