#version 120
#if defined(MC_GL_ARB_shader_texture_lod) || defined(GL_ARB_shader_texture_lod)
#extension GL_ARB_shader_texture_lod : enable
#endif

#define THE_NETHER
#define IS_GBUFFERS_HAND

#include "/program/gbuffers_textured_legacy.fsh"
