#ifndef YS_UNDERWATER_SURFACE_LIGHTING_GLSL
#define YS_UNDERWATER_SURFACE_LIGHTING_GLSL

#include "/common/water_light.glsl"

float getUnderwaterCausticPattern(
   vec3 waterEntryPosition,
   vec3 worldLightDirection,
   float timeSeconds
) {
   // The receiving material is sampled at its texture-texel centre BEFORE
   // projection through the water column. Snapping the water entry instead
   // makes the output grid slide across the seabed as the sun moves.
   vec2 position = waterEntryPosition.xz;
   // Two oblique cell fields form short caustic folds a few vanilla texels
   // wide, rather than the old multi-block sine contours. Their differing
   // orientation, scale and drift interrupt the folds without a random grain
   // or a repeating axis-aligned checkerboard. Triangle waves are continuous
   // across cell boundaries and need no trigonometry, noise reads or loops.
   vec2 coarsePhase = vec2(dot(position, vec2(1.60, 0.45)),
                           dot(position, vec2(-0.40, 1.45)))
                    + timeSeconds * vec2(0.055, -0.043);
   vec2 detailPhase = vec2(dot(position, vec2(3.00, -0.70)),
                           dot(position, vec2(0.80, 2.90)))
                    + timeSeconds * vec2(-0.12, 0.09) + vec2(0.37, 0.61);
   vec2 detailCell = abs(fract(detailPhase) * 2.0 - 1.0);
   vec2 coarseCell = abs(fract(coarsePhase + (detailCell - 0.5) * 0.08)
                      * 2.0 - 1.0);
   // A broad core with a soft edge remains readable at 16 texels per block.
   // Narrow high-frequency ridges aliased into isolated flashing texels even
   // though their inputs were correctly snapped to the receiving material.
   float coarseRidge = 1.0 - smoothstep(
      0.12, 0.48, abs(coarseCell.x + coarseCell.y - 0.95));
   float detailRidge = 1.0 - smoothstep(
      0.12, 0.48, abs(detailCell.x + detailCell.y - 0.90));
   float interruption = smoothstep(0.20, 0.80, coarseCell.x + detailCell.y * 0.30);
   // Only the compact folds add focused light. The material already receives
   // ordinary underwater sunlight; a constant additive floor washed out all
   // of the sand between caustics. Fine detail modulates an existing broad
   // fold instead of adding separate sub-texel spots; the result stays 0..1.
   return coarseRidge * mix(0.55, 1.0, detailRidge) * interruption;
}

vec3 getUnderwaterMediumLightColor(vec3 mediumColor) {
   float mediumPeak = max(max(mediumColor.r, mediumColor.g), max(mediumColor.b, 0.04));
   vec3 mediumHue = clamp(mediumColor / mediumPeak, vec3(0.12), vec3(1.0));
   return mix(vec3(0.42, 0.68, 0.83), mediumHue, 0.26);
}

vec3 addUnderwaterSurfaceCaustics(
   vec3 litColor,
   vec3 albedoColor,
   vec3 absoluteWorldPos,
   vec3 worldNormal,
   vec3 worldLightDirection,
   vec3 directionalLightColor,
   vec3 mediumColor,
   float skyLight,
   float dayBrightness,
   float rainAmount,
   float surfaceOpacity,
   float timeSeconds,
   float shadowVisibility,
   float effectStrength
) {
#if defined(YS_SHADOW_DATA_ACTIVE) && SHADOW_MODE != 3
   if (effectStrength <= 0.0 || dayBrightness <= 0.0
       || surfaceOpacity < 0.94 || shadowVisibility <= 0.0) return litColor;

   vec3 L = worldLightDirection
          * inversesqrt(max(dot(worldLightDirection, worldLightDirection), 1e-6));
   vec3 N = worldNormal * inversesqrt(max(dot(worldNormal, worldNormal), 1e-6));
   float NoL = max(dot(N, L), 0.0);
   if (NoL <= 0.0) return litColor;
   float skyAccess = smoothstep(0.015, 0.48, clamp(skyLight, 0.0, 1.0));
   if (skyAccess <= 0.0) return litColor;

   // Both tests above make the original contribution exactly zero. Reject
   // those receivers before shadow-space reconstruction and depth/marker
   // reads; a camera above water must still illuminate a visible riverbed.
   WaterColumnSample column = getWaterColumnAt(absoluteWorldPos - cameraPosition);
   if (column.waterMask <= 0.0) return litColor;
   // Generic entity/particle paths do not all receive the regular terrain
   // shadow term. Validate the opaque depth behind the water entry here too,
   // so a submerged overhang cannot acquire light through its ceiling.
   float receiverBias = 0.10 * (1.0 + (1.0 - NoL) * 0.60);
   shadowVisibility = min(shadowVisibility,
      getWaterColumnVisibility(column, receiverBias));
   if (shadowVisibility <= 0.0) return litColor;

   vec3 waterEntry = absoluteWorldPos + L * column.lightDistance;
   float pattern = getUnderwaterCausticPattern(waterEntry, L, timeSeconds);
   float daylight = smoothstep(0.0, 0.15, dayBrightness);
   float amount = column.waterMask * shadowVisibility * NoL * daylight
                * skyAccess * (1.0 - rainAmount * 0.82)
                * effectStrength * 0.72;
   vec3 transmittedSun = max(directionalLightColor, vec3(0.0))
                       * getWaterSunTransmission(column.lightDistance);
   // Receivers and shafts share the medium hue. Apply it gently here so the
   // real column absorption still dominates and biome/albedo colours survive;
   // untinted shallow caustics previously became large white highlights.
   transmittedSun *= mix(vec3(1.0), getUnderwaterMediumLightColor(mediumColor), 0.5);
   // Direct illumination lands on the material before fog. There is no
   // camera-underwater gate: the lit riverbed remains visible from the bank.
   return litColor + max(albedoColor, vec3(0.0))
                   * transmittedSun * pattern * amount;
#else
   return litColor;
#endif
}

#endif
