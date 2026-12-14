#include "/shader.h"

#if defined(IS_IRIS)
/* RENDERTARGETS:12 */
/* Iris render-target directives, not GLSL enum declarations.
const int colortex12Format = RGBA32F;
const bool colortex12Clear = true;
const vec4 colortex12ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
const bool colortex12MipmapEnabled = false;
*/
#if defined(IS_IRIS) && defined(IRIS_FEATURE_BLOCK_EMISSION_ATTRIBUTE) && defined(IRIS_FEATURE_SEPARATE_HARDWARE_SAMPLERS)
// Declared exclusively in this Iris-only pass so legacy OptiFine 1.8.9's
// linear directive scanner never sees shadowHardwareFiltering1 = true or
// an ambiguous second shadowtex1Nearest value.
const bool shadowHardwareFiltering1 = true;
const bool shadowtex1Nearest = false;
#endif

uniform float timeAngle;
uniform vec3 skyColor;
uniform vec3 fogColor;
uniform float rainStrength;
uniform float rainFactor;
#include "/common/atmosphere_state.glsl"

// Every field is the original GPU value. This is a frame palette, not a
// screen-space lighting image or an accumulation of physical emitters.
vec4 getFramePaletteCell(int cell, AtmosphereState state) {
  vec3 sunColor = getAtmosphereSunColor(state);
  float sunPresence = smoothstep(-0.08, 0.12, state.solarHeight);
  vec3 clearLight = mixCelestialLight(vec3(0.095, 0.120, 0.180), sunColor, sunPresence);
  vec3 rainLight = mixCelestialLight(vec3(0.055, 0.070, 0.100),
                       vec3(0.42, 0.43, 0.46), sunPresence);
  vec3 rainSun = mix(sunColor, vec3(atmosphereLuminance(sunColor)), 0.55);
  vec3 exteriorRain = mixCelestialLight(vec3(0.055, 0.070, 0.100), rainSun, sunPresence);
  if (cell == 0) return vec4(state.zenithColor, state.solarHeight);
  if (cell == 1) return vec4(state.middleColor, state.duskWeight);
  if (cell == 2) return vec4(state.horizonColor, state.twilightWeight);
  if (cell == 3) return vec4(getAtmosphereAmbientColor(state), state.daylightAmount);
  if (cell == 4) return vec4(clearLight, state.weatherAmount);
  if (cell == 5) return vec4(rainLight, sunPresence);
  if (cell == 6) return vec4(exteriorRain, state.noonAmount);
  if (cell == 7) return vec4(state.fogColor, state.dawnWeight);
  if (cell == 8) return vec4(state.cloudAmbient, state.dayWeight);
  if (cell == 9) return vec4(state.cloudDirect, state.nightWeight);
  if (cell == 10) return vec4(state.cloudMoon, 0.0);
  return vec4(sunColor, 0.0);
}

void main() {
  AtmosphereState state = getAtmosphereSkyState(
    timeAngle, skyColor, fogColor, rainStrength, rainFactor);
  gl_FragData[0] = getFramePaletteCell(int(gl_FragCoord.x), state);
}
#else
// Never scheduled by the legacy-loader properties route; no palette resource.
/* DRAWBUFFERS:0 */
void main() { gl_FragColor = vec4(0.0); }
#endif
