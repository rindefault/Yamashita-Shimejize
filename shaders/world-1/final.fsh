#version 120
#if defined(IS_IRIS) && (defined(MC_GL_EXT_gpu_shader4) || defined(GL_EXT_gpu_shader4))
#extension GL_EXT_gpu_shader4 : enable
#define YS_FINAL_CONTEXT_FLAT_EXT
#endif
#if defined(MC_GL_ARB_shader_texture_lod) || defined(GL_ARB_shader_texture_lod)
#extension GL_ARB_shader_texture_lod : enable
#endif

#define THE_NETHER

#include "/program/final.fsh"
