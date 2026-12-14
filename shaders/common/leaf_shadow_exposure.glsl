#ifndef YS_LEAF_SHADOW_EXPOSURE_GLSL
#define YS_LEAF_SHADOW_EXPOSURE_GLSL

// Surface-only material model: already shaded leaf RGB remains in the ordinary
// forward fog/glass path. Auxiliary shadow consumers and disabled shadows do
// not acquire an exposure gate merely because their shadow data is available.
#if defined(OVERWORLD) && defined(IS_GBUFFERS_TERRAIN) && defined(YS_SHADOW_MAP_ACTIVE) && (SHADOW_MODE == 1 || SHADOW_MODE == 2)
#define YS_LEAF_SHADOW_EXPOSURE_ACTIVE
#endif

#if defined(OVERWORLD)
float getLeafShadowExposure(vec2 lightmapUV) {
   // Normalize the existing snapped lightmap texel, not smooth skyAccess.
   // Use the upper 5% of the light range with quadratic easing x*(2-x).
   // Block light can keep a receiver eligible, but never bypasses its shadow.
   vec2 lightLevel = clamp((lightmapUV - vec2(0.03125)) * (16.0 / 15.0),
                          vec2(0.0), vec2(1.0));
   float exposure = clamp((max(lightLevel.y, min(lightLevel.x * 2.0, 1.0))
                          - 0.95) * 20.0, 0.0, 1.0);
   return exposure * (2.0 - exposure);
}
#endif

#endif
