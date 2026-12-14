#ifndef YS_PUDDLE_MASK_GLSL
#define YS_PUDDLE_MASK_GLSL

// Fast trigonometry-free hash (3 FMA instead of sin-based random) for puddle shapes.
float getPuddleHash(vec2 p) {
   vec3 p3 = fract(vec3(p.xyx) * 0.1031);
   p3 += dot(p3, p3.yzx + 33.33);
   return fract((p3.x + p3.y) * p3.z);
}

vec2 rotateBlob(vec2 p, float angle) {
   float s = sin(angle);
   float c = cos(angle);
   return mat2(c, -s, s, c) * p;
}

float ellipseBlobMask(vec2 p, vec2 center, vec2 radius) {
   vec2 q = (p - center) / max(radius, vec2(0.001));
   return 1.0 - smoothstep(0.86, 1.06, length(q));
}

float roundedRectBlobMask(vec2 p, vec2 center, vec2 halfSize, float radius) {
   vec2 d = abs(p - center) - halfSize;
   float dist = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - radius;
   return 1.0 - smoothstep(-0.035, 0.040, dist);
}

float getPuddleCellShape(vec2 macroCell, vec2 localCoord) {
   const float PUDDLE_GRID = 96.0;

   float regionGate = max(
      step(0.60, getPuddleHash(macroCell + vec2(7.0, 19.0))),
      step(0.76, getPuddleHash(macroCell * 0.5 + vec2(31.0, 11.0)))
   );
   if (regionGate < 0.5) return 0.0;

   vec2 macroPixel = floor(localCoord * PUDDLE_GRID);
   vec2 blobUV = (macroPixel + 0.5) / PUDDLE_GRID;

   vec2 center = vec2(0.5) + (vec2(
      getPuddleHash(macroCell + vec2(4.0, 24.0)),
      getPuddleHash(macroCell + vec2(17.0, 8.0))
   ) - 0.5) * 0.22;
   float angle = getPuddleHash(macroCell + vec2(28.0, 6.0)) * 6.28318530718;
   vec2 p = rotateBlob(blobUV - center, angle);

   float shapeSeed = getPuddleHash(macroCell + vec2(9.0, 33.0));
   float sizeSeedA = getPuddleHash(macroCell + vec2(2.0, 14.0));
   float sizeSeedB = getPuddleHash(macroCell + vec2(20.0, 6.0));
   float sizeSeedC = getPuddleHash(macroCell + vec2(12.0, 7.0));
   float sizeSeedD = getPuddleHash(macroCell + vec2(25.0, 10.0));
   float puddle = 0.0;

   if (shapeSeed < 0.25) {
      // Broad oval with uneven shoulders.
      float main = ellipseBlobMask(p, vec2(0.00, 0.00), vec2(mix(0.30, 0.44, sizeSeedA), mix(0.18, 0.27, sizeSeedB)));
      float bulgeA = ellipseBlobMask(p, vec2(-0.16, 0.08), vec2(mix(0.14, 0.20, sizeSeedC), mix(0.12, 0.17, sizeSeedD)));
      float bulgeB = ellipseBlobMask(p, vec2(0.18, -0.05), vec2(mix(0.16, 0.22, sizeSeedB), mix(0.11, 0.16, sizeSeedA)));
      puddle = max(main, max(bulgeA * 0.94, bulgeB * 0.94));
   } else if (shapeSeed < 0.50) {
      // Bean / peanut silhouette.
      float lobeA = ellipseBlobMask(p, vec2(-0.22, 0.04), vec2(mix(0.20, 0.27, sizeSeedA), mix(0.16, 0.21, sizeSeedB)));
      float lobeB = ellipseBlobMask(p, vec2(0.10, -0.03), vec2(mix(0.25, 0.33, sizeSeedC), mix(0.15, 0.20, sizeSeedD)));
      float bridge = ellipseBlobMask(p, vec2(-0.04, 0.00), vec2(0.20, 0.12));
      float tailGate = step(0.42, getPuddleHash(macroCell + vec2(18.0, 29.0)));
      float tail = tailGate > 0.5 ? ellipseBlobMask(p, vec2(0.30, -0.14), vec2(0.12, 0.09)) : 0.0;
      puddle = max(max(lobeA, lobeB), max(bridge, tail * 0.88));
   } else if (shapeSeed < 0.75) {
      // Bent L-shaped puddle with a soft elbow.
      float armA = roundedRectBlobMask(p, vec2(-0.08, 0.18), vec2(mix(0.28, 0.36, sizeSeedA), 0.12), 0.09);
      float armB = roundedRectBlobMask(p, vec2(0.18, -0.08), vec2(0.12, mix(0.26, 0.34, sizeSeedB)), 0.09);
      float elbow = ellipseBlobMask(p, vec2(0.02, 0.02), vec2(0.18, 0.18));
      float spurGate = step(0.55, getPuddleHash(macroCell + vec2(5.0, 35.0)));
      float spur = spurGate > 0.5 ? ellipseBlobMask(p, vec2(-0.28, 0.28), vec2(0.12, 0.09)) : 0.0;
      puddle = max(max(armA, armB), max(elbow, spur * 0.86));
   } else {
      // Crooked chain / hook-like blob.
      float lobeA = ellipseBlobMask(p, vec2(-0.24, 0.16), vec2(0.18, 0.15));
      float lobeB = ellipseBlobMask(p, vec2(-0.02, 0.02), vec2(mix(0.22, 0.28, sizeSeedA), mix(0.16, 0.21, sizeSeedB)));
      float lobeC = ellipseBlobMask(p, vec2(0.22, -0.16), vec2(0.18, 0.14));
      float tip = ellipseBlobMask(p, vec2(0.36, -0.28), vec2(0.10, 0.08));
      puddle = max(max(lobeA, lobeB), max(lobeC, tip * 0.84));
   }

   float satelliteGate = step(0.72, getPuddleHash(macroCell + vec2(22.0, 27.0)));
   if (satelliteGate > 0.5 && puddle < 0.84) {
      vec2 satellitePos = vec2(
         mix(-0.34, 0.34, getPuddleHash(macroCell + vec2(30.0, 14.0))),
         mix(-0.28, 0.28, getPuddleHash(macroCell + vec2(6.0, 25.0)))
      );
      float satellite = ellipseBlobMask(p, satellitePos, vec2(0.10, 0.08));
      puddle = max(puddle, satellite * 0.84);
   }

   // Outside the feathered edge, the two edge-noise hashes cannot change
   // the final smoothstep. The core is fully opaque above 0.62.
   if (puddle <= 0.14) return 0.0;
   if (puddle >= 0.62) return 1.0;
   vec2 chunk3 = floor(macroPixel / 3.0);
   vec2 chunk5 = floor(macroPixel / 5.0);
   float edgeNoiseA = getPuddleHash(macroCell * 17.0 + chunk3 + vec2(3.0, 23.0));
   float edgeNoiseB = getPuddleHash(macroCell * 9.0 + chunk5 + vec2(13.0, 5.0));
   float edgeCut = step(0.18, edgeNoiseA) * mix(0.74, 1.0, step(0.52, edgeNoiseB));
   float coreMask = smoothstep(0.26, 0.62, puddle);
   puddle *= mix(edgeCut, 1.0, coreMask);
   return smoothstep(0.14, 0.52, puddle);
}

