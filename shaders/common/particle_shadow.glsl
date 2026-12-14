#ifndef YS_PARTICLE_SHADOW_GLSL
#define YS_PARTICLE_SHADOW_GLSL

#if defined(YS_SHADOW_MAP_ACTIVE) && (defined(IS_GBUFFERS_TEXTURED) || defined(IS_GBUFFERS_TEXTURED_LIT)) && !defined(IS_GBUFFERS_ENTITIES) && !defined(IS_GBUFFERS_HAND)
#define YS_WORLD_PARTICLE_SHADOWS

// Dynamic billboard/leaf triangles need the same bound-texture UV receiver
// as animated skins. Share its bound-sampler size query and derivative math;
// a terrain atlas size is not a valid substitute for the particle atlas.
#include "/common/entity_texel.glsl"

#ifndef MC_RENDER_STAGE_PARTICLES
   #define MC_RENDER_STAGE_PARTICLES 19
#endif

vec3 getParticleShadowSamplePosition(sampler2D particleTexture, vec2 uv, vec3 playerPos) {
   // Call before discard, not inside the per-fragment illumination gate below.
   return getEntityShadowSamplePosition(particleTexture, uv, playerPos);
}

bool isParticleShadowStage(int stage) {
   #if defined(YS_LOADER_HAS_RENDER_STAGE_PARTICLES) || defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11904
      return stage == MC_RENDER_STAGE_PARTICLES;
   #else
      // Legacy OptiFine (< 1.19.4, including 1.8.9) does not expose renderStage
      // or MC_RENDER_STAGE_PARTICLES (renderStage stays 0). World particles run
      // through gbuffers_textured / gbuffers_textured_lit (sky, clouds, weather,
      // entities and hand have dedicated programs; world border is beyond shadowDistance).
      return true;
   #endif
}

float getParticleShadowVisibility(
   int stage, float dayBrightness, vec2 lightmapUV,
   vec3 playerPos, ShadowPixelContext pixelContext
) {
   // Only actual world particles receive these surface shadows. The shared
   // textured programs also draw text, weather, the world border and overlays.
   // These tests contain no derivatives or scene-depth reads. In particular,
   // glass in front of a particle must never replace its own receiver position.
   if (!isParticleShadowStage(stage) || dayBrightness <= 0.0
       || lightmapUV.y <= 0.03125 || SHADOW_DARKNESS <= 0.0
       || (SUN_BRIGHTNESS <= 0.0 && MOON_BRIGHTNESS <= 0.0 && SHADOW_BLUENESS <= 0.0)) return 1.0;
   return getShadowVisibilityAt(playerPos, pixelContext);
}

#endif
#endif
