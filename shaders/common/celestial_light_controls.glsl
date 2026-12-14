#ifndef YS_CELESTIAL_LIGHT_CONTROLS_GLSL
#define YS_CELESTIAL_LIGHT_CONTROLS_GLSL

// Source controls live before surface/volume transport. Sky colour, fog,
// artificial emitters and the legacy moon-disk tint are independent.
vec3 applySunlightControls(vec3 sourceColor) {
  return sourceColor * vec3(SUN_LIGHT_R, SUN_LIGHT_G, SUN_LIGHT_B)
       * (max(SUN_BRIGHTNESS, 0.0) * 2.0);
}

vec3 applyMoonlightControls(vec3 sourceColor) {
  return sourceColor * vec3(MOON_LIGHT_R, MOON_LIGHT_G, MOON_LIGHT_B)
       * max(MOON_BRIGHTNESS, 0.0);
}

vec3 mixCelestialLight(vec3 moonColor, vec3 sunColor, float sunPresence) {
  return mix(applyMoonlightControls(moonColor), applySunlightControls(sunColor), sunPresence);
}

vec3 applyNightLightControls(vec3 sourceColor, float nightWeight) {
  // The existing night surface model uses hemispherical fill. Do not add a
  // second directional moon term or brighten cave minimum light with it.
  return sourceColor * mix(vec3(1.0), applyMoonlightControls(vec3(1.0)), nightWeight);
}

#endif
