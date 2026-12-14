#version 120

#define THE_END

#define gbuffers_skybasic

#include "/shader.h"

uniform vec3 fogColor;
uniform int isEyeInWater;

varying vec4 color;

#include "/common/getSubmergedFogColor.glsl"
#include "/common/blindness_fog.glsl"

void main() {
   /* DRAWBUFFERS:0 */
   // The loader's horizon fan covers only part of the sky. Match its clear
   // colour; the textured End sky owns the background tint and stars.
   vec3 skyCol = (isEyeInWater != 0)
      ? getSubmergedFogColor(isEyeInWater, fogColor)
      : fogColor;
   skyCol *= 1.0 - getBlindnessDarknessStrength();
   gl_FragData[0] = vec4(skyCol, color.a);
}
