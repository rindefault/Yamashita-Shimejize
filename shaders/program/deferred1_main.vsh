#if defined(IS_IRIS) && defined(YS_REFLECTION_CAPTURE_WORLD0) && (defined(MC_GL_ARB_shader_texture_lod) || defined(GL_ARB_shader_texture_lod)) && (defined(MC_GL_EXT_gpu_shader4) || defined(GL_EXT_gpu_shader4))
#extension GL_EXT_gpu_shader4 : enable
#define OVERWORLD
#include "/shader.h"
#if CLOUD_STYLE == 2
  #define YS_CLOUD_FRAME_VERTEX
  uniform float timeAngle;
  uniform float rainStrength;
  uniform float rainFactor;
  uniform vec3 skyColor;
  uniform vec3 fogColor;
  #include "/common/atmosphere_state.glsl"
  #include "/common/cloud_frame_atmosphere.glsl"
#endif
#endif
varying vec2 texcoord;
void main() {
  #ifdef YS_CLOUD_FRAME_VERTEX
    writeCloudFrameAtmosphere();
  #endif
  #if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300
    texcoord = gl_MultiTexCoord0.xy;
  #else
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).st;
  #endif
  gl_Position = ftransform();
}
