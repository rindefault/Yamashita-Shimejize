#ifndef YS_INTERIOR_LIGHTING_GLSL
#define YS_INTERIOR_LIGHTING_GLSL

float getInteriorLightingWeight(float skyLightUV) {
    #ifdef OVERWORLD
        // Lightmap sky access is local and independent of camera exposure or
        // time of day. Open-air night lighting therefore keeps its old curve.
        float skyAccess = clamp((skyLightUV - 0.03125) * (16.0 / 15.0), 0.0, 1.0);
        return 1.0 - smoothstep(0.10, 0.40, skyAccess);
    #else
        return 0.0;
    #endif
}

vec3 getInteriorMinimumLightTint(float interiorWeight) {
    // Keep the old minimum-light luminance: only unlit stone becomes slightly
    // cooler, so the contrast with local warm light is not a global darkening.
    vec3 coolTint = vec3(0.90, 0.98, 1.16);
    coolTint /= dot(coolTint, vec3(0.299, 0.587, 0.114));
    return mix(vec3(1.0), coolTint, interiorWeight);
}

#endif
