#version 120
#if MC_VERSION >= 1800
#include "/common/texture_grad_capabilities.glsl"
#ifdef YS_TEXTURE_GRAD_ARB
#extension GL_ARB_shader_texture_lod : enable
#endif

#define OVERWORLD

#include "/program/gbuffers_skybasic.fsh"
#endif
