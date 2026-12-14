#ifndef YS_SHADOW_SAMPLING_GLSL
#define YS_SHADOW_SAMPLING_GLSL

#include "/common/getShadowDistortion.glsl"
#include "/common/leaf_shadow_receiver.glsl"

float sampleShadowDepth(vec2 shadowUV) {
#ifdef YS_SHADOW_HARDWARE_FILTER
   // Iris's comparison sampler shares a linear-filtered depth image with the
   // raw sampler. Raw consumers still require NEAREST depth, never a blend of
   // unrelated surfaces. All filter taps already lie at texel centres; make
   // this contract explicit for every raw consumer, including volume taps.
   float resolution = float(shadowMapResolution);
   vec2 shadowTexel = clamp(floor(shadowUV * resolution), vec2(0.0),
                            vec2(resolution - 1.0));
   #ifndef YS_GLSL_MODERN
      return texture2D(shadowtex1, (shadowTexel + vec2(0.5)) / resolution).x;
   #else
      return texelFetch(shadowtex1, ivec2(shadowTexel), 0).x;
   #endif
#else
   return texture2D(shadowtex1, shadowUV).x;
#endif
}

float compareShadowDepth(float storedDepth, float receiverDepth) {
   // Keep the comparison effectively binary. A wide receiver-depth ramp turns
   // unrelated depths into grey contour bands; edge softness belongs in the
   // light-plane filter below.
   // The ramp must remain smaller than the minimum .10/res receiver bias.
   // A fixed 1/16384 exceeded that bias at HIGH resolutions and turned a
   // coplanar, fully lit surface partly dark as its sampling phase changed.
   float depthEpsilon = min(0.00006103515625, 0.05 / float(shadowMapResolution));
   return smoothstep(-depthEpsilon, depthEpsilon,
                     receiverDepth - storedDepth);
}

float getShadowOcclusionTap(
   vec2 shadowUV, float receiverDepth, vec2 receiverUV, vec2 receiverDepthGradient
) {
   vec2 texelSize = vec2(1.0 / float(shadowMapResolution));
   vec2 safeUV = clamp(shadowUV, texelSize * 0.5, vec2(1.0) - texelSize * 0.5);
   // Each stored depth belongs to this tap's light-plane texel centre, not
   // the receiver centre. Compare the same polygon at that position: using a
   // single Z for every tap prints regular self-shadow stripes at low sun.
   // A footprint may cross the end of this polygon. Extrapolating its plane
   // away from the light then treats geometry BEHIND the real receiver as an
   // occluder (dark triangular lobes on light-parallel faces). Receiver bias
   // may only move towards the light, never farther into the scene.
   float planeCorrection = min(dot(safeUV - receiverUV, receiverDepthGradient), 0.0);
   float tapReceiverDepth = receiverDepth + planeCorrection;
   return compareShadowDepth(sampleShadowDepth(safeUV), tapReceiverDepth);
}

float getHardShadowOcclusion(vec3 shadowUV, vec2 receiverDepthGradient) {
   float resolution = float(shadowMapResolution);
   vec2 texel = floor(shadowUV.xy * resolution) + 0.5;
   return getShadowOcclusionTap(texel / resolution, shadowUV.z,
      shadowUV.xy, receiverDepthGradient);
}

float getBilinearShadowOcclusion(
   vec3 receiverUV, vec2 filterUV, vec2 receiverDepthGradient
) {
   // Compare first, interpolate visibility second. Interpolating raw depths
   // makes an edge depend on unrelated geometry in adjacent texels.
   float resolution = float(shadowMapResolution);
   vec2 texelPos = filterUV * resolution - 0.5;
   vec2 baseTexel = floor(texelPos);
   vec2 weight = fract(texelPos);
   vec2 texelSize = vec2(1.0 / resolution);

   float o00 = getShadowOcclusionTap((baseTexel + vec2(0.5, 0.5)) * texelSize,
      receiverUV.z, receiverUV.xy, receiverDepthGradient);
   float o10 = getShadowOcclusionTap((baseTexel + vec2(1.5, 0.5)) * texelSize,
      receiverUV.z, receiverUV.xy, receiverDepthGradient);
   float o01 = getShadowOcclusionTap((baseTexel + vec2(0.5, 1.5)) * texelSize,
      receiverUV.z, receiverUV.xy, receiverDepthGradient);
   float o11 = getShadowOcclusionTap((baseTexel + vec2(1.5, 1.5)) * texelSize,
      receiverUV.z, receiverUV.xy, receiverDepthGradient);

   return mix(mix(o00, o10, weight.x), mix(o01, o11, weight.x), weight.y);
}

