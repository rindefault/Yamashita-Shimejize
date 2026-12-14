#ifndef YS_BLOCK_LIGHTING_GLSL
#define YS_BLOCK_LIGHTING_GLSL

#include "/common/math.glsl"
#include "/common/weather_lighting.glsl"

float getBlockLightStrength(float lightmapUV) {
    // Vanilla light levels occupy inset texel centres: 8/256 .. 248/256.
    // Decode before the transfer so level zero stays dark and level 15 alone
    // reaches the source peak, including Voxy's already-inset lightmap UVs.
    return clamp((lightmapUV - TORCH_UV_SCALE.x)
        / (TORCH_UV_SCALE.y - TORCH_UV_SCALE.x), 0.0, 1.0);
}

float getHeldBlockLightStrength(float sourceLightLevel, float distanceToSource) {
    // Approximate the propagated block-light level at the receiver. This
    // source distance is not a shadow test or the voxel light path.
    return clamp((sourceLightLevel - max(distanceToSource, 0.0)) / 15.0, 0.0, 1.0);
}

float getBlockLightIntensity(float sourceStrength) {
    float strength = clamp(sourceStrength, 0.0, 1.0);
    float strength2 = strength * strength;
    float strength6 = strength2 * strength2 * strength2;
    // A compact shoulder and a bright local core, shared by held/baked light
    // in every environment. Cave exposure never selects a different curve.
    return strength2 * (0.45 + 1.55 * strength6);
}

float getReceiverBlockLightIntensity(float strength, float placedStrength) {
    float core = getBlockLightIntensity(strength);
    // Low propagated levels light both the stone beside a faint emitter and
    // the outer edge of a brighter placed light. Held light uses the core.
    float unlit = 1.0 - clamp(placedStrength, 0.0, 1.0);
    float unlit2 = unlit * unlit;
    float unlit4 = unlit2 * unlit2;
    float floorIntensity = 0.46 * (1.0 - unlit4);
    const float knee = 0.025;
    float lift = max(floorIntensity - core, 0.0);
    return core + lift * lift / (lift + knee);
}

float getBlockLightFaceShade(vec3 worldGeometricNormal) {
    #if FLAT_LIGHTING == 1 || defined(IS_GBUFFERS_TEXTURED) || defined(IS_GBUFFERS_TEXTURED_LIT)
        // Billboard normals follow the camera, not a fixed material face.
        return 1.0;
    #else
        float inverseLength = inversesqrt(max(dot(worldGeometricNormal, worldGeometricNormal), 1e-12));
        float upFacing = clamp(worldGeometricNormal.y * inverseLength, -1.0, 1.0);
        return 0.80 + 0.20 * upFacing;
    #endif
}

float getBlockLightDaylightExposure(float skyLightUV, float sunDot, float weatherAmount) {
    #ifdef OVERWORLD
        float skyAccess = getBlockLightStrength(skyLightUV);
        float daylight = smoothstep(-0.06, 0.10, sunDot) * clamp(sunDot, 0.0, 1.0);
        return daylight * skyAccess * skyAccess * getRainSolarTransmission(weatherAmount);
    #else
        return 0.0;
    #endif
}

vec3 getBlockLightColor(vec3 ambient, float sourceStrength,
                        vec3 worldGeometricNormal, float daylightExposure, float placedStrength) {
    float strength = clamp(sourceStrength, 0.0, 1.0);
    vec3 sourceColor = mix(TORCH_OUTER_COLOR, TORCH_COLOR, strength);
    float daylightScale = 1.0 / (1.0 + 4.0 * max(daylightExposure, 0.0));
    return sourceColor * getReceiverBlockLightIntensity(strength, placedStrength)
        * getBlockLightFaceShade(worldGeometricNormal) * daylightScale
        * max(0.0, 1.0 - luma(ambient));
}

#endif
