#ifndef YS_CLOUD_SKY_BLEND_GLSL
#define YS_CLOUD_SKY_BLEND_GLSL

float getCloudOpacity(float hitH, float alphaMul, float topViewAlpha, float topViewWeight) {
  // Keep the highest crown present. Sky blending gently softens the cap;
  // it must not erase the volume precisely at its tallest silhouette.
  // Neither the sun direction nor the view changes this density profile.
  float heightSquared = hitH * hitH;
  float localAlpha = (1.0 - 0.10 * heightSquared * heightSquared) * alphaMul;
  return mix(localAlpha, max(localAlpha, topViewAlpha), topViewWeight);
}

vec3 getCloudSkyBlend(vec3 cloudColor, vec3 skyColor, float amount) {
  return mix(cloudColor, skyColor, amount);
}

#endif