float getBilinearShadowOcclusion(vec3 shadowUV, vec2 receiverDepthGradient) {
   return getBilinearShadowOcclusion(shadowUV, shadowUV.xy, receiverDepthGradient);
}

float getStableShadowOcclusion(vec3 shadowUV, vec2 receiverDepthGradient) {
   // Four bilinear PCF lobes at (+/-0.5, +/-0.5) texels overlap. Factoring
   // their weights gives the same spatial footprint with only nine unique
   // depth comparisons instead of sixteen. No screen/time-dependent rotation.
   float resolution = float(shadowMapResolution);
   vec2 texelPosition = shadowUV.xy * resolution;
   vec2 baseUV = (floor(texelPosition) - 0.5) / resolution;
   vec2 phase = fract(texelPosition);
   vec3 weightX = vec3(0.5 * (1.0 - phase.x), 0.5, 0.5 * phase.x);
   vec3 weightY = vec3(0.5 * (1.0 - phase.y), 0.5, 0.5 * phase.y);
   float texel = 1.0 / resolution;
   vec3 row0 = vec3(
      getShadowOcclusionTap(baseUV, shadowUV.z, shadowUV.xy, receiverDepthGradient),
      getShadowOcclusionTap(baseUV + vec2(texel, 0.0), shadowUV.z, shadowUV.xy, receiverDepthGradient),
      getShadowOcclusionTap(baseUV + vec2(2.0 * texel, 0.0), shadowUV.z, shadowUV.xy, receiverDepthGradient));
   vec3 row1 = vec3(
      getShadowOcclusionTap(baseUV + vec2(0.0, texel), shadowUV.z, shadowUV.xy, receiverDepthGradient),
      getShadowOcclusionTap(baseUV + vec2(texel, texel), shadowUV.z, shadowUV.xy, receiverDepthGradient),
      getShadowOcclusionTap(baseUV + vec2(2.0 * texel, texel), shadowUV.z, shadowUV.xy, receiverDepthGradient));
   vec3 row2 = vec3(
      getShadowOcclusionTap(baseUV + vec2(0.0, 2.0 * texel), shadowUV.z, shadowUV.xy, receiverDepthGradient),
      getShadowOcclusionTap(baseUV + vec2(texel, 2.0 * texel), shadowUV.z, shadowUV.xy, receiverDepthGradient),
      getShadowOcclusionTap(baseUV + vec2(2.0 * texel, 2.0 * texel), shadowUV.z, shadowUV.xy, receiverDepthGradient));
   return dot(vec3(dot(row0, weightX), dot(row1, weightX), dot(row2, weightX)), weightY);
}

#if SHADOW_FILTER_QUALITY == 2
float getTentShadowOcclusion(vec3 shadowUV, float kernelRadius, vec2 receiverDepthGradient) {
   float texelSize = 1.0 / float(shadowMapResolution);
   vec2 offset = vec2(texelSize * kernelRadius);

   // A square footprint suppresses atlas-phase jumps on horizontal AND
   // vertical silhouettes. The previous centre-heavy cross retained up to
   // 75% of one texel's visibility along an axis; it shimmered despite 20 taps.
   // Four bilinear lobes need 16 taps and share the NORMAL filter's footprint
   // when kernelRadius is 0.5. All use the ORIGINAL receiver/depth anchor.
   vec2 offsetX = vec2(offset.x, 0.0);
   vec2 offsetY = vec2(0.0, offset.y);
   float occlusion = getBilinearShadowOcclusion(shadowUV, shadowUV.xy + offsetX + offsetY, receiverDepthGradient);
   occlusion += getBilinearShadowOcclusion(shadowUV, shadowUV.xy - offsetX + offsetY, receiverDepthGradient);
   occlusion += getBilinearShadowOcclusion(shadowUV, shadowUV.xy + offsetX - offsetY, receiverDepthGradient);
   occlusion += getBilinearShadowOcclusion(shadowUV, shadowUV.xy - offsetX - offsetY, receiverDepthGradient);
   return occlusion * 0.25;
}
#endif

