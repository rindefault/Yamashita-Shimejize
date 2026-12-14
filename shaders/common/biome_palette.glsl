#ifndef YS_BIOME_PALETTE_GLSL
#define YS_BIOME_PALETTE_GLSL

vec3 getBiomePaletteTint() {
#if defined(THE_NETHER) || defined(NETHER)
   vec3 wastesTint = vec3(1.030, 0.992, 0.965);
   float soulWeight = clamp(isSoulSandValley, 0.0, 1.0);
   float crimsonWeight = clamp(isCrimsonForest, 0.0, 1.0);
   float warpedWeight = clamp(isWarpedForest, 0.0, 1.0);
   float basaltWeight = clamp(isBasaltDeltas, 0.0, 1.0);
   float specialWeight = soulWeight + crimsonWeight + warpedWeight + basaltWeight;
   if (specialWeight <= 0.0001) return wastesTint;

   vec3 tintSum = vec3(0.0);
   tintSum += vec3(0.945, 1.015, 1.055) * soulWeight;
   tintSum += vec3(1.055, 0.978, 0.955) * crimsonWeight;
   tintSum += vec3(0.955, 1.035, 1.028) * warpedWeight;
   tintSum += vec3(0.990, 0.998, 1.020) * basaltWeight;
   return mix(wastesTint, tintSum / specialWeight, clamp(specialWeight, 0.0, 1.0));
#elif defined(THE_END) || defined(END)
   return vec3(1.018, 0.982, 1.045);
#else
   float coldWeight = clamp(isCold, 0.0, 1.0);
   float desertWeight = clamp(isDesert, 0.0, 1.0);
   float mesaWeight = clamp(isMesa, 0.0, 1.0);
   float swampWeight = clamp(isSwamp, 0.0, 1.0);
   float mushroomWeight = clamp(isMushroom, 0.0, 1.0);
   float savannaWeight = clamp(isSavanna, 0.0, 1.0);
   float jungleWeight = clamp(isJungle, 0.0, 1.0);
   float paleGardenWeight = clamp(isPaleGarden, 0.0, 1.0);
   float cherryWeight = clamp(isCherryGrove, 0.0, 1.0);
   float lushCavesWeight = clamp(isLushCaves, 0.0, 1.0);
   float deepDarkWeight = clamp(isDeepDark, 0.0, 1.0);
   float explicitWarmWeight = clamp(desertWeight + mesaWeight + savannaWeight, 0.0, 1.0);
   float warmWeight = clamp(isWarm, 0.0, 1.0) * (1.0 - explicitWarmWeight);

   vec3 tintSum = vec3(0.0);
   tintSum += vec3(0.970, 1.004, 1.045) * coldWeight;
   tintSum += vec3(1.045, 1.010, 0.955) * desertWeight;
   tintSum += vec3(1.052, 0.992, 0.945) * mesaWeight;
   tintSum += vec3(0.963, 1.025, 0.978) * swampWeight;
   tintSum += vec3(1.025, 0.988, 1.038) * mushroomWeight;
   tintSum += vec3(1.036, 1.012, 0.958) * savannaWeight;
   tintSum += vec3(0.968, 1.030, 0.976) * jungleWeight;
   tintSum += vec3(1.010, 0.992, 1.018) * paleGardenWeight;
   tintSum += vec3(1.038, 0.987, 1.024) * cherryWeight;
   tintSum += vec3(0.958, 1.036, 0.982) * lushCavesWeight;
   tintSum += vec3(0.950, 0.990, 1.058) * deepDarkWeight;
   tintSum += vec3(1.030, 1.008, 0.965) * warmWeight;

   float weightSum = coldWeight + desertWeight + mesaWeight + swampWeight
                   + mushroomWeight + savannaWeight + jungleWeight
                   + paleGardenWeight + cherryWeight + lushCavesWeight
                   + deepDarkWeight + warmWeight;
   if (weightSum <= 0.0001) return vec3(1.0);
   return mix(vec3(1.0), tintSum / weightSum, clamp(weightSum, 0.0, 1.0));
#endif
}

#endif
