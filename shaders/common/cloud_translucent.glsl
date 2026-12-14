#ifndef YS_CLOUD_TRANSLUCENT_GLSL
#define YS_CLOUD_TRANSLUCENT_GLSL

#if defined(OVERWORLD) && CLOUD_STYLE == 2
#include "/common/cloud_field.glsl"
#include "/common/atmosphere_state.glsl"
#include "/common/pixel_style.glsl"
#include "/common/cloud_render.glsl"

vec4 getCloudTranslucentLayer(vec3 playerPosition) {
  if (isEyeInWater != 0) return vec4(0.0);

  // Fast vertical interval cull: skip atmosphere setup and cloud raymarch
  // whenever the finite segment [camera, fragment] cannot overlap any cloud deck.
  float endY = cameraPosition.y + playerPosition.y;
  float minY = min(cameraPosition.y, endY);
  float maxY = max(cameraPosition.y, endY);
  vec2 l1Bounds = getCloudLayer1Bounds();
  bool canHitDeck = (maxY >= l1Bounds.x && minY <= l1Bounds.y);
  #if ENABLE_CLOUD_LAYER2 > 0
    if (!canHitDeck && CLOUD_LAYER2_AMOUNT > 0.0) {
      vec2 l2Bounds = getCloudLayer2Bounds();
      canHitDeck = (maxY >= l2Bounds.x && minY <= l2Bounds.y);
    }
  #endif
  if (!canHitDeck) return vec4(0.0);

  float fragmentDistance = length(playerPosition);
  if (fragmentDistance <= 0.0001) return vec4(0.0);
  // Keep the actual camera-relative world ray and endpoint, including F5.
  vec3 rayDir = playerPosition / fragmentDistance;
  vec4 frontClouds = vec4(0.0);
  vec4 backClouds = vec4(0.0);
  getCloudRayLayers(cameraPosition, rayDir, fragmentDistance, fragmentDistance,
      frontClouds, backClouds);
  if (frontClouds.a <= 0.0) return vec4(0.0);

  // Native alpha blending already sees the precomposed cloud background.
  // Replacing only this source RGB with its foreground-cloud composition
  // preserves that cloud once for every glass alpha, including stacked panes.
  // The original renderer applies rain once to the combined cloud effect.
  float weatherAlpha = mix(1.0, 0.76, rainStrength);
  return vec4(frontClouds.rgb, frontClouds.a * weatherAlpha);
}
#else
vec4 getCloudTranslucentLayer(vec3 playerPosition) {
  return vec4(0.0);
}
#endif

vec3 getCloudTranslucentColor(vec3 fragmentColor, vec3 playerPosition) {
  vec4 frontClouds = getCloudTranslucentLayer(playerPosition);
  return mix(fragmentColor, frontClouds.rgb, frontClouds.a);
}

vec3 getCloudTranslucentColor(vec3 fragmentColor, vec3 playerPosition, out float frontCloudCoverage) {
  vec4 frontClouds = getCloudTranslucentLayer(playerPosition);
  frontCloudCoverage = frontClouds.a;
  return mix(fragmentColor, frontClouds.rgb, frontClouds.a);
}

#endif
