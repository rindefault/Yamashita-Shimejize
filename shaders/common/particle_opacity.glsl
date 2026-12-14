#ifndef YS_PARTICLE_OPACITY_GLSL
#define YS_PARTICLE_OPACITY_GLSL

#ifndef MC_RENDER_STAGE_PARTICLES
   #define MC_RENDER_STAGE_PARTICLES 19
#endif

#if (defined(IS_GBUFFERS_TEXTURED) || defined(IS_GBUFFERS_TEXTURED_LIT)) && !defined(IS_GBUFFERS_ENTITIES) && !defined(IS_GBUFFERS_HAND) && !defined(IS_GBUFFERS_TERRAIN)
   #define YS_PARTICLE_OPACITY_ACTIVE
#endif

float getParticleOpacity(int stage, float vertexAlpha) {
   #ifdef YS_PARTICLE_OPACITY_ACTIVE
      // Particle alpha controls fading and invisible emitter helpers, not AO.
      #if defined(YS_LOADER_HAS_RENDER_STAGE_PARTICLES) || defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11904
         return stage == MC_RENDER_STAGE_PARTICLES ? clamp(vertexAlpha, 0.0, 1.0) : 1.0;
      #else
         return clamp(vertexAlpha, 0.0, 1.0);
      #endif
   #else
      return 1.0;
   #endif
}

#endif
