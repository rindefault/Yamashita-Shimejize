#ifndef YS_SURFACE_MATERIAL_GLSL
#define YS_SURFACE_MATERIAL_GLSL

#include "/common/ore_glow.glsl"

float getSurfaceFoliageAmount(float materialId) {
   materialId = getDecodedMaterialId(materialId);
   return float(materialId == 10031.0 || materialId == 10032.0
      || materialId == 10059.0 || materialId == 10060.0 || materialId == 10061.0
      || materialId == MATERIAL_EMISSIVE_FOLIAGE_GREEN
      || materialId == MATERIAL_EMISSIVE_FOLIAGE_WARM
      || materialId == MATERIAL_EMISSIVE_FOLIAGE_LOW || materialId == MATERIAL_NETHER_FUNGUS);
}

float getSurfaceTwoSidedFoliageAmount(float materialId) {
   materialId = getDecodedMaterialId(materialId);
   // Thin plant cards have two meaningful source sides. Leaf blocks (10061)
   // retain their existing closed-cube plane rule: accepting their far faces
   // can replace a missed near cutout with an unrelated depth layer.
   return getSurfaceFoliageAmount(materialId) * float(materialId != 10061.0);
}

struct SurfaceSpecularMaterial {
   float roughness;
   float strength;
   float baseReflectance;
};

SurfaceSpecularMaterial makeSurfaceSpecularMaterial(
   float roughness,
   float strength,
   float baseReflectance
) {
   SurfaceSpecularMaterial material;
   material.roughness = roughness;
   material.strength = strength;
   material.baseReflectance = baseReflectance;
   return material;
}

SurfaceSpecularMaterial getRoughStoneSpecular(vec3 atlasColor) {
   float textureBody = clamp(luma(atlasColor), 0.0, 1.0);
   float mineral = textureBody * textureBody;
   return makeSurfaceSpecularMaterial(
      mix(0.94, 0.66, mineral), mix(0.12, 0.46, mineral), 0.040);
}

float getOreVeinMask(float surfaceId, vec3 atlasColor) {
   if (isGemOreBlock(surfaceId)) {
      return getGemOreCore(surfaceId, atlasColor);
   }
   if (surfaceId == MATERIAL_ORE_METAL) {
      // Warm iron/copper/gold veins + turquoise copper patina on neutral stone/deepslate.
      float warmChroma = atlasColor.r - atlasColor.b;
      float patinaChroma = atlasColor.g - atlasColor.r;
      return max(
         smoothstep(0.08, 0.28, warmChroma),
         smoothstep(0.08, 0.24, patinaChroma) * 0.55
      );
   }
   if (surfaceId == MATERIAL_ORE_REDSTONE_UNLIT || surfaceId == MATERIAL_ORE_REDSTONE_LIT) {
      return smoothstep(0.08, 0.32, atlasColor.r - max(atlasColor.g, atlasColor.b));
   }
   if (surfaceId == MATERIAL_ORE_NETHER) {
      // Gold on netherrack/blackstone (bright warm yellow) or quartz on netherrack (bright pale).
      float goldVein = smoothstep(0.14, 0.36, atlasColor.g - atlasColor.b)
                     * smoothstep(0.45, 0.70, atlasColor.r);
      float quartzVein = smoothstep(0.58, 0.76, min(atlasColor.g, atlasColor.b));
      return max(goldVein, quartzVein);
   }
   return 0.0;
}

SurfaceSpecularMaterial getOreSurfaceSpecular(float surfaceId, vec3 atlasColor) {
   SurfaceSpecularMaterial host = getRoughStoneSpecular(atlasColor);
   float vein = getOreVeinMask(surfaceId, atlasColor);
   if (vein <= 0.0) return host;

   SurfaceSpecularMaterial veinMat;
   if (isGemOreBlock(surfaceId)) {
      veinMat = makeSurfaceSpecularMaterial(0.30, 0.56, 0.055);
   } else if (surfaceId == MATERIAL_ORE_REDSTONE_UNLIT || surfaceId == MATERIAL_ORE_REDSTONE_LIT) {
      veinMat = makeSurfaceSpecularMaterial(0.36, 0.46, 0.050);
   } else {
      veinMat = makeSurfaceSpecularMaterial(0.34, 0.52, 0.062);
   }
   return makeSurfaceSpecularMaterial(
      mix(host.roughness, veinMat.roughness, vein),
      mix(host.strength, veinMat.strength, vein),
      mix(host.baseReflectance, veinMat.baseReflectance, vein)
   );
}

