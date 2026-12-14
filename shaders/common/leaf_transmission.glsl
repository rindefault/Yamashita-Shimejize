#ifndef YS_LEAF_TRANSMISSION_GLSL
#define YS_LEAF_TRANSMISSION_GLSL

#include "/common/leaf_shadow_metadata.glsl"
#include "/common/leaf_shadow_receiver.glsl"

// A tap is exp(-0.85*d) * smoothstep(0.025, 0.12, d), times a fade <= 1.
// Its maximum is < 0.904 (near d=0.1187045); nonnegative bilinear weights,
// map-detail and distance fades cannot increase it. 0.91 leaves rounding
// headroom. Above this bound ordinary visibility dominates EVERY current
// diffuse/backlight/cloud consumer, so the caller can omit all four taps.
const float LEAF_SELF_TRANSMISSION_MAX = 0.91;

#if defined(OVERWORLD) && defined(YS_SHADOW_MAP_ACTIVE) && (SHADOW_MODE == 1 || SHADOW_MODE == 2)
float getLeafTransmissionTap(vec2 sampleUV, vec3 receiverCell,
                             float receiverDepth, float depthPerBlock) {
   // Keep the original centred all-caster UV for both metadata and depth.
   // Iris may bind LINEAR metadata sampling; do not assume exact UNORM8 RGB.
   vec4 caster = texture2D(shadowcolor0, sampleUV);
   if (caster.a < 0.20 || caster.a > 0.30) return 0.0;
   // floor(s) == integer r exactly when r <= s < r + 1. Keep the original
   // scale/bias arithmetic, including FP32 ties from filtered RGB samples.
   vec3 casterCell = caster.rgb * 255.0 + 0.5;
   if (any(lessThan(casterCell, receiverCell))
       || any(greaterThanEqual(casterCell, receiverCell + vec3(1.0)))) return 0.0;
   float casterDepth = texture2D(shadowtex0, sampleUV).r;
   float distanceThroughLeaf = (receiverDepth - casterDepth) / depthPerBlock;
   if (casterDepth >= 0.99999 || distanceThroughLeaf <= 0.025
       || distanceThroughLeaf >= 1.80) return 0.0;
   // Only the opposite side of THIS cube transmits. Neighbouring leaf cubes
   // remain blockers, so the crown interior stays dark. The distance cap also
   // excludes remote repeats of the modulo-256 identifier along the light ray.
   return exp(-0.85 * distanceThroughLeaf)
      * smoothstep(0.025, 0.12, distanceThroughLeaf)
      * (1.0 - smoothstep(1.25, 1.80, distanceThroughLeaf));
}
#endif

float getLeafSelfTransmission(vec3 playerPosition, vec3 geometricWorldNormal) {
#if defined(OVERWORLD) && defined(YS_SHADOW_MAP_ACTIVE) && (SHADOW_MODE == 1 || SHADOW_MODE == 2)
   if (FOLIAGE_TRANSLUCENCY <= 0.0 || !isLeafShadowAxisNormal(geometricWorldNormal))
      return 0.0;
   vec3 towardsLight = vec3(shadowModelView[0].z, shadowModelView[1].z,
                            shadowModelView[2].z);
   if (dot(geometricWorldNormal, towardsLight) > 0.35) return 0.0;
   // Match the ordinary leaf shadow ray; retain the ORIGINAL cell identity
   // below so an adjacent leaf or solid caster is never labelled as our shell.
   vec3 lookupPosition = getLeafShadowReceiverPosition(playerPosition, geometricWorldNormal);
   vec4 lightView = shadowModelView * vec4(lookupPosition, 1.0);
   vec4 lightClip = shadowProjection * lightView;
   // The depth-to-block conversion below is for the pack's orthographic map.
   if (abs(lightClip.w - 1.0) > 0.001 || shadowProjection[2].z >= -1e-6)
      return 0.0;
   float mapDistance = length(lightView.xy) / max(shadowDistance, 1.0);
   if (mapDistance >= 0.98) return 0.0;
   vec3 shadowUV = getShadowDistortion(lightClip.xyz) * 0.5 + 0.5;
   float resolution = float(shadowMapResolution);
   float border = 1.5 / resolution;
   if (any(lessThanEqual(shadowUV.xy, vec2(border)))
       || any(greaterThanEqual(shadowUV.xy, vec2(1.0 - border)))
       || shadowUV.z <= 0.0 || shadowUV.z >= 1.0) return 0.0;

   #if SHADOW_PROJECTION == 0
   mapDistance = getShadowContinuousFadeDistance(lightView.xyz);
   if (mapDistance >= 0.98) return 0.0;
   #endif

   float inverseWarpScale = 1.0;
   #if SHADOW_PROJECTION != 0
      float warpBias = getShadowDistortionBias();
      float warpFactor = 1.0 - warpBias + warpBias * length(lightClip.xy);
      inverseWarpScale = warpFactor * warpFactor / max(1.0 - warpBias, 0.001);
   #endif
   float pixelWorldSize = 2.0 * inverseWarpScale / (resolution
      * max(min(abs(shadowProjection[0].x), abs(shadowProjection[1].y)), 1e-6));
   // A coarse map cannot identify a one-block shell reliably. Fade it out;
   // this also bounds lateral separation far below the cell-tag repeat size.
   float mapDetail = 1.0 - smoothstep(0.75, 1.50, pixelWorldSize);
   if (mapDetail <= 0.0) return 0.0;
   // Integer modulo-256 tags need no UNORM encode/decode round trip.
   vec3 receiverCell = mod(getLeafShadowCell(playerPosition, geometricWorldNormal), 256.0);
   float depthPerBlock = max(abs(shadowProjection[2].z) * 0.1, 1e-6);
   vec2 pixel = shadowUV.xy * resolution - 0.5;
   vec2 base = floor(pixel);
   vec2 phase = fract(pixel);
   vec2 texel = vec2(1.0 / resolution);
   float t00 = getLeafTransmissionTap((base + vec2(0.5, 0.5)) * texel,
      receiverCell, shadowUV.z, depthPerBlock);
   float t10 = getLeafTransmissionTap((base + vec2(1.5, 0.5)) * texel,
      receiverCell, shadowUV.z, depthPerBlock);
   float t01 = getLeafTransmissionTap((base + vec2(0.5, 1.5)) * texel,
      receiverCell, shadowUV.z, depthPerBlock);
   float t11 = getLeafTransmissionTap((base + vec2(1.5, 1.5)) * texel,
      receiverCell, shadowUV.z, depthPerBlock);
   // Rejected samples stay zero, WITHOUT renormalising the surviving weights.
   return mix(mix(t00, t10, phase.x), mix(t01, t11, phase.x), phase.y)
      * mapDetail * (1.0 - smoothstep(0.84, 0.98, mapDistance));
#else
   return 0.0;
#endif
}

#endif
