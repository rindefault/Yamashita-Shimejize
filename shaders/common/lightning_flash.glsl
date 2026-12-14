#ifndef YS_LIGHTNING_FLASH_GLSL
#define YS_LIGHTNING_FLASH_GLSL

// Minecraft's runtime sky already contains its actual lightning strokes.
// React to that colour continuously; no bolt-existence timer or brightness
// classifier can distinguish every stroke from an ordinary biome colour.
#if defined(OVERWORLD)
  #ifndef YS_VOXY_PATCH
    uniform float runtimeSkyFogAccess;
  #endif
#endif

vec3 getRuntimeSkyResponse(vec3 styledColor, vec3 runtimeSky,
                           float nightWeight, float twilightWeight,
                           float weatherAmount) {
  #ifdef OVERWORLD
  // Retain our authored vertical/warm gradients. Rain and twilight admit a
  // restrained fraction of the actual sky, including its biome colour.
  float paletteMix = (0.18 * weatherAmount
                    + 0.06 * twilightWeight * (1.0 - weatherAmount))
                   * (1.0 - nightWeight);
  // Vanilla's ordinary Overworld night sky is black: its blue styled floor
  // remains unchanged, while real, partial-tick-interpolated flashes survive.
  // A custom biome sky also contributes honestly, rather than being mistaken
  // for an event and triggering a synthetic white pulse.
  return max(runtimeSky, vec3(0.0)) * (paletteMix + 0.55 * nightWeight)
       - styledColor * paletteMix;
  #else
    return vec3(0.0);
  #endif
}

float getRuntimeSkyFogAccess() {
  #if defined(OVERWORLD)
    return clamp(runtimeSkyFogAccess, 0.0, 1.0);
  #else
    return 0.0;
  #endif
}

#endif
