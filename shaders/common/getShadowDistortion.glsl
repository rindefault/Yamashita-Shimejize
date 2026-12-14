#ifndef YS_SHADOW_DISTORTION_GLSL
#define YS_SHADOW_DISTORTION_GLSL

#if SHADOW_PROJECTION == 0 && defined(IRIS_FEATURE_FADE_VARIABLE)
// These two uniforms are the ABSOLUTE camera, unlike cameraPosition, which
// Iris periodically rebases by 30000 blocks. Do not mix the two origins.
uniform ivec3 cameraPositionInt;
uniform vec3 cameraPositionFract;
#endif

#if SHADOW_PROJECTION == 0
#ifdef IRIS_FEATURE_FADE_VARIABLE
vec2 getShadowAxisCameraPhase(vec2 axisScale, int coordinate, float fraction) {
  // Decompose BEFORE float conversion; no absolute world-border-sized float
  // product is formed. Signed quotient/remainder reconstruct negative values
  // too. Reducing each contribution modulo one preserves a GLOBAL texel grid,
  // unlike a bounded camera anchor which rephases at every 128-block boundary.
  int high = coordinate / 65536;
  int remainder = coordinate - high * 65536;
  int middle = remainder / 256;
  int low = remainder - middle * 256;
  vec2 phase = fract(fract(axisScale * 65536.0) * float(high));
  phase = fract(phase + fract(axisScale * 256.0) * float(middle));
  phase = fract(phase + fract(axisScale) * float(low));
  return fract(phase + axisScale * fraction);
}
#endif

vec2 getShadowMapTranslation() {
  float halfResolution = 0.5 * float(shadowMapResolution);
  vec2 projectionScale = vec2(shadowProjection[0].x, shadowProjection[1].y);
  #ifdef IRIS_FEATURE_FADE_VARIABLE
    vec2 texelScale = projectionScale * halfResolution;
    vec2 cameraPhase = getShadowAxisCameraPhase(shadowModelView[0].xy * texelScale,
       cameraPositionInt.x, cameraPositionFract.x);
    cameraPhase = fract(cameraPhase + getShadowAxisCameraPhase(
       shadowModelView[1].xy * texelScale, cameraPositionInt.y, cameraPositionFract.y));
    cameraPhase = fract(cameraPhase + getShadowAxisCameraPhase(
       shadowModelView[2].xy * texelScale, cameraPositionInt.z, cameraPositionFract.z));
    // Fixed sunlight + walking preserves phase across ALL spatial boundaries.
    // Rotating sunlight rotates this global lattice: far-origin temporal
    // aliasing remains a separate limitation, not hidden by a 128-block reset.
  #else
    // Legacy loaders do not expose an absolute split camera. Keep their bounded
    // fallback; the global/rebase-safe guarantee applies only to modern Iris.
    vec3 anchor = mod(cameraPosition + 64.0, 128.0) - 64.0;
    vec2 cameraPhase = (mat3(shadowModelView) * anchor).xy
                     * projectionScale * halfResolution;
  #endif
  // ftransform already contains the loader's interval translation. Remove its
  // fractional phase, not its transform: entities/chunks share this correction.
  vec2 loaderTranslation = (shadowModelView[3].xy * projectionScale
                         + shadowProjection[3].xy) * halfResolution;
  return (fract(cameraPhase - loaderTranslation + 0.5) - 0.5) / halfResolution;
}

float getShadowContinuousFadeDistance(vec3 shadowViewPosition) {
  // Map coverage is tested with the real loader transform by each caller.
  // Fade must instead follow the continuous camera, not Iris's interval step.
  vec2 cameraRelativeLightPos = shadowViewPosition.xy - shadowModelView[3].xy;
  float worldTexelSize = 2.0 / (float(shadowMapResolution)
     * max(min(abs(shadowProjection[0].x), abs(shadowProjection[1].y)), 1e-6));
  // Java's signed remainder gives offsets as large as 1.5*interval per world
  // axis in negative coordinates; their rotated length is <3*interval.
  // Three texels additionally cover the uniform phase correction, leaf border
  // and largest supported surface kernel (softness <=2), without widening it.
  // This fixed guard finishes the fade BEFORE any stepped atlas/culling edge.
  float edgeGuard = 3.0 * abs(shadowIntervalSize) + 3.0 * worldTexelSize;
  return (length(cameraRelativeLightPos) + edgeGuard) / max(shadowDistance, 1.0);
}
#endif

float getShadowDistortionBias() {
  #if SHADOW_PROJECTION == 0
    return 0.0;
  #else
  return clamp(1.0 - 25.6 / max(shadowDistance, 25.6), 0.0, 0.95);
  #endif
}

vec3 getShadowDistortion(vec3 shadowClipPos) {
  #if SHADOW_PROJECTION == 0
  // Orthographic rasterisation plus an integer light-map translation keeps
  // static caster coverage and receiver filter phase fixed during walking
  // with fixed light. Modern Iris also preserves phase across anchor/rebase
  // boundaries. Radial warp cannot do this.
  shadowClipPos.xy += getShadowMapTranslation();
  #else
  // Radial distortion keeps the texel footprint isotropic. Distorting X and Y
  // independently produces cross-shaped resolution bands on distant terrain.
  float radialDistance = length(shadowClipPos.xy);
  // Keep roughly 25.6 blocks in the high-density centre until the safety cap
  // is reached. A hard-coded 0.8 only has that meaning at 128 blocks and makes
  // quality profiles distribute their atlas resolution inconsistently.
  float distortionBias = getShadowDistortionBias();
  shadowClipPos.xy /= (1.0 - distortionBias)
                    + distortionBias * radialDistance;
  #endif

  // Apply the same 0.2 light-space depth scale to casters and receivers here,
  // keeping their comparison planes and texel-sized receiver bias aligned.
  shadowClipPos.z *= 0.2;

  return shadowClipPos;
}

#endif
