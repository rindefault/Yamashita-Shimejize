#version 120
#if MC_VERSION >= 1800
#ifdef GL_ARB_shader_texture_lod
#extension GL_ARB_shader_texture_lod : enable
#endif

#define OVERWORLD

#include "/program/gbuffers_clouds.fsh"
#endif
