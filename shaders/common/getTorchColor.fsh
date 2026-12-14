#include "/common/block_lighting.glsl"
#include "/common/held_light.glsl"

vec3 getTorchColorAt(vec3 ambient, float localStrength, vec3 samplePlayerPos,
                     float skyLightUV, vec3 worldGeometricNormal) {
    // YS_SURFACE_ZERO_WORK_TORCH
    #ifdef HAND_DYNAMIC_LIGHTING
    #if !defined(IS_IRIS) && defined(MC_VERSION)
    float heldLightLevel = getHeldLightLevel(heldBlockLightValue, heldBlockLightValue2);
    #else
    float heldLightLevel = max(float(heldBlockLightValue), float(heldBlockLightValue2));
    #endif
    if (localStrength == 0.0 && heldLightLevel == 0.0) return vec3(0.0);
    #else
    if (localStrength == 0.0) return vec3(0.0);
    #endif
    float strength = localStrength;
    #ifdef HAND_DYNAMIC_LIGHTING
        float heldStrength = getHeldBlockLightStrength(
            heldLightLevel, getHeldLightDistance(samplePlayerPos));
        strength = max(strength, heldStrength);
    #endif
    float daylightExposure = 0.0;
    #ifdef OVERWORLD
        daylightExposure = getBlockLightDaylightExposure(skyLightUV, dot(sunVec, upVec),
            getAtmosphereWeatherAmount(rainStrength, rainFactor));
    #endif
    float placedStrength = localStrength;
    #ifdef IS_GBUFFERS_TERRAIN
        // Torch shafts, campfire logs and furnace casings have their own
        // material lighting. Only surrounding surfaces need the extra light.
        if (hotGlowSourceMask > 0.0) placedStrength = 0.0;
    #endif
    return getBlockLightColor(ambient, strength, worldGeometricNormal, daylightExposure, placedStrength);
}

vec3 getTorchColor(vec3 ambient, float skyLightUV, vec3 worldGeometricNormal) {
    // Generic paths without atlas coordinates retain a world-space fallback.
    vec3 pos = worldPos + cameraPosition;
    #if LIGHT_PIXEL_DENSITY > 0
        pos = (floor(pos * float(LIGHT_PIXEL_DENSITY) + 0.01) + 0.5)
            / float(LIGHT_PIXEL_DENSITY);
    #endif
    return getTorchColorAt(ambient, torchStrength, pos - cameraPosition,
                           skyLightUV, worldGeometricNormal);
}
