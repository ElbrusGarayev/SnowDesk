// Lit layers (redrawn only when light or snow changes) and the final image of every frame.

static float3 lightSurface(constant EnvUniforms &u, float3 albedo, float3 n, float4 shadow, float ao, float wrap) {
    float sun = saturate((dot(n, u.sunDirection.xyz) + wrap) / (1 + wrap)), moon = saturate((dot(n, u.moonDirection.xyz) + wrap) / (1 + wrap));
    float3 e = u.sunColor.rgb * u.sunDirection.w * sun * dot(shadow, u.sunShadow) + u.moonColor.rgb * u.moonDirection.w * moon * dot(shadow, u.moonShadow);
    float3 sky = mix(u.ambient.rgb, u.skyTop.rgb * .7 + u.ambient.rgb * .5, saturate(n.y * .5 + .5));
    e += sky * u.ambient.w * (ao * 1.05 + .07) + u.skyHorizon.rgb * .22 * saturate(.5 - n.y * .5) * (.3 + ao);
    return albedo * e;
}
static float3 localLights(constant EnvUniforms &u, constant EnvLight *lights, float3 p, float3 n, float3 view, float rough, float3 albedo, float gloss, float ao) {
    float3 sum = 0; int count = int(u.quality.y);
    for (int i = 0; i < count; i++) {
        float3 d = lights[i].position.xyz - p; float r2 = dot(d, d), radius = lights[i].position.w;
        if (r2 > radius * radius || radius <= 0) continue;
        float inv = 1 / sqrt(r2 + 1e-4); d *= inv;
        float fall = saturate(1 - r2 / (radius * radius)); fall *= fall / (r2 * .55 + .35);
        float diffuse = saturate(dot(n, d) * .86 + .14);
        float3 h = normalize(d + view); float a = max(rough * rough, .006), nh = saturate(dot(n, h)), q = nh * nh * (a * a - 1) + 1;
        float spec = gloss * min(a * a / (3.14 * q * q), 40.0) * .05 * saturate(dot(n, d) * 4);
        sum += lights[i].color.rgb * fall * (albedo * diffuse + spec);
    }
    return sum * (.45 + .55 * ao);
}

struct LitOut { float4 base [[color(0)]]; float4 glow [[color(1)]]; };