float getPuddleMask(vec3 absWorldPos, vec3 worldGeoNormal, vec2 lightmapUV, float opacity, float encodedMaterialId) {
   if (isLava > 0.5 || foliageWindMask > 0.5 || opacity < 0.95) return 0.0;
   if (isSnowPuddleSurface(encodedMaterialId, worldGeoNormal)) return 0.0;

   float rainMemory = max(rainStrength, wetness);
   if (rainMemory <= 0.10) return 0.0;

   // Skip distant puddles (>64 blocks) hidden in rain fog; fade smoothly over 52..64m.
   vec3 puddleRelPos = absWorldPos - cameraPosition;
   float distSq = dot(puddleRelPos, puddleRelPos);
   if (distSq > 4096.0) return 0.0;

   float coldBiomeMask = 1.0 - smoothstep(0.18, 0.48, clamp(isCold, 0.0, 1.0));
   float dryWarmBiomeMask = 1.0 - smoothstep(0.18, 0.48, clamp(isWarm, 0.0, 1.0));
   float biomeWetMask = coldBiomeMask * dryWarmBiomeMask;
   if (biomeWetMask <= 0.0) return 0.0;

   float wetMask = smoothstep(0.10, 0.30, rainMemory);
   wetMask *= biomeWetMask * (1.0 - smoothstep(2704.0, 4096.0, distSq));

   float worldUp = clamp(worldGeoNormal.y, 0.0, 1.0);
   if (worldUp <= 0.93 || lightmapUV.t <= 0.62) return 0.0;

   float flatMask = smoothstep(0.93, 0.995, worldUp);
   float skyMask = smoothstep(0.62, 0.96, lightmapUV.t);
   float blockFade = 1.0 - smoothstep(0.34, 0.92, lightmapUV.s);
   float surfaceMask = flatMask * skyMask * mix(1.0, blockFade, 0.35);
   // Even full cell coverage cannot reach the first encoded quarter-step.
   float maskWeight = surfaceMask * wetMask;
   if (maskWeight * 4.0 + 0.5 < 1.0) return 0.0;

   vec2 macroWorld = absWorldPos.xz / 6.0;
   vec2 macroCell = floor(macroWorld);
   vec2 macroFrac = fract(macroWorld);
   const float CELL_SPILL = 0.22;

   float puddle = getPuddleCellShape(macroCell, macroFrac);

   if (puddle < 0.999) {
      vec2 neighbor = vec2(0.0);
      if (macroFrac.x < CELL_SPILL) neighbor.x = -1.0;
      if (macroFrac.x > 1.0 - CELL_SPILL) neighbor.x = 1.0;
      if (macroFrac.y < CELL_SPILL) neighbor.y = -1.0;
      if (macroFrac.y > 1.0 - CELL_SPILL) neighbor.y = 1.0;

      if (neighbor.x != 0.0) {
         vec2 offset = vec2(neighbor.x, 0.0);
         puddle = max(puddle, getPuddleCellShape(macroCell + offset, macroFrac - offset));
      }
      if (puddle < 0.999 && neighbor.y != 0.0) {
         vec2 offset = vec2(0.0, neighbor.y);
         puddle = max(puddle, getPuddleCellShape(macroCell + offset, macroFrac - offset));
      }
      if (puddle < 0.999 && neighbor.x != 0.0 && neighbor.y != 0.0)
         puddle = max(puddle, getPuddleCellShape(macroCell + neighbor, macroFrac - neighbor));
   }

   puddle *= maskWeight;
   return floor(puddle * 4.0 + 0.5) * 0.25;
}

#endif