// Volumetric samples occupy space, not a receiver polygon. Keep their existing
// single-position comparison, with no borrowed terrain normal or derivatives.
float getHardShadowOcclusion(vec3 shadowUV) {
   return getHardShadowOcclusion(shadowUV, vec2(0.0));
}

float getBilinearShadowOcclusion(vec3 shadowUV) {
   return getBilinearShadowOcclusion(shadowUV, vec2(0.0));
}

float getFilteredShadowOcclusion(
   vec3 shadowUV, float normalizedDistance, vec2 receiverDepthGradient
) {
   #if SHADOW_FILTER_QUALITY <= 0
   return getHardShadowOcclusion(shadowUV, receiverDepthGradient);
   #elif SHADOW_FILTER_QUALITY == 1
   #if EFFECTS_QUALITY <= 1
      // LOW keeps its original four comparisons.
      return getBilinearShadowOcclusion(shadowUV, receiverDepthGradient);
   #else
      return getStableShadowOcclusion(shadowUV, receiverDepthGradient);
   #endif
   #else
   float farSoftening = smoothstep(0.28, 0.86, normalizedDistance);
   float radius = mix(0.72, 1.28, farSoftening) * SHADOW_SOFTNESS;
   return getTentShadowOcclusion(shadowUV, radius, receiverDepthGradient);
   #endif
}

vec2 getShadowReceiverDepthGradient(vec3 shadowClipPos, vec3 receiverNormal) {
   // A zero normal marks the legacy position-only lookup. Never compute screen
   // derivatives here: lighting/SSR call this after visibility branches.
   if (dot(receiverNormal, receiverNormal) < 0.5) return vec2(0.0);
   vec3 lightNormal = mat3(shadowModelView) * receiverNormal;
   vec2 projectionScale = vec2(shadowProjection[0].x, shadowProjection[1].y);
   if (min(abs(projectionScale.x), abs(projectionScale.y)) < 1e-8) return vec2(0.0);

   // For an orthographic shadow camera: n.x*dx + n.y*dy + n.z*dz = 0.
   // Near a light-parallel/degenerate polygon the projected plane is singular;
   // bound it instead of amplifying numerical normal error into light leaks.
   // sign(n.z)/max(abs(n.z), epsilon) has a discontinuity of 200 at zero.
   // A tiny derivative round-off could therefore flip the whole filter when
   // the camera moved past a light-parallel leaf/wall. The bounded inverse
   // below is continuous through zero and exact outside the degenerate range.
   float inverseNormalZ = lightNormal.z
      / max(lightNormal.z * lightNormal.z, 0.0001);
   vec2 clipDepthGradient = -(lightNormal.xy * inverseNormalZ)
      * (shadowProjection[2].z / projectionScale);

   // q = p/(a + b*|p|). Apply its analytic inverse Jacobian once per receiver;
   // ignoring radial distortion makes slope compensation fail away from centre.
   float radialDistance = length(shadowClipPos.xy);
   float distortionBias = getShadowDistortionBias();
   float undistortedScale = 1.0 - distortionBias;
   float distortionFactor = undistortedScale + distortionBias * radialDistance;
   vec2 radialGradient = shadowClipPos.xy * dot(shadowClipPos.xy, clipDepthGradient)
      * (distortionBias / (undistortedScale * max(radialDistance, 1e-8)));
   // Both UV axes map -1..1 to 0..1, so only the shared Z compression remains.
   vec2 depthGradient = 0.2 * distortionFactor * (clipDepthGradient + radialGradient);
   return clamp(depthGradient, vec2(-32.0), vec2(32.0));
}

#if defined(YS_FAST_SURFACE_SHADOW_FILTER) && defined(YS_SHADOW_MAP_ACTIVE)
   uniform sampler2DShadow shadowtex1HW;
   #include "/common/shadow_fast_filter.glsl"
#endif