static LitOut shade(FullOut in, constant EnvUniforms &u, constant EnvLight *lights, texture2d<float> albedoMap, texture2d<float> geometry, texture2d<float> extra,
                    texture2d<float> shadowMap, texture2d<float> skyMap, texture2d<float> state, bool plant) {
    float2 uv = in.uv; float4 g = geometry.sample(nearestClamp, uv); LitOut o; o.base = 0; o.glow = 0;
    if (g.z <= 0 && plant) return o;
    float4 a = albedoMap.sample(nearestClamp, uv), shadow = shadowMap.sample(linearClamp, uv); float2 sky = skyMap.sample(linearClamp, uv).xy;
    float3 ray = rayDirection(u, uv), n = octDecode(g.xy); uint id = uint(g.w + .5), mat = id >> 7;
    bool empty = g.z <= 0; float puddle = 0; float depth = empty ? 900 : g.z; float3 p = u.eye.xyz + ray * depth, view = -normalize(ray);
    if (empty) { sky = 0; n = float3(0, 0, 1); }
    SnowCover s = snowCover(u, uv, g, sky, p, n, mat, state, geometry, plant);
    if (empty) { s.amount = s.raised; if (s.raised < .01) return o; shadow = 1; sky = .8; }
    float3 color = a.rgb; float rough = a.a, gloss = 1, mirror = 0;
    // Streets stay damp and hold puddles.
    if (mat == kAsphalt && !plant && n.y > .7) puddle = .3 + .7 * smoothstep(.42, .62, efbm(p.xz * .55 + 3, 4));
    float wet = max(saturate(s.wet), puddle) * smoothstep(-.2, .5, n.y);
    if (mat == kGlass || (mat == kFacade && a.a < .1)) { color *= .05; mirror = .55; }
    else if (mat == kIce) { IceLook k = iceLook(p, s.frozen, s.wet, s.thickness); color = k.color; rough = k.roughness; mirror = k.reflectivity; n = k.normal; }
    else if (mat == kWater) { color = float3(.006, .016, .02); rough = .04; mirror = 1; }
    else {
        float porous = mat == kMetal || mat == kPaint ? 0 : 1;
        color *= mix(1.0, .5, wet * porous); rough = mix(rough, .07, wet); mirror = wet * .75 + (mat == kPaint ? .32 : mat == kMetal ? .16 : 0);
    }
    float3 lit = lightSurface(u, color, n, shadow, sky.x, plant ? .35 : 0) , glow = localLights(u, lights, p, n, view, rough, color, gloss, sky.x);
    if (plant) lit += color * u.sunColor.rgb * u.sunDirection.w * pow(saturate(dot(-view, u.sunDirection.xyz)), 4.0) * .8 * dot(shadow, u.sunShadow);
    if (s.amount > .001) {
        float slush = saturate(s.wet * 1.4 * smoothstep(.12, .02, s.thickness));
        float3 white = mix(float3(.86, .89, .93), float3(.5, .55, .6), slush);
        white *= .94 + .1 * efbm(p.xz * 5 + p.y * 5, 3);
        float edge = .72 + .28 * smoothstep(.0, .09, s.thickness);          // thin rims let the ground show through
        float3 sn = lightSurface(u, white * edge, s.normal, shadow, max(sky.x, .12), .32);
        sn += float3(.05, .11, .2) * u.ambient.w * dot(u.ambient.rgb, .33) * (1 - sky.x);
        // Ice crystals: rare, sharp and view dependent.
        float2 cell = floor(p.xz * (150 / max(1.0, g.z * .35))); float glint = ehash(cell), face = ehash(cell + 7.7 + floor(u.eye.w * .7 + glint * 9));
        float spark = step(.985, glint) * step(.55, face) * u.atmosphere.w * smoothstep(26.0, 3.0, g.z) * saturate(s.normal.y);
        sn += (u.sunColor.rgb * u.sunDirection.w * dot(shadow, u.sunShadow) + u.moonColor.rgb * u.moonDirection.w * dot(shadow, u.moonShadow) * 2) * spark * 1.6;
        float3 sg = localLights(u, lights, p, s.normal, view, .55, white, .25 + spark * 12, max(sky.x, .3));
        lit = mix(lit, sn, s.amount); glow = mix(glow, sg, s.amount); mirror *= 1 - s.amount; mirror += slush * .25 * s.amount;
    }
    o.base = float4(lit, plant || empty ? 1 : mirror); o.glow = float4(glow, 1);
    if (plant) { o.base.rgb += glow; }
    return o;
}
fragment LitOut litFragment(FullOut in [[stage_in]], constant EnvUniforms &u [[buffer(0)]], constant EnvLight *lights [[buffer(1)]],
                            texture2d<float> a [[texture(0)]], texture2d<float> g [[texture(1)]], texture2d<float> e [[texture(2)]],
                            texture2d<float> s [[texture(3)]], texture2d<float> k [[texture(4)]], texture2d<float> state [[texture(5)]]) { return shade(in, u, lights, a, g, e, s, k, state, false); }
fragment float4 litPlantFragment(FullOut in [[stage_in]], constant EnvUniforms &u [[buffer(0)]], constant EnvLight *lights [[buffer(1)]],
                            texture2d<float> a [[texture(0)]], texture2d<float> g [[texture(1)]], texture2d<float> e [[texture(2)]],
                            texture2d<float> s [[texture(3)]], texture2d<float> k [[texture(4)]], texture2d<float> state [[texture(5)]]) { return shade(in, u, lights, a, g, e, s, k, state, true).base; }

/// Averages only the texels that show something, so silhouettes do not pick up dark fringes.
struct Edge { float4 lit; float3 glow; float cover; };
static Edge litAt(constant EnvUniforms &u, float2 uv, texture2d<float> lit, texture2d<float> glow, texture2d<float> geometry) {
    float2 t = uv * u.map.xy - .5, i = floor(t), f = t - i; Edge o; o.lit = 0; o.glow = 0; o.cover = 0;
    for (int y = 0; y < 2; y++) for (int x = 0; x < 2; x++) {
        float2 q = (i + float2(x, y) + .5) * u.map.zw; float w = (x ? f.x : 1 - f.x) * (y ? f.y : 1 - f.y); float4 l = lit.sample(nearestClamp, q);
        if (geometry.sample(nearestClamp, q).z <= 0 && l.a < .5) continue;
        o.lit += l * w; o.glow += glow.sample(nearestClamp, q).rgb * w; o.cover += w;
    }
    if (o.cover > 0) { o.lit /= o.cover; o.glow /= o.cover; } return o;
}

struct FrameOut { float4 color [[color(0)]]; float depth [[color(1)]]; };

