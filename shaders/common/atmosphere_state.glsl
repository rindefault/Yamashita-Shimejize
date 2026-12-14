#ifndef YASHIJI_ATMOSPHERE_STATE_GLSL
#define YASHIJI_ATMOSPHERE_STATE_GLSL

uniform int moonPhase;

#include "/common/atmosphere_time.glsl"
#include "/common/weather_lighting.glsl"
#include "/common/celestial_light_controls.glsl"
#include "/common/lightning_flash.glsl"

// The pack currently lights encoded Minecraft albedo. These colors use that
// same scene domain. Linear-light effects explicitly decode their emitter;
// the final display transform performs the shared highlight compression.
// Sky, fog, surface light and cloud light share this single temporal palette.
struct AtmosphereState {
  float solarHeight;
  float noonAmount;
  float dawnWeight;
  float dayWeight;
  float duskWeight;
  float nightWeight;
  float twilightWeight;
  float daylightAmount;
  float weatherAmount;
  vec3 runtimeSkyColor;
  vec3 zenithColor;
  vec3 middleColor;
  vec3 horizonColor;
  vec3 fogColor;
  vec3 cloudAmbient;
  vec3 cloudDirect;
  vec3 cloudMoon;
};

float atmosphereLuminance(vec3 color) {
  return dot(color, vec3(0.2126, 0.7152, 0.0722));
}

vec3 mixAtmospherePhases(
  vec3 dawnColor, vec3 dayColor, vec3 duskColor, vec3 nightColor,
  float dawnWeight, float dayWeight, float duskWeight, float nightWeight
) {
  return dawnColor * dawnWeight + dayColor * dayWeight
       + duskColor * duskWeight + nightColor * nightWeight;
}

AtmosphereState getAtmosphereSkyState(
  float cycleAngle, vec3 runtimeSkyColor, vec3 runtimeFogColor,
  float rainNow, float rainMemory
) {
  AtmosphereState state;
  getAtmospherePhaseWeights(cycleAngle, state.solarHeight,
    state.dawnWeight, state.dayWeight, state.duskWeight, state.nightWeight);
  state.noonAmount = pow(max(state.solarHeight, 0.0), 0.35);
  state.twilightWeight = state.dawnWeight + state.duskWeight;
  state.daylightAmount = smoothstep(-0.12, 0.16, state.solarHeight);
  state.weatherAmount = getAtmosphereWeatherAmount(rainNow, rainMemory);

  vec3 safeSky = max(runtimeSkyColor, vec3(0.0));
  vec3 safeFog = max(runtimeFogColor, vec3(0.0));
  state.runtimeSkyColor = safeSky;

  // Clear cyan-blue air, apricot sunlight and lavender sky fill form the
  // pack's palette. Biome sky input stays blended here, not imposed as a
  // full-screen tint on terrain textures or torch colours.
  vec3 dayZenith = mix(vec3(0.17, 0.405, 0.71), safeSky, 0.24);
  vec3 dayMiddle = mix(vec3(0.395, 0.625, 0.82), safeSky, 0.20);
  vec3 dayHorizon = mix(vec3(0.66, 0.765, 0.85), safeFog, 0.16);
  // Cool upper air frames a concentrated apricot/gold horizon. Keep colour
  // in the horizon itself so the display shoulder cannot turn dawn into a
  // broad neutral-white veil. The same palette terminates distant fog.
  vec3 dawnZenith = vec3(0.145, 0.275, 0.54);
  vec3 dawnMiddle = vec3(0.38, 0.45, 0.68);
  vec3 dawnHorizon = vec3(0.96, 0.56, 0.36);
  vec3 duskZenith = vec3(0.13, 0.17, 0.39);
  vec3 duskMiddle = vec3(0.38, 0.30, 0.51);
  vec3 duskHorizon = vec3(0.95, 0.43, 0.29);
  vec3 nightZenith = vec3(0.065, 0.110, 0.220);
  vec3 nightMiddle = vec3(0.110, 0.180, 0.310);
  vec3 nightHorizon = vec3(0.145, 0.235, 0.390);

  vec3 clearZenith = mixAtmospherePhases(
    dawnZenith, dayZenith, duskZenith, nightZenith,
    state.dawnWeight, state.dayWeight, state.duskWeight, state.nightWeight);
  vec3 clearMiddle = mixAtmospherePhases(
    dawnMiddle, dayMiddle, duskMiddle, nightMiddle,
    state.dawnWeight, state.dayWeight, state.duskWeight, state.nightWeight);
  vec3 clearHorizon = mixAtmospherePhases(
    dawnHorizon, dayHorizon, duskHorizon, nightHorizon,
    state.dawnWeight, state.dayWeight, state.duskWeight, state.nightWeight);

  float skyPresence = 1.0 - state.nightWeight;
  // A storm still has vertical structure. One flat grey overcast colour made
  // cloud bodies, sky and distant terrain converge into a white-blue sheet.
  vec3 stormZenith = mix(vec3(0.020, 0.029, 0.055),
    mix(vec3(0.22, 0.315, 0.44), safeFog, 0.08), skyPresence);
  vec3 stormMiddle = mix(vec3(0.047, 0.068, 0.112),
    mix(vec3(0.345, 0.445, 0.565), safeFog, 0.10), skyPresence);
  vec3 stormHorizon = mix(vec3(0.080, 0.105, 0.155),
    mix(vec3(0.47, 0.555, 0.655), safeFog, 0.12), skyPresence);
  state.zenithColor = mix(clearZenith, stormZenith, state.weatherAmount);
  state.middleColor = mix(clearMiddle, stormMiddle, state.weatherAmount);
  state.horizonColor = mix(clearHorizon, stormHorizon, state.weatherAmount);
  state.fogColor = state.horizonColor;
  state.cloudAmbient = vec3(0.0);
  state.cloudDirect = vec3(0.0);
  state.cloudMoon = vec3(0.0);
  return state;
}

