#define gbuffers_spidereyes

#include "/shader.h"

uniform sampler2D texture;
uniform float darknessLightFactor;
uniform float fogStart;
uniform float fogEnd;
uniform float far, timeAngle, rainStrength;
uniform int fogShape, isEyeInWater;

varying vec2 texcoord;
varying vec4 glColor;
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
  vec4 color = texture2D(texture, texcoord) * glColor;

  color.rgb *= 1.0 - 0.6 * pow2(pow2(min1(luma(color.rgb) * 1.2)));
  color.rgb *= pow2(1.0 - darknessLightFactor);
  float fogVis = (1.0 - getFogMix(worldPos)) * (1.0 - getBlindnessFogFactor(length(worldPos)));
  color.rgb *= fogVis;
  color.a *= fogVis;

  #if (REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)) || defined(YS_END_BLOOM_FOREGROUND)
    gl_FragData[0] = color;
    #ifdef YS_END_BLOOM_FOREGROUND
        endGeometryColor = color;
    #endif
  #else
    gl_FragColor = color;
  #endif
  #if REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)
    gl_FragData[1] = vec4(0.0);
  #endif
}