fragment FrameOut environmentFragment(FullOut in [[stage_in]], constant EnvUniforms &u [[buffer(0)]], constant EnvLight *lights [[buffer(1)]],
        const device PlantMotion *motion [[buffer(2)]], const device uchar *lightTable [[buffer(3)]],
        texture2d<float> lit [[texture(0)]], texture2d<float> glow [[texture(1)]], texture2d<float> geometry [[texture(2)]], texture2d<float> plants [[texture(3)]],
        texture2d<float> plantGeometry [[texture(4)]], texture2d<float> motionMap [[texture(5)]], texture2d<float> skyTexture [[texture(6)]],
        texture2d<float> state [[texture(7)]], texture2d<float> albedo [[texture(8)]], texture2d<float> extra [[texture(9)]], texture2d<float> ripples [[texture(10)]]) {
    float2 uv = in.uv; float3 ray = rayDirection(u, uv), dir = normalize(ray); float jitter = ehash(in.clip.xy + fract(u.eye.w) * 61);
    float4 g = geometry.sample(nearestClamp, uv), base; float3 c; Edge edge = litAt(u, uv, lit, glow, geometry); base = edge.lit; float depth = g.z;
    float4 sky = skyTexture.sample(linearClamp, uv);
    float3 background = sky.rgb; 
    if (g.z <= 0) { c = background + skyDetails(u, uv, dir, sky.a); c = mix(c, base.rgb + edge.glow, edge.cover); depth = 4000; }
    else {
        uint id = uint(g.w + .5), mat = id >> 7, object = id & 127; float3 p = u.eye.xyz + ray * g.z;
        c = base.rgb + edge.glow;
        float mirror = base.a, light = extra.sample(nearestClamp, uv).x * 255;
        float3 n = octDecode(g.xy); float level = 0;
        if (light > .5) { level = lightTable[object * 256 + uint(light + .5)] / 255.0; c += pow(albedo.sample(nearestClamp, uv).rgb, 1.3) * level * (mat == kFacade ? 1.5 : 1.7); }
        if (mirror > .02) {
            float4 s = state.sample(linearClamp, uv); float strength = .015; float rough = .02;
            float cover = smoothstep(.01, .05, s.x);
            if (mat == kWater) {
                float flow = u.forward.w == 4 ? 1.5 : .7; n = waterNormal(p, u.eye.w, flow, .16); strength = 1;
            } else if (mat == kIce) { n = iceLook(p, s.z, s.y, s.x).normal; float melt = saturate(1 - s.z) * (1 - cover); n = normalize(mix(n, waterNormal(p, u.eye.w, .25, .05), melt)); rough = .05; }
            else if (mat == kGlass || mat == kFacade || mat == kPaint) { rough = .04; }
            else { n = normalize(mix(n, float3(0, 1, 0), .8)); float2 q = p.xz * 5; n.xz += (float2(enoise(q), enoise(q + 9)) - .5) * .05; rough = .12; }
            float2 px = float2(1.0 / 256, 1.0 / 160);
            float2 rp = float2(ripples.sample(linearClamp, uv + float2(px.x, 0)).x - ripples.sample(linearClamp, uv - float2(px.x, 0)).x,
                               ripples.sample(linearClamp, uv + float2(0, px.y)).x - ripples.sample(linearClamp, uv - float2(0, px.y)).x);
            if (mat == kWater || mat == kIce) n = normalize(n + float3(-rp.x, 0, rp.y) * 3.0 * (mat == kWater ? 1 : saturate(1 - s.z)));
            float3 r = reflect(dir, normalize(n + (float3(ehash(in.clip.xy), ehash(in.clip.xy + 5), ehash(in.clip.xy + 9)) - .5) * rough * .4)); if (n.y > .5) r.y = abs(r.y);
            float fresnel = .03 + .97 * pow(1 - saturate(dot(-dir, n)), 5.0); if (mat == kPaint || mat == kGlass || mat == kFacade) fresnel = max(fresnel, .09); if (mat == kIce) fresnel = max(fresnel, .13);
            float4 q = reflection(u, p, r, lit, glow, geometry, plants, plantGeometry, skyTexture, jitter);
            float3 lights3 = 0;
            for (int i = 0; i < int(u.quality.y); i++) if (lights[i].color.w > .5 || mat != kFacade) {      // long glints of lamps on wet ground
                float3 d = lights[i].position.xyz - p; float len = length(d); if (len > lights[i].position.w * 2.6) continue;
                float3 h = normalize(d / len - dir); float k = pow(saturate(dot(n, h)), mat == kWater ? 180.0 : 420.0); lights3 += lights[i].color.rgb * k * .55 / (1 + len * .12);
            }
            float3 under = c;
            if (mat == kWater) {
                float shore = 1 - smoothstep(.0, .5, abs(dfdx(g.z)) * 8);
                float bed = efbm(p.xz * 2.4 + n.xz * 1.6, 4); under = (u.ambient.rgb * u.ambient.w * .5 + u.sunColor.rgb * u.sunDirection.w * .12) * mix(float3(.02, .045, .045), float3(.09, .085, .06), bed) ;
                float crest = smoothstep(.56, .8, waterHeight(p.xz, u.eye.w, u.forward.w == 4 ? 1.5 : .7) + rp.x * 3 - .06);
                under += (u.ambient.rgb * u.ambient.w + u.sunColor.rgb * u.sunDirection.w * .5) * crest * .3 * shore;
            }
            c = mix(under, q.rgb, saturate(fresnel * mirror * (1 - cover * .9))) + lights3 * mirror * (1 - cover);
        }
        if (u.pointer.w > .5 && object == uint(u.pointer.w)) c *= 1.14;
        c = mix(c, fogColor(u, dir), fogAmount(u, p, g.z));
        if (edge.cover < .999) c = mix(background, c, edge.cover);
    }
    float2 off = plantOffset(u, uv, motionMap, motion, plantGeometry); float4 v = plants.sample(linearClamp, uv - off);
    if (v.a > .01) {
        float d = plantGeometry.sample(nearestClamp, uv - off).z; if (d <= 0) d = motionMap.sample(linearClamp, uv).z;
        if (d > 0 && d < depth) {
            float3 p = u.eye.xyz + ray * d; float3 leaf = v.rgb / v.a; uint object = uint(plantGeometry.sample(nearestClamp, uv - off).w + .5) & 127;
            if (u.pointer.w > .5 && object == uint(u.pointer.w)) leaf *= 1.16;
            c = mix(c, mix(leaf, fogColor(u, dir), fogAmount(u, p, d)), v.a); if (v.a > .5) depth = d;
        }
    }
    FrameOut o; o.color = float4(min(c, 40.0), 1); o.depth = depth; return o;
}