SurfaceSpecularMaterial getSurfaceSpecularMaterial(float materialId) {
   materialId = getDecodedMaterialId(materialId);
   if (materialId == MATERIAL_SURFACE_METAL) {
      return makeSurfaceSpecularMaterial(0.30, 0.72, 0.075);
   }
   if (materialId == MATERIAL_SURFACE_CRYSTAL
       || materialId == MATERIAL_EMISSIVE_AMETHYST
       || materialId == MATERIAL_EMISSIVE_AMETHYST_SMALL) {
      return makeSurfaceSpecularMaterial(0.26, 0.56, 0.058);
   }
   if (materialId == MATERIAL_SURFACE_POLISHED) {
      return makeSurfaceSpecularMaterial(0.40, 0.48, 0.050);
   }
   if (materialId == MATERIAL_SURFACE_GLAZED) {
      return makeSurfaceSpecularMaterial(0.31, 0.44, 0.055);
   }
   if (materialId == MATERIAL_SURFACE_ICE) {
      return makeSurfaceSpecularMaterial(0.18, 0.58, 0.026);
   }
   if (materialId == MATERIAL_SURFACE_RAW_METAL) {
      return makeSurfaceSpecularMaterial(0.58, 0.34, 0.050);
   }
   if (materialId == MATERIAL_SURFACE_OXIDIZED_COPPER) {
      return makeSurfaceSpecularMaterial(0.76, 0.22, 0.040);
   }
   if (materialId == MATERIAL_SURFACE_GRASS_BLOCK) {
      // The soil sides remain porous. The living top receives its own broad
      // waxy-blade response below, selected by geometry rather than RGB hue.
      return makeSurfaceSpecularMaterial(0.82, 0.42, 0.035);
   }
   if (materialId == MATERIAL_SURFACE_SNOW) {
      return makeSurfaceSpecularMaterial(0.78, 0.24, 0.036);
   }
   if (materialId == MATERIAL_SURFACE_SAND || materialId == MATERIAL_SURFACE_RED_SAND) {
      return makeSurfaceSpecularMaterial(0.78, 0.38, 0.040);
   }
   if (materialId == MATERIAL_SURFACE_SANDSTONE) {
      return makeSurfaceSpecularMaterial(0.84, 0.30, 0.040);
   }
   if (materialId == MATERIAL_SURFACE_ROUGH_STONE || isAnyOreBlock(materialId)) {
      return makeSurfaceSpecularMaterial(0.86, 0.26, 0.040);
   }
   if (materialId == MATERIAL_SURFACE_EARTH) {
      return makeSurfaceSpecularMaterial(0.94, 0.10, 0.035);
   }
   if (materialId == MATERIAL_SURFACE_WOOD) {
      return makeSurfaceSpecularMaterial(0.80, 0.24, 0.035);
   }
   if (materialId == MATERIAL_SURFACE_BARK) {
      return makeSurfaceSpecularMaterial(0.91, 0.12, 0.035);
   }

   // Clean/exposed waxed copper stays moderately glossy, never glossier than polished metal.
   if (materialId == 10041.0) {
      return makeSurfaceSpecularMaterial(0.36, 0.50, 0.058);
   }
   if (materialId == 10061.0) {
      // Leaf cards keep their geometric normal and a broad, restrained sheen;
      // generated opaque-block relief must not turn alpha edges into glitter.
      return makeSurfaceSpecularMaterial(0.50, 0.22, 0.028);
   }
   if (getSurfaceFoliageAmount(materialId) > 0.0) {
      return makeSurfaceSpecularMaterial(0.76, 0.035, 0.025);
   }

   vec3 emission = getMaterialEffectData(materialId);
   if (emission.y > 0.0) {
      return makeSurfaceSpecularMaterial(0.68, 0.06, 0.035);
   }

   // Neutral matte dielectric fallback: unclassified blocks (terracotta, wool,
   // moss, concrete, modded blocks) must never flare brighter than stone.
   return makeSurfaceSpecularMaterial(0.88, 0.22, 0.038);
}

