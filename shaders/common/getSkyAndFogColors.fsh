#ifndef YASHIJI_SKY_AND_FOG_COLORS_FSH
#define YASHIJI_SKY_AND_FOG_COLORS_FSH

#include "/common/atmosphere_state.glsl"
#include "/common/pixel_style.glsl"

vec3 getSkyFromVectors(
  float viewUpDot,
  float viewLightDot,
  float dither,
  vec3 sunVecLocal,
  vec3 upVecLocal
) {
  #ifdef YS_TERRAIN_ATMOSPHERE_ACTIVE
  AtmosphereState state = getTerrainAtmosphereState();
  #else
  AtmosphereState state = getAtmosphereSkyState(
    timeAngle, skyColor, fogColor, rainStrength, rainFactor
  );
  #endif

  #ifdef gbuffers_skybasic
  vec3 finalSky = evaluateAtmosphereSky(state, viewUpDot, viewLightDot);
  #else
  vec3 finalSky = evaluateAtmosphereFog(state, viewUpDot, viewLightDot);
  #endif

  // Identical artistic bands for the visible sky and every fog target.
  // This does not quantize or dither the underlying terrain texture.
  return getStyledAtmosphereColor(finalSky, gl_FragCoord.xy);
}

vec3 getSky(float viewUpDot, float viewLightDot, float dither) {
  return getSkyFromVectors(viewUpDot, viewLightDot, dither, sunVec, upVec);
}

#endif