// MARK: Moving meshes

struct MovingOut { float4 clip [[position]]; float3 world; float3 normal; float2 uv; float3 tint; uint attributes [[flat]]; float4 data [[flat]]; float depth; };
vertex MovingOut movingVertex(uint vid [[vertex_id]], uint iid [[instance_id]], const device MeshVertex *v [[buffer(0)]], const device MeshInstance *inst [[buffer(1)]], constant EnvUniforms &u [[buffer(2)]]) {
    MeshVertex a = v[vid]; MeshInstance k = inst[iid]; float3 q = float3(a.p); if (k.data.x > 0) q.y += abs(q.x) * abs(q.x) * k.data.x * 1.6;   // wing beat
    MovingOut o; float4 w = k.m * float4(q, 1); o.world = w.xyz; o.clip = u.viewProjection * w; o.normal = (k.m * float4(float3(a.n), 0)).xyz; o.uv = a.uv;
    o.tint = float3(a.tint.rgb) / 255 * k.tint.rgb; o.attributes = a.attributes; o.data = k.data; o.depth = dot(w.xyz - u.eye.xyz, u.forward.xyz); return o;
}
fragment float4 movingFragment(MovingOut in [[stage_in]], constant EnvUniforms &u [[buffer(0)]], constant EnvLight *lights [[buffer(1)]], texture2d<float> depthMap [[texture(0)]]) {
    if (in.depth > depthMap.sample(nearestClamp, in.clip.xy * u.size.zw).x + .02) discard_fragment();
    uint mat = in.attributes & 255, light = (in.attributes >> 8) & 255; float3 n = normalize(in.normal), dir = normalize(in.world - u.eye.xyz); if (dot(n, dir) > 0) n = -n;
    Material m = materialAt(mat, in.uv, in.world - 0, n, in.tint, in.data.w);
    float snow = smoothstep(.55, .85, n.y + (enoise(in.uv * 6 + in.data.w) - .5) * .3) * saturate(in.data.y); float3 a = mix(m.albedo * (mat == kGlass ? .06 : 1), float3(.86, .89, .93), snow);
    float3 c = lightSurface(u, a, n, 1, .75, .1) + localLights(u, lights, in.world, n, -dir, m.roughness, a, 1, .8) * (light > 0 ? .06 : 1);
    if (mat == kPaint || mat == kGlass) { float3 r = reflect(dir, n); float f = .05 + .6 * pow(1 - saturate(dot(-dir, n)), 4.0); c += mix(u.skyHorizon.rgb, u.skyTop.rgb, saturate(r.y)) * f * (1 - snow); }
    if (light > 0) c += in.tint * in.data.z * (mat == kPaper ? .85 * (.55 + .45 * saturate(-dot(n, dir))) : 5.0);
    return float4(mix(c, fogColor(u, dir), fogAmount(u, in.world, in.depth)), 1);
}

