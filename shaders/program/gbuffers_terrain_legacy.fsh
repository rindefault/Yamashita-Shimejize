#define gbuffers_terrain_legacy

#include "/shader.h"
#define YS_CUSTOM_TEXTURES_GBUFFERS
#include "/common/custom_textures.glsl"

uniform vec3 cameraPosition;
uniform sampler2D lightmap;

uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferProjection;

uniform float rainStrength;
uniform float rainFactor;
uniform float wetness;
uniform float isCold;
uniform float isWarm;
uniform float darknessLightFactor;
uniform float screenBrightness;
uniform float timeAngle;
uniform float frameTimeCounter;
uniform int isEyeInWater;
uniform sampler2D texture;
uniform vec3 fogColor;
uniform vec3 skyColor;
#if defined(OVERWORLD) && ENABLE_PUDDLES > 0 && REFLECTIONS == 0 && ENABLE_SPECULAR > 0
uniform vec3 shadowLightPosition;
#endif

float torchStrength;

varying vec3 upVec;
varying vec3 sunVec;
varying vec2 lmcoord;
varying vec3 normal;
varying float fogMix;
varying float isLava;
#if defined(THE_NETHER) && NETHER_LAVA_STABILIZATION > 0
varying float lavaFrameAdjustment;
#endif
varying vec2 lightUV;
varying vec2 texUV;
varying vec2 surfaceLocalUV;
varying vec3 worldPos;
varying vec4 color;
varying float foliageWindMask;
varying float materialId;
varying float hotSourceMask;
varying float hotGlowSourceMask;
varying float emissiveColorFamily;

#ifdef HAND_DYNAMIC_LIGHTING
uniform int heldBlockLightValue;
uniform int heldBlockLightValue2;
#endif

#include "/common/math.glsl"
#include "/common/material_ids.glsl"
#include "/common/snow_surface.glsl"
#include "/common/pass_classes.glsl"

const int passType = PASS_TERRAIN;

#include "/common/transformations.fsh"
#include "/common/terrain_receiver.glsl"
#include "/common/getTorchStrength.vsh"
#include "/common/getTorchColor.fsh"
#include "/common/terrain_atmosphere.glsl"
#include "/common/getSkyAndFogColors.fsh"
#include "/common/getLightColor.fsh"
#include "/common/getSubmergedFogColor.glsl"
#include "/common/blindness_fog.glsl"
#include "/common/reflection_source_metadata.glsl"
#include "/common/atmosphere_fog.glsl"
#include "/common/effect_metadata.glsl"
#include "/common/emissive_surface.glsl"
#include "/common/torch_material.glsl"
#include "/common/lantern_material.glsl"
#include "/common/campfire_material.glsl"
#include "/common/furnace_material.glsl"
#include "/common/pixel_specular.glsl"
#include "/common/surface_material.glsl"
#include "/common/surface_ambient_occlusion.glsl"
#include "/common/getFoliageWindUV.glsl"
#include "/common/pixel_relief.glsl"
#include "/common/puddle_opaque.glsl"

#ifdef YS_SHADOW_DATA_ACTIVE
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;
uniform sampler2D shadowtex0;
uniform sampler2D shadowtex1;
uniform sampler2D shadowcolor0;
#include "/common/shadow_sampling.glsl"
#endif

#ifdef YS_DIRECTIONAL_LIGHT_ACTIVE
varying vec3 sunColor;
varying float diffuse;

#include "/common/getSunStrength.fsh"
#endif

#include "/common/leaf_transmission.glsl"
#include "/common/leaf_shadow_exposure.glsl"

#if ENABLE_WATER_CAUSTICS > 0 && defined(OVERWORLD)
#include "/common/underwater_surface_lighting.glsl"
#endif

