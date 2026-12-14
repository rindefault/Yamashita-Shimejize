uniform sampler2D texture;
uniform int renderStage;
uniform vec3 cameraPosition;

#include "/shader.h"
#include "/common/shadow_foliage_capabilities.glsl"

// Water and leaf metadata share the existing real shadow colour. OptiFine may reserve a
// second shadow attachment for its custom cloud sampler; never draw to it.
/* DRAWBUFFERS:0 */

/*
const bool shadowcolor0Clear = true;
const vec4 shadowcolor0ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
*/

varying vec2 texUV;
varying float alpha;
varying float shadowMaterialId;
varying float shadowCutoutMask;
varying vec3 shadowLeafPosition;
varying vec3 shadowLeafNormal;

#ifdef YS_SHADOW_FOLIAGE_WIND_ACTIVE
uniform ivec2 atlasSize;
uniform float frameTimeCounter;
uniform float rainStrength;
varying vec4 shadowFoliageSpriteBounds;
varying vec2 shadowFoliageLocalUV;
varying float shadowFoliageSkyUV;
varying vec2 shadowFoliageWorldXZ;
#include "/common/shadow_foliage_wind.glsl"
#endif

#include "/common/material_ids.glsl"
#include "/common/leaf_shadow_metadata.glsl"

void main() {
   float casterMaterialId = getDecodedMaterialId(shadowMaterialId);
   // Compute UV and foliage-wind gradients before any discard or early return.
   vec2 textureDx = dFdx(texUV);
   vec2 textureDy = dFdy(texUV);
   vec2 shadowSampleUV = texUV;
   #ifdef YS_SHADOW_FOLIAGE_WIND_ACTIVE
      vec2 foliageLocalDx = dFdx(shadowFoliageLocalUV);
      vec2 foliageLocalDy = dFdy(shadowFoliageLocalUV);
      float foliageSkyDx = dFdx(shadowFoliageSkyUV);
      float foliageSkyDy = dFdy(shadowFoliageSkyUV);
      #ifdef YS_FOLIAGE_AT_MIDBLOCK
      vec2 foliageWorldDx = vec2(0.0);
      vec2 foliageWorldDy = vec2(0.0);
      #else
      vec2 foliageWorldDx = dFdx(shadowFoliageWorldXZ);
      vec2 foliageWorldDy = dFdy(shadowFoliageWorldXZ);
      #endif
      shadowSampleUV = getShadowFoliageWindUV(texUV, foliageLocalDx, foliageLocalDy,
                                            foliageSkyDx, foliageSkyDy,
                                            shadowFoliageWorldXZ, foliageWorldDx, foliageWorldDy,
                                            rainStrength);
   #endif
   bool stableAlphaCaster = shadowCutoutMask > 0.5;
   #ifdef MC_RENDER_STAGE_TERRAIN_CUTOUT
      stableAlphaCaster = stableAlphaCaster || renderStage == MC_RENDER_STAGE_TERRAIN_CUTOUT;
   #endif
   #ifdef MC_RENDER_STAGE_TERRAIN_CUTOUT_MIPPED
      stableAlphaCaster = stableAlphaCaster || renderStage == MC_RENDER_STAGE_TERRAIN_CUTOUT_MIPPED;
   #endif
   // Only mapped foliage shares the deterministic texture-row wave. Keep
   // cutout coverage at LOD0, never fade it with the shadow camera footprint.
   // Other casters retain their original coordinate and gradient sampling.
   vec4 albedo;
   #ifdef YS_GLSL_MODERN
      if (stableAlphaCaster) albedo = textureLod(texture, shadowSampleUV, 0.0);
      else albedo = textureGrad(texture, shadowSampleUV, textureDx, textureDy);
   #elif defined(YS_TEXTURE_GRAD_ARB)
      if (stableAlphaCaster) albedo = texture2DLod(texture, shadowSampleUV, 0.0);
      else albedo = texture2DGradARB(texture, shadowSampleUV, textureDx, textureDy);
   #else
      // One unconditional implicit-gradient lookup on legacy hardware.
      albedo = texture2D(texture, shadowSampleUV, stableAlphaCaster ? -16.0 : 0.0);
   #endif

   #if CLOUD_SHADOWS == 0
      #ifdef MC_RENDER_STAGE_CLOUDS
         // Identify vanilla cloud geometry exactly. On legacy loaders without
         // render stages, keep all casters instead of guessing from height.
         if (renderStage == MC_RENDER_STAGE_CLOUDS) discard;
      #endif
   #endif

   if (isNetherPortalBlock(casterMaterialId)) {
      discard;
   }
   // The loader keeps opaque depth separately in shadowtex1. The translucent
   // water depth in shadowtex0 plus this exact material marker identifies the
   // sun's water column for underwater block lighting and absorption.
   if (isWaterBlock(casterMaterialId)) {
      gl_FragData[0] = vec4(0.0, 0.0, 0.0, 1.0);
      return;
   }

   // Terrain vertex alpha is ambient occlusion, not texture coverage. Entity
   // and particle casters may still use it as actual opacity.
   float vertexCoverage = casterMaterialId >= 10000.0 ? 1.0 : alpha;
   albedo.a *= vertexCoverage;

   if (albedo.a < 0.10) {
      discard;
   }

   gl_FragData[0] = vec4(albedo.rgb, 0.0);
   if (casterMaterialId == 10061.0) {
      vec3 leafNormal = shadowLeafNormal
         * inversesqrt(max(dot(shadowLeafNormal, shadowLeafNormal), 1e-20));
      // Only opaque texels of axis-aligned leaf faces carry the voxel tag.
      // Alpha holes, water and non-axis-aligned leaf cards keep their old paths.
      if (isLeafShadowAxisNormal(leafNormal)) {
         vec3 leafCell = getLeafShadowCell(shadowLeafPosition, leafNormal);
         gl_FragData[0] = vec4(getLeafShadowCellColor(leafCell), 0.25);
      }
   }
}
