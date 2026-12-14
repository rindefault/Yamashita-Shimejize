#version 120
#if defined(IS_IRIS) && (defined(MC_GL_EXT_gpu_shader4) || defined(GL_EXT_gpu_shader4))
#extension GL_EXT_gpu_shader4 : enable
#define YS_FINAL_CONTEXT_FLAT_EXT
#endif
#if defined(MC_GL_ARB_shader_texture_lod) || defined(GL_ARB_shader_texture_lod)
#extension GL_ARB_shader_texture_lod : enable
#endif

#define OVERWORLD

#include "/program/final.fsh"

#if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300
/*
const vec4 colortex0ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
*/
#endif

#ifdef DISTANT_HORIZONS
/*
const int colortex15Format = RGBA16F;
const bool colortex15Clear = true;
const vec4 colortex15ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
*/

/*
const int colortex14Format = RGBA16F;
const bool colortex14Clear = true;
const vec4 colortex14ClearColor = vec4(0.0,0.0,0.0,0.0);
*/
#endif
