#ifndef YS_FRAME_PALETTE_READ_GLSL
#define YS_FRAME_PALETTE_READ_GLSL

#include "/common/atmosphere_state.glsl"

// This consumer is only included after the Iris/terrain/Overworld and native
// or EXT_gpu_shader4 gate. No implicit LOD or interpolation of palette cells.
uniform sampler2D colortex12;
vec4 sampleFramePaletteCell(int cell) {
#if defined(YS_TERRAIN_ATMOSPHERE_NATIVE) || defined(YS_GLSL_MODERN)
  return texelFetch(colortex12, ivec2(cell, 0), 0);
#else
  return texelFetch2D(colortex12, ivec2(cell, 0), 0);
#endif
}

AtmosphereState getFramePaletteAtmosphereState() {
  AtmosphereState state;
  vec4 zenithSolar = sampleFramePaletteCell(0);
  vec4 middleDusk = sampleFramePaletteCell(1);
  vec4 horizonTwilight = sampleFramePaletteCell(2);
  vec4 ambientDaylight = sampleFramePaletteCell(3);
  vec4 clearWeather = sampleFramePaletteCell(4);
  vec4 exteriorNoon = sampleFramePaletteCell(6);
  vec4 fogDawn = sampleFramePaletteCell(7);
  vec4 cloudAmbientDay = sampleFramePaletteCell(8);
  vec4 cloudDirectNight = sampleFramePaletteCell(9);
  state.solarHeight = zenithSolar.a;
  state.noonAmount = exteriorNoon.a;
  state.dawnWeight = fogDawn.a;
  state.dayWeight = cloudAmbientDay.a;
  state.duskWeight = middleDusk.a;
  state.nightWeight = cloudDirectNight.a;
  state.twilightWeight = horizonTwilight.a;
  state.daylightAmount = ambientDaylight.a;
  state.weatherAmount = clearWeather.a;
  state.runtimeSkyColor = max(skyColor, vec3(0.0));
  state.zenithColor = zenithSolar.rgb;
  state.middleColor = middleDusk.rgb;
  state.horizonColor = horizonTwilight.rgb;
  state.fogColor = fogDawn.rgb;
  state.cloudAmbient = cloudAmbientDay.rgb;
  state.cloudDirect = cloudDirectNight.rgb;
  state.cloudMoon = sampleFramePaletteCell(10).rgb;
  return state;
}

vec3 getFramePaletteAmbientColor() {
  return sampleFramePaletteCell(3).rgb;
}

vec3 getFramePaletteDirectColor(float exteriorWeight, float weatherAmount) {
  vec3 clearLight = sampleFramePaletteCell(4).rgb;
  vec4 shelteredSun = sampleFramePaletteCell(5);
  float sunPresence = shelteredSun.a;
  vec3 rainLight = shelteredSun.rgb;
  // Keep the original receiver condition, clamp and arithmetic order.
  if (exteriorWeight > 0.0 && weatherAmount > 0.0 && sunPresence > 0.0) {
    vec3 exteriorRain = sampleFramePaletteCell(6).rgb;
    rainLight = mix(rainLight, exteriorRain, clamp(exteriorWeight, 0.0, 1.0));
  }
  return mix(clearLight, rainLight, weatherAmount);
}

#endif
