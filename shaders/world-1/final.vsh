#version 120
#if defined(IS_IRIS) && (defined(MC_GL_EXT_gpu_shader4) || defined(GL_EXT_gpu_shader4))
#extension GL_EXT_gpu_shader4 : enable
#define YS_FINAL_CONTEXT_FLAT_EXT
#endif

#define THE_NETHER

#include "/program/final.vsh"
