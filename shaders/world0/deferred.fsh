#version 120
#if defined(MC_GL_ARB_shader_texture_lod) || defined(GL_ARB_shader_texture_lod)
#extension GL_ARB_shader_texture_lod : enable
#endif

#define YS_REFLECTION_CAPTURE_WORLD0
#include "/program/deferred_heat_cache.fsh"