vec3 getAtmosphereRuntimeSkyResponse(AtmosphereState state, vec3 styledColor) {
  return getRuntimeSkyResponse(styledColor, state.runtimeSkyColor,
    state.nightWeight, state.twilightWeight, state.weatherAmount);
}

vec3 getAtmosphereSunColor(AtmosphereState state) {
  // The broad noonAmount curve controls atmospheric energy, not the colour
  // temperature of a low sun: pow(height, .35) was already 45% noon at .1.
  // Keep the gold spectral balance until the sun actually rises. Cloud rims,
  // surface light and the solar haze all consume this same spectrum.
  float middaySpectrum = smoothstep(0.015, 0.65, state.solarHeight);
  vec3 lowSun = mix(vec3(1.10, 0.800, 0.530),
                    vec3(1.10, 0.765, 0.530), state.duskWeight);
  // A cream daylight emitter balances the cool dome without warming shade,
  // albedo or artificial light. Its luminance stays close to the old noon
  // source; the change is spectral balance rather than a second exposure.
  return mix(lowSun, vec3(1.14, 1.000, 0.780), middaySpectrum);
}

vec3 getAtmosphereDirectColor(AtmosphereState state, float exteriorWeight) {
  vec3 sunColor = getAtmosphereSunColor(state);
  float sunPresence = smoothstep(-0.08, 0.12, state.solarHeight);
  vec3 clearLight = mixCelestialLight(vec3(0.095, 0.120, 0.180), sunColor, sunPresence);
  vec3 rainLight = mixCelestialLight(vec3(0.055, 0.070, 0.100),
                       vec3(0.42, 0.43, 0.46), sunPresence);
  if (exteriorWeight > 0.0 && state.weatherAmount > 0.0 && sunPresence > 0.0) {
    // Keep our cream/apricot emitter's luminance. Rain softens its spectrum;
    // the common transmission owns the energy loss exactly once downstream.
    vec3 rainSun = mix(sunColor, vec3(atmosphereLuminance(sunColor)), 0.55);
    vec3 exteriorRain = mixCelestialLight(vec3(0.055, 0.070, 0.100), rainSun, sunPresence);
    rainLight = mix(rainLight, exteriorRain, clamp(exteriorWeight, 0.0, 1.0));
  }
  return mix(clearLight, rainLight, state.weatherAmount);
}

vec3 getAtmosphereDirectColor(AtmosphereState state) {
  // Unmigrated consumers (underwater volume, puddle highlights) keep their
  // original spectrum and weather contract. Exterior transport opts in.
  return getAtmosphereDirectColor(state, 0.0);
}

