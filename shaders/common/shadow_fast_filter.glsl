#ifndef YS_SHADOW_FAST_FILTER_GLSL
#define YS_SHADOW_FAST_FILTER_GLSL

// Surface-only comparison filtering. The receiver is already on its authored
// texture grid. Unlike the conservative diagnostic filter, this model uses a
// bounded normal offset once per receiver, not a plane/Jacobian and sixteen
// individually corrected comparisons. Volumes keep their raw-depth path.
float sampleFastSurfaceShadowOcclusion(vec3 shadowUV) {
   return 1.0 - shadow2D(shadowtex1HW, shadowUV).x;
}

float getFastSurfaceShadowVisibilityWithUV(
   vec3 shadowPos, float biasScale, float receiverBiasScale, vec3 receiverNormal,
   float leafReceiver, out vec2 outShadowMapUV, out float outNormalizedDistance
) {
   outShadowMapUV = vec2(-1.0);
   outNormalizedDistance = 2.0;
   vec4 shadowView = shadowModelView * vec4(shadowPos, 1.0);
   float normalizedDistance = length(shadowView.xy) / max(shadowDistance, 1.0);
   if (normalizedDistance >= 1.0) return 1.0;
   #if SHADOW_PROJECTION == 0
   normalizedDistance = getShadowContinuousFadeDistance(shadowView.xyz);
   if (normalizedDistance >= 1.0) return 1.0;
   #endif
   outNormalizedDistance = normalizedDistance;

   // Derivative normals may have either orientation. The signed multiplier
   // makes this displacement invariant under n -> -n and continuous through
   // a light-parallel face. Positive light-view Z is towards smaller depth for
   // this pack's orthographic projection. Unknown/position-only normals stay 0.
   vec3 lightNormal = mat3(shadowModelView) * receiverNormal;
   float normalOrientation = clamp(lightNormal.z * 10.0, -1.0, 1.0);
   #if SHADOW_PROJECTION == 0
   // Uniform texels have a fixed world footprint. Camera-distance-dependent
   // offsets would move a stationary receiver across the now-stable raster.
   float normalOffset = clamp(shadowDistance / float(shadowMapResolution), 0.06, 0.20);
   #else
   float normalOffset = 0.06 + min(dot(shadowPos, shadowPos) * 0.000004, 0.14);
   #endif
   shadowView.xyz += lightNormal * (normalOrientation * normalOffset * biasScale);

   vec4 shadowClip = shadowProjection * shadowView;
   vec3 undistortedClipPos = shadowClip.xyz;
   shadowClip.xyz = getShadowDistortion(shadowClip.xyz);
   vec3 shadowUV = perspectiveDivide(shadowClip) * 0.5 + 0.5;
   if (shadowUV.z <= 0.0 || shadowUV.z >= 1.0
       || any(lessThanEqual(shadowUV.xy, vec2(0.0)))
       || any(greaterThanEqual(shadowUV.xy, vec2(1.0)))) return 1.0;
   outShadowMapUV = shadowUV.xy;

   #if SHADOW_PROJECTION == 0
   float biasTexels = 0.10 * biasScale * receiverBiasScale;
   #else
   float biasTexels = mix(0.10, 0.28, normalizedDistance * normalizedDistance)
      * biasScale * receiverBiasScale;
   #endif
   shadowUV.z -= biasTexels / float(shadowMapResolution);

   // A near light-parallel polygon has unbounded depth slope across a PCF
   // footprint. Do not hide that with a large contact-detaching offset, or
   // restore the old sixteen-tap filter: keep a bounded corrected footprint.
   // Plane setup is restricted to this grazing case. A zero normal belongs
   // to a position-only caller and has no polygon plane to extrapolate.
   if (dot(receiverNormal, receiverNormal) > 0.5 && abs(lightNormal.z) < 0.08) {
      // For an exactly parallel normal the old bounded inverse and the whole
      // gradient are zero. Keep near-zero normals on the original path: an
      // epsilon shortcut would change receiver comparisons at thin blockers.
      vec2 grazingGradient = vec2(0.0);
      if (lightNormal.z != 0.0) {
         grazingGradient = getShadowReceiverDepthGradient(
            undistortedClipPos, receiverNormal);
      }
      #if SHADOW_FILTER_QUALITY > 0
      // Both projections cross nearest-texel ties. Interpolate the compared
      // visibility, never unrelated depths, on detailed receivers as well.
      float grazingOcclusion = getBilinearShadowOcclusion(shadowUV, grazingGradient);
      #else
      float grazingOcclusion = getHardShadowOcclusion(shadowUV, grazingGradient);
      #endif
      return 1.0 - grazingOcclusion * (1.0 - smoothstep(0.84, 1.0, normalizedDistance));
   }

#if SHADOW_FILTER_QUALITY <= 0
   // Exact texel centre selects one hardware comparison, with no PCF blend.
   float resolution = float(shadowMapResolution);
   shadowUV.xy = (clamp(floor(shadowUV.xy * resolution), vec2(0.0),
      vec2(resolution - 1.0)) + 0.5) / resolution;
   float occlusion = sampleFastSurfaceShadowOcclusion(shadowUV);
#elif SHADOW_FILTER_QUALITY == 1 && EFFECTS_QUALITY <= 1
   vec2 halfTexel = vec2(0.5 / float(shadowMapResolution));
   shadowUV.xy = clamp(shadowUV.xy, halfTexel, vec2(1.0) - halfTexel);
   float occlusion = sampleFastSurfaceShadowOcclusion(shadowUV);
#else
   #if SHADOW_FILTER_QUALITY == 1
      float radius = 0.5;
   #elif SHADOW_PROJECTION == 0
      float radius = 0.72 * SHADOW_SOFTNESS;
   #else
      float radius = mix(0.72, 1.28,
         smoothstep(0.28, 0.86, normalizedDistance)) * SHADOW_SOFTNESS;
   #endif
   float texelSize = 1.0 / float(shadowMapResolution);
   vec2 offset = vec2(radius * texelSize);
   vec2 offsetX = vec2(offset.x, 0.0);
   vec2 offsetY = vec2(0.0, offset.y);
   #if SHADOW_PROJECTION == 1
   if (leafReceiver > 0.5) {
      // Leaf cutouts use a wider map footprint than solid receivers.
      // Keep four deterministic lobes: no stochastic offsets,
      // temporal colour history, extra taps or per-fragment warp Jacobian.
      // UV radius scales with resolution so changing map quality does not
      // change the intended angular softness of the leaf-only filter.
      float leafRadiusUV = 0.0012 * SHADOW_SOFTNESS;
      float leafOffset = max(offset.x, leafRadiusUV);
      offsetX = vec2(leafOffset, 0.0);
      offsetY = vec2(0.0, leafOffset);
   }
   #endif
   vec2 border = abs(offsetX) + abs(offsetY) + vec2(0.5 * texelSize);
   vec2 centre = clamp(shadowUV.xy, border, vec2(1.0) - border);
   float occlusion;
   if (rainStrength > 0.70) {
      // Heavy rain heavily attenuates direct shadows: 1 hardware PCF tap (= 4 comparisons).
      occlusion = sampleFastSurfaceShadowOcclusion(vec3(centre, shadowUV.z));
   } else if (normalizedDistance > 0.32) {
      // Mid/far shadow zone: 2 diagonal hardware PCF taps (= 8 comparisons).
      occlusion = sampleFastSurfaceShadowOcclusion(vec3(centre + offsetX + offsetY, shadowUV.z));
      occlusion += sampleFastSurfaceShadowOcclusion(vec3(centre - offsetX - offsetY, shadowUV.z));
      occlusion *= 0.5;
   } else {
      occlusion = sampleFastSurfaceShadowOcclusion(vec3(centre + offsetX + offsetY, shadowUV.z));
      occlusion += sampleFastSurfaceShadowOcclusion(vec3(centre - offsetX + offsetY, shadowUV.z));
      occlusion += sampleFastSurfaceShadowOcclusion(vec3(centre + offsetX - offsetY, shadowUV.z));
      occlusion += sampleFastSurfaceShadowOcclusion(vec3(centre - offsetX - offsetY, shadowUV.z));
      occlusion *= 0.25;
   }
#endif
   return 1.0 - occlusion * (1.0 - smoothstep(0.84, 1.0, normalizedDistance));
}

float getFastSurfaceShadowVisibility(
   vec3 shadowPos, float biasScale, float receiverBiasScale, vec3 receiverNormal,
   float leafReceiver
) {
   vec2 unusedShadowMapUV;
   float unusedNormalizedDistance;
   return getFastSurfaceShadowVisibilityWithUV(shadowPos, biasScale,
      receiverBiasScale, receiverNormal, leafReceiver,
      unusedShadowMapUV, unusedNormalizedDistance);
}

float getFastSurfaceShadowVisibility(
   vec3 shadowPos, float biasScale, float receiverBiasScale, vec3 receiverNormal
) {
   return getFastSurfaceShadowVisibility(shadowPos, biasScale,
      receiverBiasScale, receiverNormal, 0.0);
}

#endif
