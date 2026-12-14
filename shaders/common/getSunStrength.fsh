#include "/common/pass_classes.glsl"

#ifdef YS_SHADOW_MAP_ACTIVE
#include "/common/shadow_sampling.glsl"
#endif

void getSunLighting(float dayBrightness,
                    out float directStrength,
                    out float shadowVisibility) {
   // Direct orientation/day availability and shadow-map occlusion are separate
   // signals. Mixing them made night, back faces and disabled shadows all look
   // like the same fully occluded state.
   directStrength = max(diffuse, 0.0) * max(dayBrightness, 0.0);
   shadowVisibility = 1.0;

   // Billboards/text/hand remain unshadowed. An entity is a geometric receiver,
   // even when its entry point shares the generic textured program body.
   if (dayBrightness <= 0.0) return;
   #if !defined(IS_GBUFFERS_ENTITIES) && !defined(IS_GBUFFERS_BLOCK)
      if (isTexturedPass(passType)) return;
   #endif

   #ifdef YS_SHADOW_MAP_ACTIVE
      float horizonShadowFade = smoothstep(0.005, 0.06, dot(sunVec, upVec));
      if (horizonShadowFade > 0.0) {
         shadowVisibility = mix(1.0, getShadowVisibilityAt(worldPos), horizonShadowFade);
      }
      directStrength *= shadowVisibility;
   #endif
}

#ifdef YS_SHADOW_MAP_ACTIVE
void getSunLighting(float dayBrightness,
                    ShadowPixelContext pixelContext,
                    out float directStrength,
                    out float shadowVisibility) {
   directStrength = max(diffuse, 0.0) * max(dayBrightness, 0.0);
   shadowVisibility = 1.0;

   if (dayBrightness <= 0.0) return;
   #if !defined(IS_GBUFFERS_ENTITIES) && !defined(IS_GBUFFERS_BLOCK)
      if (isTexturedPass(passType)) return;
   #endif

   float horizonShadowFade = smoothstep(0.005, 0.06, dot(sunVec, upVec));
   if (horizonShadowFade > 0.0) {
      shadowVisibility = mix(1.0, getShadowVisibilityAt(worldPos, pixelContext), horizonShadowFade);
   }
   directStrength *= shadowVisibility;
}

void getSunLightingWithUV(float dayBrightness,
                          ShadowPixelContext pixelContext,
                          out float directStrength,
                          out float shadowVisibility,
                          out vec2 outShadowMapUV,
                          out float outNormalizedDistance) {
   directStrength = max(diffuse, 0.0) * max(dayBrightness, 0.0);
   shadowVisibility = 1.0;
   outShadowMapUV = vec2(-1.0);
   outNormalizedDistance = 2.0;

   if (dayBrightness <= 0.0) return;
   #if !defined(IS_GBUFFERS_ENTITIES) && !defined(IS_GBUFFERS_BLOCK)
      if (isTexturedPass(passType)) return;
   #endif

   float horizonShadowFade = smoothstep(0.005, 0.06, dot(sunVec, upVec));
   if (horizonShadowFade > 0.0) {
      shadowVisibility = mix(1.0, getShadowVisibilityAtWithUV(worldPos, pixelContext,
         outShadowMapUV, outNormalizedDistance), horizonShadowFade);
   }
   directStrength *= shadowVisibility;
}
#endif

float getSunStrength(float dayBrightness) {
   float directStrength;
   float shadowVisibility;
   getSunLighting(dayBrightness, directStrength, shadowVisibility);
   return directStrength;
}
