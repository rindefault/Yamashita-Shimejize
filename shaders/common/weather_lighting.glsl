#ifndef YS_WEATHER_LIGHTING_GLSL
#define YS_WEATHER_LIGHTING_GLSL

float getAtmosphereWeatherAmount(float rainNow, float rainMemory) {
  // The rain-fog density slider must not also recolor the sky and sunlight.
  float weather = clamp(max(rainNow, rainMemory), 0.0, 1.0);
  return weather * weather * (3.0 - 2.0 * weather);
}

float getRainSolarTransmission(float weatherAmount) {
  // Coverage/energy, not encoded RGB. The sun spectrum is desaturated
  // separately; applying both a dark emitter and this loss erased rain shafts.
  return 1.0 - 0.72 * clamp(weatherAmount, 0.0, 1.0);
}

float getRainSurfaceTransmission(float weatherAmount, float exteriorWeight,
                                 float originalTransmission) {
  // Keep the established sheltered-light model. Only the exterior portion
  // adopts the common sun transmission; caves are not globally relit.
  if (exteriorWeight <= 0.0 || weatherAmount <= 0.0) return originalTransmission;
  return mix(originalTransmission, getRainSolarTransmission(weatherAmount),
             clamp(exteriorWeight, 0.0, 1.0));
}

vec3 getRainSurfaceAmbientScale(float weatherAmount, float daylight,
                               float exteriorWeight) {
  float amount = clamp(weatherAmount * daylight * exteriorWeight, 0.0, 1.0);
  return mix(vec3(1.0), vec3(0.897, 0.857, 0.818), amount);
}

#endif
