#version 120

#define THE_NETHER
#define gbuffers_skybasic

#include "/shader.h"

uniform vec3 fogColor;
uniform int isEyeInWater;

#include "/common/nether_atmosphere.glsl"
#include "/common/getSubmergedFogColor.glsl"
#include "/common/blindness_fog.glsl"

void main() {
   /* DRAWBUFFERS:0 */
   vec3 skyCol = (isEyeInWater != 0)
      ? getSubmergedFogColor(isEyeInWater, fogColor)
      : getNetherAirFogColor(fogColor);
   skyCol *= 1.0 - getBlindnessDarknessStrength();
   gl_FragData[0] = vec4(skyCol, 1.0);
}
