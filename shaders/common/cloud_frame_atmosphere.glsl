// Flat qualifier keeps the frame-uniform results identical at every sample of the quad.
// Six colour vectors and the solar direction share their unused lanes with phase/weather.
flat varying vec4 cloudFrameZenith;
flat varying vec4 cloudFrameMiddle;
flat varying vec4 cloudFrameHorizon;
flat varying vec4 cloudFrameAmbient;
flat varying vec4 cloudFrameDirect;
flat varying vec4 cloudFrameMoon;
flat varying vec4 cloudFrameSun;
#ifdef YS_CLOUD_FRAME_VERTEX
void writeCloudFrameAtmosphere() {
  AtmosphereState state = getAtmosphereState(timeAngle, skyColor, fogColor, rainStrength, rainFactor);
  cloudFrameZenith = vec4(state.zenithColor, state.dawnWeight);
  cloudFrameMiddle = vec4(state.middleColor, state.dayWeight);
  cloudFrameHorizon = vec4(state.horizonColor, state.duskWeight);
  cloudFrameAmbient = vec4(state.cloudAmbient, state.nightWeight);
  cloudFrameDirect = vec4(state.cloudDirect, state.twilightWeight);
  cloudFrameMoon = vec4(state.cloudMoon, state.daylightAmount);
  cloudFrameSun = vec4(getAtmosphereSunDirection(timeAngle), state.weatherAmount);
}
#else
AtmosphereState readCloudFrameAtmosphere() {
  AtmosphereState state;
  state.zenithColor = cloudFrameZenith.rgb;
  state.dawnWeight = cloudFrameZenith.w;
  state.middleColor = cloudFrameMiddle.rgb;
  state.dayWeight = cloudFrameMiddle.w;
  state.horizonColor = cloudFrameHorizon.rgb;
  state.duskWeight = cloudFrameHorizon.w;
  state.cloudAmbient = cloudFrameAmbient.rgb;
  state.nightWeight = cloudFrameAmbient.w;
  state.cloudDirect = cloudFrameDirect.rgb;
  state.twilightWeight = cloudFrameDirect.w;
  state.cloudMoon = cloudFrameMoon.rgb;
  state.daylightAmount = cloudFrameMoon.w;
  state.solarHeight = cloudFrameSun.y;
  state.noonAmount = pow(max(state.solarHeight, 0.0), 0.35);
  state.weatherAmount = cloudFrameSun.w;
  state.runtimeSkyColor = max(skyColor, vec3(0.0));
  state.fogColor = state.horizonColor;
  return state;
}
#endif
