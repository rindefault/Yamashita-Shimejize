#ifndef YS_TERRAIN_ATMOSPHERE_GLSL
#define YS_TERRAIN_ATMOSPHERE_GLSL

// Frame palette for supported Overworld terrain fragments, never an
// interpolated lighting map. Other routes keep the original constructors.
// Legacy explicit fetch needs EXT_gpu_shader4 enabled by the wrapper;
// modern terrain supplies the native texelFetch route.
#if defined(IS_IRIS) && defined(IRIS_FEATURE_BLOCK_EMISSION_ATTRIBUTE) && defined(OVERWORLD) && defined(IS_GBUFFERS_TERRAIN) && (defined(YS_TERRAIN_ATMOSPHERE_FLAT_EXT) || defined(YS_TERRAIN_ATMOSPHERE_NATIVE))
#define YS_TERRAIN_ATMOSPHERE_ACTIVE
#define YS_TERRAIN_FRAME_PALETTE_ACTIVE
#include "/common/frame_palette_read.glsl"

AtmosphereState getTerrainAtmosphereState() {
  return getFramePaletteAtmosphereState();
}

#endif
#endif
