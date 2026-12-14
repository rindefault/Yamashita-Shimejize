#version 120
#if defined(MC_GL_ARB_shader_texture_lod) || defined(GL_ARB_shader_texture_lod)
#extension GL_ARB_shader_texture_lod : enable
#endif

#define OVERWORLD
#define YS_WORLD0_WATER

#include "/program/gbuffers_water_legacy.fsh"
