#ifndef EMISSIVE_ACTIVITY_GLSL
#define EMISSIVE_ACTIVITY_GLSL

// Activity follows the actual consumers, never the centre pixel's emission,
// biome, lightmap or apparent absence of nearby sources. Fractional strength
// options are GLSL constants, not integer preprocessor expressions.
bool isColoredLightingActive() {
#if ENABLE_COLORED_LIGHTING > 0
    return COLORED_LIGHTING_STRENGTH > 0.0;
#else
    return false;
#endif
}

bool isLocalHeatActive(int cameraMedium) {
#if ENABLE_HEAT_HAZE > 0
    return HEAT_HAZE_STRENGTH > 0.0 && cameraMedium == 0;
#else
    return false;
#endif
}

#endif