SurfaceSpecularMaterial getSurfaceSpecularMaterial(
   float materialId, vec3 albedoColor, vec3 geometricWorldNormal
) {
   float surfaceId = getDecodedMaterialId(materialId);
   if (surfaceId == MATERIAL_SURFACE_GRASS_BLOCK
       && geometricWorldNormal.y > 0.5) {
      // The living top is a field of differently coated blades, not one broad
      // uniform varnish. Resolve its response from the already sampled atlas
      // texel: brighter blade detail carries a smoother, stronger sheen, while
      // dark gaps stay porous. Raw colour keeps biome tint out of the material
      // classification; neither camera position nor relief strength enters it.
      float bladeCoating = clamp(luma(albedoColor), 0.0, 1.0);
      bladeCoating *= bladeCoating;
      return makeSurfaceSpecularMaterial(
         mix(0.90, 0.56, bladeCoating),
         mix(0.18, 0.64, bladeCoating), 0.040);
   }
   vec3 atlasColor = clamp(albedoColor, 0.0, 1.0);
   if (surfaceId == MATERIAL_SURFACE_SAND || surfaceId == MATERIAL_SURFACE_RED_SAND) {
      // Bright mineral grains reflect more tightly than the porous gaps.
      // Use the existing mip-filtered, UNTINTED atlas sample: no new fetch,
      // random glints or forced LOD0 that could sparkle in the distance.
      float mineral = surfaceId == MATERIAL_SURFACE_RED_SAND
         ? atlasColor.r * 1.06 : atlasColor.g;
      float grain = clamp((mineral - 0.60) * 2.5, 0.0, 1.0);
      grain *= grain;
      grain *= grain;
      return makeSurfaceSpecularMaterial(
         mix(0.90, 0.34, grain), mix(0.16, 1.05, grain), 0.040);
   }
   float textureBody = clamp(luma(atlasColor), 0.0, 1.0);
   if (surfaceId == MATERIAL_SURFACE_SANDSTONE) {
      // Cemented grains are less glossy than loose sand. Luminance supports
      // both ordinary and red sandstone without a colour-based block guess.
      float grain = textureBody * textureBody;
      return makeSurfaceSpecularMaterial(
         mix(0.92, 0.60, grain), mix(0.12, 0.50, grain), 0.040);
   }
   if (surfaceId == MATERIAL_SURFACE_ROUGH_STONE) {
      return getRoughStoneSpecular(atlasColor);
   }
   if (isAnyOreBlock(surfaceId)) {
      return getOreSurfaceSpecular(surfaceId, atlasColor);
   }
   if (surfaceId == MATERIAL_SURFACE_EARTH) {
      return makeSurfaceSpecularMaterial(
         mix(0.98, 0.88, textureBody), mix(0.045, 0.16, textureBody), 0.035);
   }
   if (surfaceId == MATERIAL_SURFACE_WOOD) {
      // Follow the grain painted in the resource pack, including oriented
      // logs/planks. Never draw a synthetic world-space stripe over the atlas.
      return makeSurfaceSpecularMaterial(
         mix(0.90, 0.60, textureBody), mix(0.08, 0.38, textureBody), 0.035);
   }
   if (surfaceId == MATERIAL_SURFACE_BARK) {
      return makeSurfaceSpecularMaterial(
         mix(0.96, 0.80, textureBody), mix(0.05, 0.23, textureBody), 0.035);
   }
   SurfaceSpecularMaterial material = getSurfaceSpecularMaterial(materialId);
   // Texture colour supplies a restrained coating variation within an already
   // classified material. The caller supplies the untinted atlas texel, so
   // biome colour changes do not silently change roughness or highlight size.
   float coating = clamp(luma(albedoColor), 0.0, 1.0);
   // Generated normals already describe texel relief. Keep coating variation
   // narrow so a bright grass texel cannot collapse the broad lobe back into
   // a sharp specular spark; biome tint never enters this classification.
   float textureResponse = mix(1.06, 0.96, coating);
   material.roughness = clamp(material.roughness
      * mix(1.0, textureResponse, clamp(MATERIAL_NORMAL_STRENGTH, 0.0, 1.5)),
      0.16, 0.92);
   return material;
}

SurfaceSpecularMaterial getWetSurfaceSpecularMaterial(float materialId) {
   materialId = getDecodedMaterialId(materialId);
   // Rain does not turn every exposed block into a smooth water plane.
   // Porous ground retains broad, weak highlights; only sealed surfaces and
   // leaves carry a visible coat. Actual puddles have their own reflection pass.
   if (materialId == MATERIAL_SURFACE_ICE) {
      return makeSurfaceSpecularMaterial(0.22, 0.24, 0.026);
   }
   if (materialId == MATERIAL_SURFACE_CRYSTAL
       || materialId == MATERIAL_EMISSIVE_AMETHYST
       || materialId == MATERIAL_EMISSIVE_AMETHYST_SMALL) {
      return makeSurfaceSpecularMaterial(0.26, 0.26, 0.034);
   }
   if (materialId == MATERIAL_SURFACE_METAL || materialId == 10041.0) {
      return makeSurfaceSpecularMaterial(0.32, 0.26, 0.038);
   }
   if (materialId == MATERIAL_SURFACE_POLISHED
       || materialId == MATERIAL_SURFACE_GLAZED) {
      return makeSurfaceSpecularMaterial(0.35, 0.28, 0.035);
   }
   if (materialId == MATERIAL_SURFACE_RAW_METAL) {
      return makeSurfaceSpecularMaterial(0.42, 0.22, 0.034);
   }
   if (materialId == MATERIAL_SURFACE_OXIDIZED_COPPER) {
      return makeSurfaceSpecularMaterial(0.56, 0.16, 0.028);
   }
   if (materialId == MATERIAL_SURFACE_SNOW) {
      return makeSurfaceSpecularMaterial(0.72, 0.08, 0.025);
   }
   if (materialId == 10061.0) {
      return makeSurfaceSpecularMaterial(0.44, 0.18, 0.028);
   }
   if (getSurfaceFoliageAmount(materialId) > 0.0) {
      return makeSurfaceSpecularMaterial(0.70, 0.035, 0.025);
   }
   return makeSurfaceSpecularMaterial(0.64, 0.10, 0.025);
}

#endif