// MARK: Finish

fragment float4 brightFragment(FullOut in [[stage_in]], constant EnvUniforms &u [[buffer(0)]], texture2d<float> t [[texture(0)]]) {
    float2 px = 1 / float2(t.get_width(), t.get_height()); float3 c = 0;
    for (int y = -1; y <= 1; y += 2) for (int x = -1; x <= 1; x += 2) { float3 s = t.sample(linearClamp, in.uv + float2(x, y) * px).rgb; float l = max(s.r, max(s.g, s.b)); c += s * smoothstep(1.1, 2.8, l * u.grade.x) / (1 + l * .16); }
    return float4(c * .25, 1);
}
fragment float4 blurFragment(FullOut in [[stage_in]], constant float2 &axis [[buffer(0)]], texture2d<float> t [[texture(0)]]) {
    float3 c = t.sample(linearClamp, in.uv).rgb * .1964; const float o[3] = {1.411, 3.294, 5.176}, w[3] = {.2969, .0945, .0104};
    for (int i = 0; i < 3; i++) c += (t.sample(linearClamp, in.uv + axis * o[i]).rgb + t.sample(linearClamp, in.uv - axis * o[i]).rgb) * w[i];
    return float4(c, 1);
}
/// Light shafts: the visible sky, smeared away from the sun.
fragment float4 shaftFragment(FullOut in [[stage_in]], constant EnvUniforms &u [[buffer(0)]], texture2d<float> depthMap [[texture(0)]], texture2d<float> color [[texture(1)]]) {
    float3 s = project(u, u.eye.xyz + u.sunDirection.xyz * 1000); if (s.z < 0) return 0;
    float2 q = in.uv, d = (s.xy - q) / 28 * .92; float sum = 0; q += d * ehash(in.clip.xy);
    for (int i = 0; i < 28; i++) { sum += step(1000.0, depthMap.sample(nearestClamp, saturate(q)).x) * (1 - i / 34.0); q += d; }
    float2 k = (in.uv - s.xy) * float2(u.size.x / u.size.y, 1);
    return float4(u.sunColor.rgb * u.sunDirection.w * sum / 28 * exp(-dot(k, k) * 1.4) * u.quality.w, 1);
}
fragment float4 finishFragment(FullOut in [[stage_in]], constant EnvUniforms &u [[buffer(0)]], constant float &opacity [[buffer(1)]], texture2d<float> frame [[texture(0)]],
                               texture2d<float> small [[texture(1)]], texture2d<float> wide [[texture(2)]], texture2d<float> shafts [[texture(3)]]) {
    float2 px = u.size.zw; float3 c = frame.sample(linearClamp, in.uv).rgb;
    // Edge smoothing on luminance contrast.
    float3 a = frame.sample(linearClamp, in.uv + float2(-.5, -.5) * px).rgb, b = frame.sample(linearClamp, in.uv + float2(.5, -.5) * px).rgb, d = frame.sample(linearClamp, in.uv + float2(-.5, .5) * px).rgb, e = frame.sample(linearClamp, in.uv + .5 * px).rgb;
    float3 w = float3(.3, .59, .11); float la = dot(a, w), lb = dot(b, w), ld = dot(d, w), le = dot(e, w), contrast = max(max(la, lb), max(ld, le)) - min(min(la, lb), min(ld, le));
    c = mix(c, (a + b + d + e) * .25, saturate(contrast / (max(max(la, lb), max(ld, le)) + .04) * 1.5) * .8);
    c += small.sample(linearClamp, in.uv).rgb * .5 + wide.sample(linearClamp, in.uv).rgb * .55 + shafts.sample(linearClamp, in.uv).rgb;
    c *= u.grade.x * float3(1 + u.grade.w * .12, 1, 1 - u.grade.w * .12);
    c = c * (2.51 * c + .03) / (c * (2.43 * c + .59) + .14);
    float l = dot(c, w); c = mix(float3(l), c, u.grade.y);
    float2 v = (in.uv - .5) * float2(1.1, 1); c *= 1 - dot(v, v) * u.grade.z;
    c = pow(saturate(c), 1 / 2.2); c += (ehash(in.clip.xy + fract(u.eye.w) * 91) - .5) / 170;
    return float4(c * opacity, opacity);
}