// Receiver pixelation has to change where the shadow map is sampled, not only
// posterize an already filtered edge.  Quantising in absolute world space keeps
// the cells fixed while the camera moves and gives every shadow mode the exact
// same silhouette/softness path.
vec3 getPixelShadowLookupPos(vec3 playerPos, float cellsPerBlock) {
   if (cellsPerBlock <= 0.0) return playerPos;

   vec3 stablePos = playerPos + mod(cameraPosition, vec3(256.0));
   vec3 snappedPos = (floor(stablePos * cellsPerBlock + 0.01) + 0.5)
                  / cellsPerBlock;
   return playerPos + (snappedPos - stablePos);
}

struct ShadowPixelContext {
   float screenFootprint;
   float receiverBiasScale;
   vec3 surfaceNormal;
   vec3 textureSamplePosition;
   float hasTextureSample;
   float leafReceiver;
};

ShadowPixelContext getShadowPixelContextFromNormal(
   vec3 playerPos, vec3 positionDx, vec3 positionDy, vec3 surfaceNormal
) {
   ShadowPixelContext context;
   context.textureSamplePosition = playerPos;
   context.hasTextureSample = 0.0;
   context.leafReceiver = 0.0;
   // Terrain supplies its authored geometric normal, not a noisy normal
   // reconstructed independently at each screen pixel inside one atlas texel.
   // Other callers retain their existing derivative normal through the wrapper.
   context.surfaceNormal = surfaceNormal;

   // This small capped bias handles residual depth precision only. The actual
   // receiver slope is accounted for separately at every filter tap, rather
   // than increasing a global bias until low-angle acne happens to disappear.
   vec3 shadowDepthAxis = vec3(shadowModelView[0].z,
                               shadowModelView[1].z,
                               shadowModelView[2].z);
   float lightAlignment = clamp(abs(dot(shadowDepthAxis, surfaceNormal)),
                                0.0, 1.0);
   context.receiverBiasScale = 1.0 + (1.0 - lightAlignment) * 0.60;

#if SHADOW_PIXEL <= 0
   context.screenFootprint = 0.0;
#else
   // World-space derivatives already lie in the polygon's tangent plane.
   // Their lengths are rotation-invariant; projecting onto a dominant axis
   // switched the footprint/grid blend on tilted faces when axes exchanged.
   // Axis-aligned block faces keep exactly the same footprint as before.
   context.screenFootprint = max(length(positionDx), length(positionDy))
                          * float(SHADOW_PIXEL);
#endif
   return context;
}

ShadowPixelContext getShadowPixelContextFromDerivatives(
   vec3 playerPos, vec3 positionDx, vec3 positionDy
) {
   // The caller captured both derivatives before discard/visibility branches.
   // Normalisation and bias construction themselves need no live neighbour.
   vec3 surfaceNormal = cross(positionDx, positionDy);
   float normalLengthSquared = dot(surfaceNormal, surfaceNormal);
   surfaceNormal = normalLengthSquared > 1e-20
      ? surfaceNormal * inversesqrt(normalLengthSquared)
      : vec3(0.0, 1.0, 0.0);
   return getShadowPixelContextFromNormal(playerPos, positionDx, positionDy, surfaceNormal);
}

ShadowPixelContext getShadowPixelContext(vec3 playerPos) {
   vec3 positionDx = dFdx(playerPos);
   vec3 positionDy = dFdy(playerPos);
   return getShadowPixelContextFromDerivatives(playerPos, positionDx, positionDy);
}

ShadowPixelContext getShadowPixelContext(vec3 playerPos, vec3 textureSamplePosition) {
   ShadowPixelContext context = getShadowPixelContext(playerPos);
   context.textureSamplePosition = textureSamplePosition;
   context.hasTextureSample = 1.0;
   return context;
}

