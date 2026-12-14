#version 120
#if defined(IS_IRIS) && (defined(MC_GL_EXT_gpu_shader4) || defined(GL_EXT_gpu_shader4))
#extension GL_EXT_gpu_shader4 : enable
#define YS_TERRAIN_ATMOSPHERE_FLAT_EXT
#endif
#include "/common/texture_grad_capabilities.glsl"
#ifdef YS_TEXTURE_GRAD_ARB
#extension GL_ARB_shader_texture_lod : enable
#endif

#define THE_NETHER
#define IS_GBUFFERS_TERRAIN

#include "/program/gbuffers_terrain_legacy.vsh"
