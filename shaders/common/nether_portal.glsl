#ifndef YS_NETHER_PORTAL_GLSL
#define YS_NETHER_PORTAL_GLSL

// The animated portal is its own light source. Apply the existing glow to the
// atlas texel, before face lighting or the camera medium can colour it.
vec3 getNetherPortalSourceRadiance(vec3 texel) {
    float gain = mix(0.06, 0.14, smoothstep(0.08, 0.70, 1.0 - luma(texel)));
    return texel + texel * gain;
}

// Only the emitting texel has this longer range. Fog scattering keeps its
// biome colour and the extra radiance fades to zero before the terrain ends.
#ifdef THE_NETHER
float getNetherPortalAirGlow(vec3 source, float distanceToPortal, float appliedFog,
                            float mediumRange, float terrainRange) {
    float peak = max(source.r, max(source.g, source.b));
    float emission = 0.75 * smoothstep(0.20, 0.95, peak);
    float distanceInFog = distanceToPortal / max(mediumRange, 1.0);
    float edge = 1.0 - smoothstep(0.70 * terrainRange, terrainRange, distanceToPortal);
    return appliedFog * emission * edge / (1.0 + 1.5 * distanceInFog * distanceInFog);
}
#endif

#endif