float getShadowVisibilityAtLookupPos(
   vec3 shadowPos,
   float biasScale,
   float receiverBiasScale,
   vec3 receiverNormal
) {
#if defined(YS_FAST_SURFACE_SHADOW_FILTER) && defined(YS_SHADOW_MAP_ACTIVE)
   return getFastSurfaceShadowVisibility(shadowPos, biasScale,
      receiverBiasScale, receiverNormal);
#else
   vec4 shadowView = shadowModelView * vec4(shadowPos, 1.0);
   vec4 shadowClip = shadowProjection * shadowView;
   vec3 undistortedClipPos = shadowClip.xyz;
   // Distance in the light plane follows the actual atlas footprint. Camera
   // height must not make a nearby receiver fade like a distant one.
   float normalizedDistance = length(shadowView.xy) / max(shadowDistance, 1.0);
   shadowClip.xyz = getShadowDistortion(shadowClip.xyz);
   vec3 shadowUV = perspectiveDivide(shadowClip) * 0.5 + 0.5;

   if (normalizedDistance >= 1.0 || shadowUV.z >= 1.0 || shadowUV.z <= 0.0 ||
       shadowUV.x <= 0.0 || shadowUV.x >= 1.0 ||
       shadowUV.y <= 0.0 || shadowUV.y >= 1.0) {
      return 1.0;
   }

   // Receiver bias grows gently where a distorted texel covers more world
   // space. This removes acne without detaching nearby entity shadows.
   #if SHADOW_PROJECTION == 0
   normalizedDistance = getShadowContinuousFadeDistance(shadowView.xyz);
   if (normalizedDistance >= 1.0) return 1.0;
   float biasTexels = 0.10 * biasScale * receiverBiasScale;
   #else
   float biasTexels = mix(0.10, 0.28, normalizedDistance * normalizedDistance)
                    * biasScale * receiverBiasScale;
   #endif
   shadowUV.z -= biasTexels / float(shadowMapResolution);

   vec2 receiverDepthGradient = getShadowReceiverDepthGradient(
      undistortedClipPos, receiverNormal);
   #if SHADOW_PROJECTION == 0
   float occlusion = getFilteredShadowOcclusion(
      shadowUV, 0.0, receiverDepthGradient);
   #else
   float occlusion = getFilteredShadowOcclusion(
      shadowUV, normalizedDistance, receiverDepthGradient);
   #endif
   float distanceFade = 1.0 - smoothstep(0.84, 1.0, normalizedDistance);
   return 1.0 - occlusion * distanceFade;
#endif
}

float getShadowVisibilityAtLookupPos(
   vec3 shadowPos, float biasScale, float receiverBiasScale,
   vec3 receiverNormal, float leafReceiver
) {
#if defined(YS_FAST_SURFACE_SHADOW_FILTER) && defined(YS_SHADOW_MAP_ACTIVE)
   return getFastSurfaceShadowVisibility(shadowPos, biasScale,
      receiverBiasScale, receiverNormal, leafReceiver);
#else
   return getShadowVisibilityAtLookupPos(shadowPos, biasScale,
      receiverBiasScale, receiverNormal);
#endif
}

float getShadowVisibilityAt(vec3 playerPos) {
   // Position-only callers have no receiver plane. Snapping all three axes
   // can move a rotated model INTO its own caster, so this fallback must stay
   // continuous. Terrain supplies an explicit texel/plane context below.
   return getShadowVisibilityAtLookupPos(playerPos, 1.0, 1.0, vec3(0.0));
}

float getShadowVisibilityAtWithUV(
   vec3 playerPos,
   ShadowPixelContext pixelContext,
   out vec2 outShadowMapUV,
   out float outNormalizedDistance
) {
   outShadowMapUV = vec2(-1.0);
   outNormalizedDistance = 2.0;
   #if SHADOW_PIXEL > 0
      vec3 lookupPos = getPixelShadowLookupPos(
         playerPos, float(SHADOW_PIXEL));
      vec3 snapDelta = lookupPos - playerPos;
      snapDelta -= pixelContext.surfaceNormal
                 * dot(snapDelta, pixelContext.surfaceNormal);
      float resolvedPixel = 1.0 - smoothstep(0.75, 1.75,
                                             pixelContext.screenFootprint);
      lookupPos = playerPos + snapDelta * resolvedPixel;
      if (pixelContext.hasTextureSample > 0.5) {
         lookupPos = pixelContext.textureSamplePosition;
      }
   #else
      vec3 lookupPos = playerPos;
   #endif
   if (pixelContext.leafReceiver > 0.5)
      lookupPos = getLeafShadowReceiverPosition(lookupPos, pixelContext.surfaceNormal);
#if defined(YS_FAST_SURFACE_SHADOW_FILTER) && defined(YS_SHADOW_MAP_ACTIVE)
   return getFastSurfaceShadowVisibilityWithUV(
      lookupPos, 1.0, pixelContext.receiverBiasScale, pixelContext.surfaceNormal,
      pixelContext.leafReceiver, outShadowMapUV, outNormalizedDistance);
#else
   return getShadowVisibilityAtLookupPos(
      lookupPos, 1.0, pixelContext.receiverBiasScale, pixelContext.surfaceNormal,
      pixelContext.leafReceiver);
#endif
}