vec3 getAtmosphereSurfaceSkyMiddle(AtmosphereState state) {
  // Surface irradiance has its own established, desaturated sky spectrum.
  // Changing the visible dome must not retune shaded terrain, torches or
  // exposure. This retains the previous middle-air input to that response;
  // clouds and distant fog use the new visible atmosphere directly.
  // Undo only the clear display-palette shift. The already evaluated storm
  // contribution retains its original runtime fog input, even for states
  // read from the frame palette. No extra state field or texture is needed.
  vec3 displayShift = vec3(0.0, -0.01, 0.02) * state.dawnWeight
                    + vec3(0.11, 0.055, 0.095) * state.duskWeight
                    + vec3(0.025, 0.055, 0.095) * state.nightWeight;
  return state.middleColor - displayShift * (1.0 - state.weatherAmount);
}

vec3 getAtmosphereAmbientColor(AtmosphereState state) {
  vec3 clearAmbient = mixAtmospherePhases(
    vec3(0.395, 0.355, 0.375), vec3(0.405, 0.420, 0.430),
    vec3(0.37, 0.33, 0.39), vec3(0.096, 0.114, 0.170),
    state.dawnWeight, state.dayWeight, state.duskWeight, state.nightWeight);
  // The dome stays blue, but its hemispherical irradiance is less saturated:
  // sky + warm ground bounce must not dye all shaded foliage steel-blue.
  // Low-frequency biome identity follows Minecraft's smoothly changing sky.
  vec3 surfaceSkyMiddle = getAtmosphereSurfaceSkyMiddle(state);
  vec3 skyHue = surfaceSkyMiddle / max(atmosphereLuminance(surfaceSkyMiddle), 0.04);
  float skyHueAmount = mix(0.10, 0.04, state.daylightAmount);
  clearAmbient *= mix(vec3(1.0), clamp(skyHue, vec3(0.65), vec3(1.35)), skyHueAmount);
  vec3 overcastAmbient = mix(vec3(0.080, 0.108, 0.17),
                             vec3(0.29, 0.35, 0.44), 1.0 - state.nightWeight);
  return applyNightLightControls(mix(clearAmbient, overcastAmbient, state.weatherAmount), state.nightWeight);
}

float getCloudMoonPhaseWeight() {
  // Native lunar cycle: 0 is full moon, 4 is new moon; both halves match.
  return clamp(abs(float(moonPhase) - 4.0) * 0.25, 0.0, 1.0);
}

float getCloudSunPresence(float solarHeight) {
  // Elevated cloud shoulders retain the warm low-sun source across the
  // visible sunset. Lower terraces have no direct-light response.
  return smoothstep(-0.24, 0.04, solarHeight);
}

void populateAtmosphereCloudLighting(inout AtmosphereState state) {
  // Cloud irradiance follows the cool dome and the separate solar spectrum.
  // Elevation curves overlap continuously through both solar handoffs.
  vec3 hemisphereSky = mix(state.zenithColor, state.middleColor, 0.65);
  float daylight = smoothstep(-0.16, 0.30, state.solarHeight);
  float highSun = smoothstep(0.12, 0.75, state.solarHeight);
  float moonPhaseWeight = getCloudMoonPhaseWeight();
  vec3 skyHue = hemisphereSky / max(atmosphereLuminance(hemisphereSky), 0.04);
  // Cloud shade is blue skylight, not a nearly-white material fill. Direct
  // sunlight supplies the bright crowns separately in the cloud renderer.
  vec3 dayFill = mix(vec3(0.32, 0.42, 0.65), vec3(0.58, 0.63, 0.78), highSun);
  dayFill *= mix(vec3(1.0), clamp(skyHue, vec3(0.75), vec3(1.25)), 0.12);
  vec3 twilightFill = mix(vec3(0.26, 0.28, 0.39), hemisphereSky, 0.15);
  vec3 ambient = mix(twilightFill, dayFill, daylight);
  // Deep blue scene irradiance survives the existing night grade without
  // making the lower mass depend on solar light or local stair orientation.
  vec3 nightFill = mix(hemisphereSky, vec3(0.170, 0.280, 0.480), 0.85);
  nightFill *= mix(0.88, 1.0, moonPhaseWeight);
  ambient = mix(ambient, applyMoonlightControls(nightFill), state.nightWeight);
  vec3 rainFill = mix(hemisphereSky * 1.12, ambient, 0.42);
  state.cloudAmbient = mix(ambient, rainFill, state.weatherAmount * 0.65);
  state.cloudAmbient += getAtmosphereRuntimeSkyResponse(state, state.cloudAmbient);

  // Warm upper irradiance balances the lower hemisphere's blue fill. Its
  // energy is bounded in the renderer before the unchanged final grade.
  vec3 sunSpectrum = mix(vec3(1.22, 0.68, 0.30), vec3(1.48, 1.25, 0.82), highSun);
  float sunPresence = getCloudSunPresence(state.solarHeight);
  state.cloudDirect = applySunlightControls(sunSpectrum) * sunPresence
      * mix(0.90, 0.28, state.weatherAmount);
  float moonPresence = smoothstep(0.02, 0.30, -state.solarHeight)
      * (1.0 - state.daylightAmount);
  float midnightQuiet = mix(1.0, 0.55, smoothstep(0.45, 0.95, -state.solarHeight));
  state.cloudMoon = applyMoonlightControls(vec3(0.40, 0.45, 0.51))
      * moonPresence * midnightQuiet * moonPhaseWeight * moonPhaseWeight
      * (1.0 - 0.80 * state.weatherAmount);
}

