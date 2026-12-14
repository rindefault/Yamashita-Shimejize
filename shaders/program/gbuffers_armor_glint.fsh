#define gbuffers_armor_glint

#include "/shader.h"

uniform sampler2D texture;
uniform float fogStart;
uniform float fogEnd;
uniform float far, timeAngle, rainStrength;
uniform int fogShape, isEyeInWater;

varying vec2 texUV;
varying vec4 glintColor;
varying vec3 worldPos;

#include "/common/math.glsl"
#include "/common/getFogMix.vsh"
#include "/common/blindness_fog.glsl"

#include "/common/end_bloom_geometry.glsl"
#if defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11605
#ifndef YS_END_BLOOM_FOREGROUND
#if REFLECTIONS > 0
/* RENDERTARGETS: 0,9 */
#else
/* DRAWBUFFERS:0 */
#endif
#endif
#else
/* DRAWBUFFERS:0 */
#endif

void main() {
   vec4 glint = texture2D(texture, texUV) * glintColor;
   glint.rgb *= glintColor.a;
   float fogVis = (1.0 - getFogMix(worldPos)) * (1.0 - getBlindnessFogFactor(length(worldPos)));
   glint.rgb *= fogVis;
   glint.a *= fogVis;
   #if (REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)) || defined(YS_END_BLOOM_FOREGROUND)
      gl_FragData[0] = glint;
      #ifdef YS_END_BLOOM_FOREGROUND
          endGeometryColor = glint;
      #endif
   #else
      gl_FragColor = glint;
   #endif
   #if REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)
      gl_FragData[1] = vec4(0.0);
   #endif
}
