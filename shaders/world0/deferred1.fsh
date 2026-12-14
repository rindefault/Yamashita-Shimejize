#version 120
#if defined(MC_GL_ARB_shader_texture_lod) || defined(GL_ARB_shader_texture_lod)
#extension GL_ARB_shader_texture_lod : enable
#define YS_DEFERRED_CLOUD_LOD
#endif

#define YS_REFLECTION_CAPTURE_WORLD0
#if defined(IS_IRIS) && defined(IRIS_FEATURE_BLOCK_EMISSION_ATTRIBUTE) && defined(IRIS_FEATURE_COMPUTE_SHADERS)
#define YS_HALF_RES_CLOUDS_ACTIVE
#endif
#if defined(IS_IRIS) && defined(YS_DEFERRED_CLOUD_LOD) && defined(YS_REFLECTION_CAPTURE_WORLD0) && (defined(MC_GL_EXT_gpu_shader4) || defined(GL_EXT_gpu_shader4))
#extension GL_EXT_gpu_shader4 : enable
#define YS_DEFERRED_CLOUD_TILE_FETCH
#endif

#define OVERWORLD

#include "/program/composite_main.fsh"