#define fragColor0 gl_FragData[0]
#define hotMaskOut gl_FragData[1]
#define infoOut gl_FragData[2]
#include "/common/end_bloom_geometry.glsl"
#if defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11605
#ifndef YS_END_BLOOM_FOREGROUND
// colortex9Clear=true clears colortex9 before terrain draws; late entity/hand/particle
// passes still invalidate colortex9. Skipping RGBA32F writes here saves ~150 MB/frame.
/* DRAWBUFFERS:027 */
#endif
#else
/* DRAWBUFFERS:027 */
#endif
#if defined(YS_END_BLOOM_FOREGROUND) && REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)
#define waterPayloadInvalidOut gl_FragData[3]
#endif

#if defined(OVERWORLD) && defined(IS_GBUFFERS_TERRAIN) && ENABLE_PUDDLES > 0
#include "/common/puddle_mask.glsl"
#endif

void main() {
   #if defined(YS_END_BLOOM_FOREGROUND) && REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)
      waterPayloadInvalidOut = vec4(0.0);
   #endif
   // Decode the categorical varying once at the fragment boundary. Reusing
   // the same integer payload keeps foliage, leaf AO and specular in agreement.
   float surfaceMaterialId = getDecodedMaterialId(materialId);
   surfaceMaterialId = getSnowSurfaceShadingMaterial(surfaceMaterialId);
   TerrainReceiverDerivatives receiverDerivatives = getTerrainReceiverDerivatives(
      worldPos, surfaceLocalUV, color, lightUV, fogMix);
   vec2 pixelationOffset = getTerrainTexelOffset(texture, texUV, receiverDerivatives, 1.0);
   // Only snapped skylight participates in wind/coverage. Other receiver
   // arithmetic is unnecessary for transparent holes, but its derivatives
   // must still include those lanes in the full quad captured above.
   float windSkyUV = clamp(snapToTexel(lightUV.y, pixelationOffset,
      receiverDerivatives.lightDx.y, receiverDerivatives.lightDy.y), 0.0, 1.0);
   vec2 sampleUV = getFoliageWindUV(texUV, (windSkyUV - 0.03125) * (16.0 / 15.0),
                                    worldPos.xz + cameraPosition.xz, rainStrength);
   vec4 albedo = getFoliageTexture(texture, texUV, sampleUV);
   if (albedo.a < 0.1) {
      discard;
   }

   vec3 worldGeoNormal = safeNormalize(mat3(gbufferModelViewInverse) * normal, vec3(0.0, 1.0, 0.0));
   vec3 texelPlayerPos = snapToTexel(worldPos, pixelationOffset,
      receiverDerivatives.positionDx, receiverDerivatives.positionDy);
   #if LIGHT_PIXEL_DENSITY > 0
      #if LIGHT_PIXEL_DENSITY == 16
         vec2 lightOffset = pixelationOffset;
         vec3 lightPlayerPos = texelPlayerPos;
      #else
         vec2 lightOffset = getTerrainTexelOffset(texture, texUV, receiverDerivatives,
            float(LIGHT_PIXEL_DENSITY) / 16.0);
         vec3 lightPlayerPos = snapToTexel(worldPos, lightOffset,
            receiverDerivatives.positionDx, receiverDerivatives.positionDy);
      #endif
   #else
      vec2 lightOffset = vec2(0.0);
      vec3 lightPlayerPos = worldPos;
   #endif
   #if SPECULAR_PIXEL_SIZE == 1
      vec3 specularPlayerPos = texelPlayerPos;
   #else
      vec3 specularPlayerPos = snapToTexel(worldPos,
         getTerrainTexelOffset(texture, texUV, receiverDerivatives, 1.0 / float(SPECULAR_PIXEL_SIZE)),
         receiverDerivatives.positionDx, receiverDerivatives.positionDy);
   #endif
   vec2 runtimeLightUV = clamp(snapToTexel(lightUV, lightOffset,
      receiverDerivatives.lightDx, receiverDerivatives.lightDy), 0.0, 1.0);
   // Vertex tint and baked AO must use the same atlas centre. Leaving RGB
   // interpolated retained smooth triangle gradients inside otherwise snapped
   // light texels, especially on biome-tinted blocks.
   vec4 texelVertexColor = clamp(snapToTexel(color, pixelationOffset,
      receiverDerivatives.colorDx, receiverDerivatives.colorDy), 0.0, 1.0);
   // Keep the final fog blend on the same texture receiver as surface light.
   // This also covers underwater fog; its scalar varying remained smooth
   // inside a texel after the material/AO inputs had already been snapped.
   float surfaceFogMix = clamp(snapToTexel(fogMix, pixelationOffset,
      receiverDerivatives.fogDx, receiverDerivatives.fogDy), 0.0, 1.0);
   float ambientOcclusion = texelVertexColor.a;
   #if defined(THE_NETHER) && NETHER_LAVA_STABILIZATION > 0
   albedo.rgb *= 1.0 + lavaFrameAdjustment;
   #endif
   vec4 unlitTexel = albedo;
   albedo.rgb *= texelVertexColor.rgb;


   vec4 ambient = vec4(0.0);
   #ifndef OVERWORLD
   ambient = texture2D(lightmap, vec2(AMBIENT_UV.s, runtimeLightUV.t));
   #endif

   float dayBright = smoothstep(-0.06, 0.10, dot(sunVec, upVec));
   float surfaceShadowVisibility = 1.0;
   #ifdef YS_LEAF_SHADOW_EXPOSURE_ACTIVE
      float leafShadowExposure = 1.0;
      if (surfaceMaterialId == 10061.0 && dayBright > 0.0 && isEyeInWater == 0)
         leafShadowExposure = getLeafShadowExposure(runtimeLightUV);
   #endif
   #ifdef YS_DIRECTIONAL_LIGHT_ACTIVE
      float sampledSunStrength;
      vec2 cachedShadowMapUV = vec2(-1.0);
      float cachedShadowNormDist = 2.0;
      #ifdef YS_LEAF_SHADOW_EXPOSURE_ACTIVE
      if (leafShadowExposure <= 0.00001) {
         // The crown interior receives ambient/AO and torch light. No shadow
         // queries are needed for its absent direct leaf-light contribution.
         surfaceShadowVisibility = 0.0;
         sampledSunStrength = 0.0;
      } else {
      #endif
      // YS_SURFACE_ZERO_WORK_CONTEXT
      #ifdef YS_SHADOW_MAP_ACTIVE
         ShadowPixelContext shadowPixelContext = getShadowPixelContextFromNormal(
            worldPos, receiverDerivatives.positionDx, receiverDerivatives.positionDy, worldGeoNormal);
         shadowPixelContext.leafReceiver = float(surfaceMaterialId == 10061.0);
         #if SHADOW_PIXEL > 0
         #if SHADOW_PIXEL == 16
         vec3 shadowSamplePos = texelPlayerPos;
         #else
         vec3 shadowSamplePos = snapToTexel(worldPos,
            getTerrainTexelOffset(texture, texUV, receiverDerivatives, float(SHADOW_PIXEL) / 16.0),
            receiverDerivatives.positionDx, receiverDerivatives.positionDy);
         #endif
         shadowPixelContext.textureSamplePosition = shadowSamplePos;
         shadowPixelContext.hasTextureSample = 1.0;
         #endif
      #endif
      #ifdef YS_SHADOW_MAP_ACTIVE
         getSunLightingWithUV(dayBright, shadowPixelContext,
                              sampledSunStrength, surfaceShadowVisibility,
                              cachedShadowMapUV, cachedShadowNormDist);
      #else
         getSunLighting(dayBright, sampledSunStrength, surfaceShadowVisibility);
      #endif
      #ifdef YS_LEAF_SHADOW_EXPOSURE_ACTIVE
         surfaceShadowVisibility *= leafShadowExposure;
      }
      #endif
   #endif

   vec2 lmCoordM = runtimeLightUV;
   float blockLight = runtimeLightUV.s;
   vec3 normalM = normal;
   vec3 shadowMult = vec3(1.0);
   vec3 worldShadingNormal = worldGeoNormal;
   #if defined OVERWORLD && ENABLE_PIXEL_RELIEF > 0
      if (runtimeLightUV.y > 0.04)
         worldShadingNormal = getPixelReliefNormalFromDerivatives(texture, texUV, foliageSpriteBounds,
            unlitTexel, worldGeoNormal, surfaceMaterialId, hotGlowSourceMask,
            receiverDerivatives.positionDx, receiverDerivatives.positionDy,
            receiverDerivatives.uvDx, receiverDerivatives.uvDy);
      if (any(notEqual(worldShadingNormal, worldGeoNormal)) || dot(normalM, normalM) <= 1e-20)
         normalM = safeNormalize(mat3(gbufferModelView) * worldShadingNormal, vec3(0.0, 0.0, 1.0));
   #endif
   float puddleMask = 0.0;
   #if defined(OVERWORLD) && defined(IS_GBUFFERS_TERRAIN) && ENABLE_PUDDLES > 0
      puddleMask = getPuddleMask(worldPos + cameraPosition, worldGeoNormal, lmCoordM, albedo.a, materialId);
   #endif

   vec3 albedoUnlit = albedo.rgb;
   #ifdef OVERWORLD
      float foliageAmount = getSurfaceFoliageAmount(surfaceMaterialId);
      float leafAmount = float(surfaceMaterialId == 10061.0);
      float leafSelfTransmission = 0.0;
      if (leafAmount > 0.0 && isEyeInWater == 0 && dayBright > 0.001
          && FOLIAGE_TRANSLUCENCY > 0.0 && surfaceShadowVisibility < LEAF_SELF_TRANSMISSION_MAX
          #ifdef YS_LEAF_SHADOW_EXPOSURE_ACTIVE
          && leafShadowExposure > 0.00001
          && surfaceShadowVisibility < LEAF_SELF_TRANSMISSION_MAX * leafShadowExposure
          #endif
          && lmCoordM.y > 0.05)
         leafSelfTransmission = getLeafSelfTransmission(texelPlayerPos, worldGeoNormal);
      #ifdef YS_LEAF_SHADOW_EXPOSURE_ACTIVE
         leafSelfTransmission *= leafShadowExposure;
      #endif
      vec3 foliageBacklight;
      ambient.rgb = getSurfaceSkyLighting(normalM, worldShadingNormal, texelPlayerPos,
         lmCoordM, surfaceShadowVisibility, foliageAmount, leafAmount,
         leafSelfTransmission, foliageBacklight);
      foliageBacklight *= mix(1.0, getSurfaceLeafTexelTransmission(unlitTexel.rgb), leafAmount);
   #else
      doLighting(albedo, shadowMult, normalM, worldGeoNormal, lmCoordM);
   #endif

   // Source radiance is authored texture light, not reflected sunlight or AO.
   // Classify once here and reuse the same support for heat/bloom metadata.
   bool hasSourceMaterial = emissiveColorFamily > 0.0;
   #if ENABLE_ORE_GLOW > 0
      hasSourceMaterial = hasSourceMaterial || isGemOreBlock(surfaceMaterialId);
   #endif
   torchStrength = getTorchStrength(blockLight);
   vec3 emissiveColor = vec3(0.0);
   vec4 emissiveSurface = vec4(0.0);
   vec2 torchSurface = vec2(0.0);
   vec2 lanternSurface = vec2(0.0);
   vec2 torchMaterialLight = vec2(torchStrength, 0.0);
   if (hasSourceMaterial) {
      emissiveColor = getEmissiveSourceColor(surfaceMaterialId, unlitTexel.rgb, albedoUnlit);
      emissiveSurface = getEmissiveSurfaceResponse(surfaceMaterialId,
         emissiveColor, albedo.a, vec3(hotSourceMask, hotGlowSourceMask, emissiveColorFamily));
      torchSurface = getTorchSurfaceResponse(surfaceMaterialId, unlitTexel.rgb, albedo.a);
      lanternSurface = getLanternSurfaceResponse(surfaceMaterialId, unlitTexel.rgb, albedo.a);
      float torchLocalY = snapToTexel(surfaceLocalUV.y, pixelationOffset,
         receiverDerivatives.uvDx.y, receiverDerivatives.uvDy.y);
      torchMaterialLight = getTorchMaterialLight(torchStrength, torchSurface,
         torchLocalY, 0.5 * (foliageSpriteBounds.w - foliageSpriteBounds.y), worldGeoNormal);
      torchStrength = torchMaterialLight.x;
      torchStrength = getCampfireBlockStrength(surfaceMaterialId, torchStrength,
         lightPlayerPos + cameraPosition, emissiveSurface.z);
      torchStrength = getFurnaceBlockStrength(surfaceMaterialId, torchStrength, emissiveSurface.z);
   }
   vec3 torchContrib = getTorchColorAt(ambient.rgb, torchStrength, lightPlayerPos,
      lmCoordM.y, worldGeoNormal);
   torchContrib = max(torchContrib, getTorchShaftLighting(torchMaterialLight.y));

   #if defined(THE_NETHER) && !defined(IS_GBUFFERS_HAND)
      ambient.rgb = getNetherCavernAmbient(ambient.rgb, runtimeLightUV.x, 1.0, isEyeInWater);
      ambient.rgb = max(ambient.rgb, vec3(0.72, 0.66, 0.62) * clamp(nightVision, 0.0, 1.0));
   #endif
   #ifdef THE_END
      ambient.rgb = getEndAmbient(ambient.rgb);
   #endif
   albedo.rgb *= ambient.rgb;
   albedo.rgb += albedoUnlit * torchContrib;
   #ifdef OVERWORLD
      // Plant blades receive light through their thin body. Ease only their
      // baked AO; opaque block creases retain the texel-snapped occlusion.
      ambientOcclusion = getSurfaceAmbientOcclusion(
         ambientOcclusion, foliageAmount, surfaceMaterialId);
      albedo.rgb *= pow2(1.0 - darknessLightFactor);
   #endif
   albedo.rgb *= ambientOcclusion;
   #ifdef OVERWORLD
      albedo.rgb += getSurfaceFoliageTransmissionTint(albedoUnlit)
         * foliageBacklight * ambientOcclusion * pow2(1.0 - darknessLightFactor);
   #endif
   if (hasSourceMaterial) {
      albedo.rgb = getTorchSourceRadiance(albedo.rgb, albedoUnlit, torchSurface.y, lmCoordM.y);
      albedo.rgb = getLanternSourceRadiance(albedo.rgb, albedoUnlit, lanternSurface.y);
      albedo.rgb = getMaterialSourceRadiance(albedo.rgb, emissiveColor, emissiveSurface, surfaceMaterialId);
   }

   #if ENABLE_WATER_CAUSTICS > 0 && defined(OVERWORLD)
      if (WATER_CAUSTICS_STRENGTH > 0.0 && surfaceShadowVisibility > 0.0
          && dayBright > 0.0
          && lmCoordM.y > 0.015 && albedo.a >= 0.94 && hotGlowSourceMask < 0.99) {
         vec3 worldLightDirection = mat3(gbufferModelViewInverse) * sunVec;
         if (dot(worldGeoNormal, worldLightDirection) > 0.02) {
            bool mayHaveWaterAbove = true;
            #if defined(YS_DIRECTIONAL_LIGHT_ACTIVE) && defined(YS_FAST_SURFACE_SHADOW_FILTER) && defined(YS_SHADOW_MAP_ACTIVE)
               if (cachedShadowNormDist < 1.0 && cachedShadowMapUV.x >= 0.0) {
                  mayHaveWaterAbove = hasWaterMarkerAtShadowUV(cachedShadowMapUV);
               } else if (cachedShadowNormDist >= 1.0 && cachedShadowNormDist < 1.5) {
                  mayHaveWaterAbove = false;
               }
            #endif
            if (mayHaveWaterAbove) {
               vec3 causticColor = addUnderwaterSurfaceCaustics(
                  albedo.rgb,
                  albedoUnlit,
                  texelPlayerPos + cameraPosition,
                  worldGeoNormal,
                  worldLightDirection,
                  lightColor,
                  fogColor,
                  lmCoordM.y,
                  dayBright,
                  rainStrength,
                  albedo.a,
                  frameTimeCounter,
                  surfaceShadowVisibility,
                  WATER_CAUSTICS_STRENGTH
               );
               float causticReceiver = 1.0
                  - clamp(hotGlowSourceMask, 0.0, 1.0) * 0.92;
               albedo.rgb = mix(albedo.rgb, causticColor, causticReceiver);
            }
         }
      }
   #endif

   // A broad dielectric sun response is present on ordinary blocks, while
   // exposed wet top faces become smoother. This is evaluated in the material
   // pass, so it follows real block normals instead of drawing a screen-space
   // circular spot.
   #if defined OVERWORLD && ENABLE_SPECULAR > 0
      // YS_SURFACE_ZERO_WORK_SPECULAR
      float skyAccess = dayBright > 0.0 ? getSurfaceSpecularSkyAccess(lmCoordM.y) : 0.0;
      if (surfaceShadowVisibility > 0.0 && skyAccess > 0.0) {
         float rainExposure = smoothstep(0.52, 0.92, lmCoordM.y);
         float upFacing = smoothstep(0.12, 0.94, worldGeoNormal.y);
         float rainFilm = smoothstep(0.08, 0.82, max(rainStrength, wetness))
                        * rainExposure * upFacing * step(0.001, WET_SPECULAR_STRENGTH);
         float emitterResponse = 1.0 - clamp(hotGlowSourceMask, 0.0, 1.0) * 0.92;
         SurfaceSpecularMaterial surfaceMaterial = getSurfaceSpecularMaterial(
            surfaceMaterialId, unlitTexel.rgb, worldGeoNormal);
         SurfaceSpecularMaterial wetMaterial = getWetSurfaceSpecularMaterial(surfaceMaterialId);
         float roughness = mix(surfaceMaterial.roughness,
            min(surfaceMaterial.roughness, wetMaterial.roughness), rainFilm);
         float baseReflectance = mix(surfaceMaterial.baseReflectance, wetMaterial.baseReflectance, rainFilm);
         float dryStrength = SPECULAR_STRENGTH * surfaceMaterial.strength;
         float wetStrength = WET_SPECULAR_STRENGTH * wetMaterial.strength * rainFilm;
         float directVisibility = dayBright * surfaceShadowVisibility * skyAccess
                                * getRainSurfaceTransmission(
                                   getAtmosphereWeatherAmount(rainStrength, rainFactor),
                                   1.0 - getInteriorLightingWeight(lmCoordM.y),
                                   1.0 - rainStrength * 0.78)
                                * float(SUN_BRIGHTNESS > 0.0 || MOON_BRIGHTNESS > 0.0);
         float puddleOverlap = 1.0 - puddleMask * 0.72;
         float maximumContribution = (dryStrength + wetStrength)
                                   * directVisibility * emitterResponse
                                   * puddleOverlap * ambientOcclusion;
         if (maximumContribution > 0.001) {
            vec3 worldSpecularNormal = getSurfaceSpecularNormalWorld(
               worldGeoNormal, worldShadingNormal);
            vec3 viewSpecularNormal = normalize(
               mat3(gbufferModelView) * worldSpecularNormal);
            float specularTerm = getPixelSpecularTerm(
               viewSpecularNormal, sunVec, -playerToView(specularPlayerPos),
               roughness, baseReflectance, dot(sunVec, upVec));
            vec3 specularColor = getSpecularLightColor(sunColor, lightColor);
            albedo.rgb += specularColor * specularTerm * maximumContribution;
         }
      }
   #endif

   float rainAmtFog = 0.0;
   #ifdef OVERWORLD
      if (isEyeInWater == 0) rainAmtFog = getRainAtmosphereAmount(rainStrength, rainFactor);
   #endif

   float fogMixFinal = surfaceFogMix;
   fogMixFinal = applyRainFogDensity(fogMixFinal, rainAmtFog, 0.22, 0.76, 0.36);
   fogMixFinal = getStyledFogAmount(fogMixFinal, gl_FragCoord.xy);
   vec3 viewPos = playerToView(texelPlayerPos);
   // Sky/fog choose their own shared artistic grid inside the atmosphere helper.
   float dither = 0.5;

   vec3 viewRay = viewPos / max(length(viewPos), 0.0001);
   float VoU = clamp(dot(viewRay, upVec), 0.0, 1.0);
   float VoL = clamp(dot(viewRay, sunVec), 0.0, 1.0);
   vec3 finalFogColor = fogColor;
   if (isEyeInWater != 0) {
      finalFogColor = getSubmergedFogColor(isEyeInWater, fogColor);
   }
   #if defined OVERWORLD
      else {
         // Match gbuffers_skybasic exactly. Weather already lives inside the
         // shared atmosphere state, so it must not warp the light direction a
         // second time only for terrain fog.
         finalFogColor = getSky(VoU, VoL, dither);
      }
   #elif defined THE_NETHER
      if (isEyeInWater == 0) {
         finalFogColor = getNetherAirFogColor(fogColor);
      }
   #else
      if (isEyeInWater == 0) {
         finalFogColor = fogColor;
      }
   #endif

   albedo.rgb = applyRainFogDesaturation(albedo.rgb, rainAmtFog, fogMixFinal, 0.26, 0.84, 1.0);
   albedo.rgb = mix(albedo.rgb, finalFogColor, fogMixFinal);
   albedo.rgb = applyBlindnessFog(albedo.rgb, length(viewPos));

   #if defined(OVERWORLD) && ENABLE_PUDDLES > 0 && REFLECTIONS == 0
      albedo.rgb = applyOpaquePuddleMaterial(albedo.rgb, puddleMask, worldPos,
         fogMixFinal, surfaceShadowVisibility);
   #endif

   float hotMaskHaze = 0.0;
   float hotMaskGlow = 0.0;
   vec2 surfaceEffects = emissiveSurface.xy;
   if (hasSourceMaterial) {
      surfaceEffects = getTorchMaterialEffects(surfaceEffects, torchSurface,
      hotSourceMask, hotGlowSourceMask, lmCoordM.y);
      surfaceEffects = getLanternMaterialEffects(surfaceEffects, lanternSurface,
      hotSourceMask, hotGlowSourceMask);
   }
   hotMaskHaze = surfaceEffects.x;
   hotMaskGlow = surfaceEffects.y;

   float effectMaskData = encodeEffectMetadata(puddleMask, 0.0, 0.0);
   #if defined(THE_NETHER) && ENABLE_COLORED_LIGHTING > 0
      effectMaskData = encodeNetherLavaReceiver(isLava);
   #endif

   fragColor0 = albedo;
   #ifdef YS_END_BLOOM_FOREGROUND
       endGeometryColor = albedo;
   #endif
   hotMaskOut = vec4(hotMaskHaze, hotMaskGlow, 0.0, effectMaskData);
   // Capture this exact geometric axis before translucents overwrite metadata.
   // It bounds reflected colour filtering, not a guessed back-face rejection.
   infoOut = vec4(0.5, encodeReflectionSourceAxis(worldGeoNormal),
      getSurfaceTwoSidedFoliageAmount(surfaceMaterialId), fogMixFinal);
}