AtmosphereState getAtmosphereState(
  float cycleAngle, vec3 runtimeSkyColor, vec3 runtimeFogColor,
  float rainNow, float rainMemory
) {
  AtmosphereState state = getAtmosphereSkyState(
    cycleAngle, runtimeSkyColor, runtimeFogColor, rainNow, rainMemory);
  populateAtmosphereCloudLighting(state);
  return state;
}

vec3 evaluateAtmosphereSkyBase(
  AtmosphereState state, float viewUpDot, float viewLightDot
) {
  // Terrain fog and the sky use identical direction-dependent colors. The
  // lower hemisphere intentionally continues the horizon for fogged valleys.
  float upDot = clamp(viewUpDot, 0.0, 1.0);
  float horizon = 1.0 - upDot;
  horizon *= horizon;
  vec3 sky = mix(state.zenithColor, state.middleColor, horizon);
  // Day and noon share the same pearl horizon. High sun must not narrow this
  // band and replace its neutral spectrum with a saturated blue lower dome.
  // Storm air retains its broader transition; sky and terminal fog agree.
  float horizonWidth = mix(0.24, 0.34, state.weatherAmount);
  float horizonBand = 1.0 - smoothstep(0.0, horizonWidth, upDot);
  vec3 horizonColor = state.horizonColor;
  sky = mix(sky, horizonColor, horizonBand * 0.85);

  float lightFacing = clamp(viewLightDot, 0.0, 1.0);
  float forwardLobe = lightFacing * lightFacing;
  float warmBand = 1.0 - smoothstep(0.02, 0.36, upDot);
  float warmAmount = state.twilightWeight * (0.02 + 0.84 * forwardLobe)
                   * warmBand * (1.0 - state.weatherAmount);
  vec3 solarHorizon = mix(vec3(1.10, 0.69, 0.30),
                          vec3(1.08, 0.47, 0.22), state.duskWeight);
  // Forward-scattered low sunlight is a local atmospheric lobe, shared with
  // the exact terrain-fog target. It does not lift exposure away from the
  // sun, recolor the zenith, or add a separate screen-space halo/white veil.
  float forwardHaze = pow(forwardLobe, 6.0) * warmBand
                    * state.twilightWeight * state.daylightAmount
                    * (1.0 - state.weatherAmount) * 0.035;
  // The directional haze replaces part of the sky background instead of
  // adding another HDR emitter to an already warm horizon. The sun sprite
  // and real volumetric light keep their own radiance; sky and terminal fog
  // now share one bounded, coloured target even with a coarse 16-step palette.
  sky = mix(sky, solarHorizon, clamp(warmAmount + forwardHaze, 0.0, 1.0));
  return max(sky, vec3(0.0));
}

vec3 evaluateAtmosphereSky(AtmosphereState state, float viewUpDot, float viewLightDot) {
  vec3 styledSky = evaluateAtmosphereSkyBase(state, viewUpDot, viewLightDot);
  return styledSky + getAtmosphereRuntimeSkyResponse(state, styledSky);
}

vec3 evaluateAtmosphereFog(AtmosphereState state, float viewUpDot, float viewLightDot) {
  // Camera sky access prevents distant cave fog flashing through a roof.
  // The visible sky through an opening still uses the unrestricted sky source.
  vec3 styledFog = evaluateAtmosphereSkyBase(state, viewUpDot, viewLightDot);
  return styledFog + getAtmosphereRuntimeSkyResponse(state, styledFog)
                   * getRuntimeSkyFogAccess();
}

#endif
