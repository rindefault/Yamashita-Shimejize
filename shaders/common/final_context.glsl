#ifndef YS_FINAL_CONTEXT_GLSL
#define YS_FINAL_CONTEXT_GLSL

// Frame-only biome weights, not a surface mask or interpolated colour grade.
// Flat transport is the Iris default; OptiFine/no-extension routes keep the original
// fragment function. Never move per-pixel fog/hand/glass visibility here.
#if defined(IS_IRIS) && defined(YS_FINAL_CONTEXT_FLAT_EXT) && ENABLE_COLOR_GRADING > 0
#define YS_FINAL_CONTEXT_ACTIVE

flat varying vec3 ysFinalBiomePaletteTint;

#ifdef YS_FINAL_CONTEXT_VERTEX
#if defined(THE_NETHER) || defined(NETHER)
uniform float isSoulSandValley;
uniform float isCrimsonForest;
uniform float isWarpedForest;
uniform float isBasaltDeltas;
#elif !defined(THE_END) && !defined(END)
uniform float isCold;
uniform float isWarm;
uniform float isDesert;
uniform float isMesa;
uniform float isSwamp;
uniform float isMushroom;
uniform float isSavanna;
uniform float isJungle;
uniform float isPaleGarden;
uniform float isCherryGrove;
uniform float isLushCaves;
uniform float isDeepDark;
#endif

#include "/common/biome_palette.glsl"

void writeFinalContext() {
   ysFinalBiomePaletteTint = getBiomePaletteTint();
}
#else
vec3 getFinalBiomePaletteTint() {
   return ysFinalBiomePaletteTint;
}
#endif

#endif
#endif
