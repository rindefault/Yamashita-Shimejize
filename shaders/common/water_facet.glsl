#ifndef YS_WATER_FACET_GLSL
#define YS_WATER_FACET_GLSL

// World-anchored water surface grain/luma shared by native (beyond atlas
// resolution) and DH. Converges to the vanilla water_still mean (0.6945) as
// footprint grows so distant tone and specular crest energy match native.
float getWaterGrainHash(vec2 cell) {
    vec3 h = fract(vec3(mod(cell, 256.0), 13.0) * vec3(0.1031, 0.11369, 0.13787));
    h += dot(h, h.yzx + 19.19);
    return fract((h.x + h.z) * h.y) * 2.0 - 1.0;
}

float getFilteredWaterGrain(vec2 coord, float cellSpan) {
    float band = 1.0 - smoothstep(0.35, 1.15, cellSpan);
    if (band <= 0.0) return 0.0;
    vec2 c = floor(coord);
    vec2 t = smoothstep(vec2(0.15), vec2(0.85), fract(coord));
    float v = mix(mix(getWaterGrainHash(c), getWaterGrainHash(c + vec2(1.0, 0.0)), t.x),
                  mix(getWaterGrainHash(c + vec2(0.0, 1.0)), getWaterGrainHash(c + vec2(1.0, 1.0)), t.x), t.y);
    return band * v;
}

vec2 getWaterSurfaceGrainLuma(vec3 player, vec3 camera, float span) {
    vec2 p = player.xz + mod(camera.xz, 256.0);
    float fine = getFilteredWaterGrain(p * 16.0, span);
    float mid = getFilteredWaterGrain(p * 4.0 + vec2(19.0, 37.0), span * 0.25);
    float lumaVal = clamp(0.6945 + 0.075 * fine + 0.045 * mid, 0.615, 0.96);
    return vec2(lumaVal, lumaVal);
}

#if !defined(WATER_GLINT_WAVES) || WATER_GLINT_WAVES > 0
// Shared animated 3D water wave slope quantized to world texel grids (1/16 and
// 1/4 block) for direct sun glint only. Band-limited by waterSpan so unresolved
// slopes smoothly convert into GGX microfacet roughness instead of aliasing.
vec2 getWaterAnimatedGlintSlope(vec3 player, vec3 camera, float animTime, float waterSpan,
                                out float fineBand, out float midBand) {
    vec2 p = player.xz + mod(camera.xz, 256.0);
    fineBand = 1.0 - smoothstep(0.45, 1.35, waterSpan);
    midBand  = 1.0 - smoothstep(0.45, 1.35, waterSpan * 0.25);
    if (midBand <= 0.0) return vec2(0.0);

    vec2 q16 = (floor(p * 16.0) + 0.5) * 0.0625;
    vec2 q4  = (floor(p * 4.0)  + 0.5) * 0.25;

    vec2 dirA = vec2( 2.35,  1.15);
    vec2 dirB = vec2(-1.45,  2.75);
    vec2 dirC = vec2( 0.85, -1.35);
    vec2 dirD = vec2( 1.65,  0.55);

    vec2 fineSlope = (cos(dot(q16, dirA) + animTime * 1.40) * dirA * 0.048
                    + cos(dot(q16, dirB) - animTime * 1.05 + 1.9) * dirB * 0.036) * fineBand;
    vec2 midSlope  = (cos(dot(q4,  dirC) + animTime * 0.80 + 3.4) * dirC * 0.068
                    + cos(dot(q4,  dirD) - animTime * 0.62 + 0.7) * dirD * 0.048) * midBand;
    return fineSlope + midSlope;
}
#endif

#endif
