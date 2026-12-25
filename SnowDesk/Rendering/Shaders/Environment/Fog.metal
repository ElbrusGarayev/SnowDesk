// Distance haze plus drifting layers of ground mist.

static float fogAmount(constant EnvUniforms &u, float3 p, float depth) {
    float dist = length(p - u.eye.xyz), haze = 1 - exp(-pow(dist * u.fogColor.w, 1.25));
    float3 q = float3(p.x * .06 - u.wind.z * .02, p.y * .16, p.z * .05) + float3(u.eye.w * .012, 0, 0);
    float layer = exp(-max(0.0, p.y - .2) * .3) * smoothstep(5.0, 38.0, dist) * smoothstep(.28, .78, efbm3(q, 4));
    return saturate(haze + layer * u.atmosphere.z * (1 - haze));
}
static float3 fogColor(constant EnvUniforms &u, float3 dir) {
    float sun = pow(saturate(dot(dir, u.sunDirection.xyz)), 6.0) * u.sunDirection.w, moon = pow(saturate(dot(dir, u.moonDirection.xyz)), 8.0) * u.moonDirection.w;
    return u.fogColor.rgb + u.sunColor.rgb * sun * .22 + u.moonColor.rgb * moon * .1;
}