float getShadowVisibilityAt(
   vec3 playerPos,
   ShadowPixelContext pixelContext
) {
   #if SHADOW_PIXEL > 0
      vec3 lookupPos = getPixelShadowLookupPos(
         playerPos, float(SHADOW_PIXEL));
      // Keep the snapped sample on the polygon. Rounding all three world axes
      // moved top faces half a texel above the block and sloped/crossed planes
      // through their own caster, producing detached contacts and acne.
      vec3 snapDelta = lookupPos - playerPos;
      snapDelta -= pixelContext.surfaceNormal
                 * dot(snapDelta, pixelContext.surfaceNormal);
      float resolvedPixel = 1.0 - smoothstep(0.75, 1.75,
                                             pixelContext.screenFootprint);
      lookupPos = playerPos + snapDelta * resolvedPixel;
      // Terrain has exact atlas coordinates. Their centre is already on the
      // polygon and shares the lightmap/AO grid; independent world rounding
      // would put a smooth shadow blob between the visible texture texels.
      if (pixelContext.hasTextureSample > 0.5) {
         lookupPos = pixelContext.textureSamplePosition;
      }
   #else
      vec3 lookupPos = playerPos;
   #endif
   // Apply AFTER texture/world snapping, otherwise plane preservation would
   // cancel the volume inset. Only actual leaf terrain sets this material flag.
   if (pixelContext.leafReceiver > 0.5)
      lookupPos = getLeafShadowReceiverPosition(lookupPos, pixelContext.surfaceNormal);
   float visibility = getShadowVisibilityAtLookupPos(
      lookupPos, 1.0, pixelContext.receiverBiasScale, pixelContext.surfaceNormal,
      pixelContext.leafReceiver);
   return visibility;
}

// Volumes should not inherit the opaque-surface receiver bias or linearly reuse
// the artistic surface-darkness slider. Their contrast is controlled by the
// volumetric effect strength; multiplying it by the default 0.4 made underwater
// shafts collapse into an almost uniform blue wash. The short participation
// ramp still preserves the important invariant that zero shadow opacity means
// zero shadow-map influence anywhere in the image.
float getVolumetricShadowVisibilityAt(vec3 playerPos) {
   // Pixelise the resolved shaft, not the integration path. A snapped ray
   // repeatedly crosses world-grid planes and prints moving altitude bands.
   vec3 lookupPos = playerPos;
   vec4 shadowView = shadowModelView * vec4(lookupPos, 1.0);
   vec4 shadowClip = shadowProjection * shadowView;
   float normalizedDistance = length(shadowView.xy)
                            / max(shadowDistance, 1.0);
   shadowClip.xyz = getShadowDistortion(shadowClip.xyz);
   vec3 shadowUV = perspectiveDivide(shadowClip) * 0.5 + 0.5;

   float visibility = 1.0;
   if (normalizedDistance < 1.0
       && shadowUV.z > 0.0 && shadowUV.z < 1.0
       && shadowUV.x > 0.0 && shadowUV.x < 1.0
       && shadowUV.y > 0.0 && shadowUV.y < 1.0) {
      #if SHADOW_PROJECTION == 0
      normalizedDistance = getShadowContinuousFadeDistance(shadowView.xyz);
      if (normalizedDistance >= 1.0) return 1.0;
      float biasTexels = 0.038;
      #else
      float biasTexels = mix(0.038, 0.106,
         normalizedDistance * normalizedDistance);
      #endif
      shadowUV.z -= biasTexels / float(shadowMapResolution);
      #if GODRAYS_QUALITY <= 1
         float occlusion = getHardShadowOcclusion(shadowUV);
      #else
         float occlusion = getBilinearShadowOcclusion(shadowUV);
      #endif
      float distanceFade = 1.0 - smoothstep(
         0.84, 1.0, normalizedDistance);
      visibility = 1.0 - occlusion * distanceFade;
   }
   return visibility;
}

#endif
