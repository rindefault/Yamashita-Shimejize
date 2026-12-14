#version 120
#if defined(MC_GL_ARB_shader_texture_lod) || defined(GL_ARB_shader_texture_lod)
#extension GL_ARB_shader_texture_lod : enable
#endif

#define THE_NETHER
#define IS_GBUFFERS_BLOCK
#define IS_GBUFFERS_BLOCK_TRANSLUCENT

#include "/program/gbuffers_block_legacy.fsh"
