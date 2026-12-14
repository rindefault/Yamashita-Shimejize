#ifndef YS_NETHER_ATMOSPHERE_GLSL
#define YS_NETHER_ATMOSPHERE_GLSL

#ifdef THE_NETHER
vec3 getNetherAirFogColor(vec3 runtimeFogColor) {
   #if defined(MC_VERSION) && MC_VERSION < 11600
      if (min(runtimeFogColor.r, min(runtimeFogColor.g, runtimeFogColor.b)) > 0.5) {
         return vec3(0.20, 0.03, 0.03);
      }
   #endif
   return max(runtimeFogColor, vec3(0.0));
}

// The runtime lightmap remains authoritative for night vision and brighter
// materials. This minimum is incident light: the receiver still supplies
// pigment, face shading, occlusion and the darkness effect.
vec3 getNetherCavernAmbient(vec3 lightmapColor, float blockLightUV, float faceLightScale, int medium) {
   #if NETHER_CAVERN_LIGHT > 0
      if (medium == 0) {
         // Inset lightmap centres run from 0.5/16 to 15.5/16. Release
         // ambient as local light rises, including the middle of its range.
         float block = clamp((blockLightUV - 0.03125) * (16.0 / 15.0), 0.0, 1.0);
         float unlit = 1.0 - block * block;
         vec3 fill = vec3(0.80, 0.64, 0.55) * (0.01 * float(NETHER_CAVERN_LIGHT));
         return max(lightmapColor, fill * (faceLightScale * unlit));
      }
   #endif
   return lightmapColor;
}

float getNetherAirFogDistance(float distanceToSurface, float runtimeStart, float runtimeEnd) {
   // Scale both bounds. With dense settings scaling only the end could
   // invert the interval and completely clear the most distant geometry.
   float end = max(runtimeEnd * NETHER_FOG, 0.01);
   float start = min(runtimeStart * NETHER_FOG, end - 0.01);
   float edge = smoothstep(start, end, distanceToSurface);
   float distanceFraction = clamp(distanceToSurface / end, 0.0, 1.0);
   // A little biome-coloured air separates middle ledges even when the
   // loader places its fog start close to the render boundary.
   float haze = 0.28 * distanceFraction * distanceFraction * (3.0 - 2.0 * distanceFraction);
   return mix(haze, 1.0, edge);
}

#if defined(final) && NETHER_CAVERN_LIGHT > 0 && ENABLE_COLOR_GRADING > 0
// Preserve each texel's channel ratios and keep the darkest creases dark.
// The shadow lift has a smooth join at 0.70 and affects no brighter emitter.
vec3 recoverNetherShadowColor(vec3 sceneColor, vec3 biomeFog) {
   float peak = max(sceneColor.r, max(sceneColor.g, sceneColor.b));
   float t = clamp(peak / 0.70, 0.0, 1.0);
   float toe = (1.0 - t) * (1.0 - t) / (1.0 + 4.5 * t);
   float darkAir = 1.0 - smoothstep(0.06, 0.26, luma(biomeFog));
   float lift = (0.041 * float(NETHER_CAVERN_LIGHT)) * COLOR_GRADE_STRENGTH * darkAir;
   return sceneColor * (1.0 + lift * toe);
}
#endif
#endif
#endif
