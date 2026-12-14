#ifndef YS_SURFACE_LIGHTING_GLSL
#define YS_SURFACE_LIGHTING_GLSL

#include "/common/pass_classes.glsl"
#include "/common/interior_lighting.glsl"
#include "/common/daylight_balance.glsl"
#include "/common/nether_atmosphere.glsl"
#include "/common/night_vision.glsl"

#if defined(IS_GBUFFERS_TEXTURED) || defined(IS_GBUFFERS_TEXTURED_LIT)
   #ifndef MC_RENDER_STAGE_PARTICLES
      #define MC_RENDER_STAGE_PARTICLES 19
   #endif
#endif

#if defined(OVERWORLD) && CLOUD_STYLE == 2 && CLOUD_SHADOWS > 0
#ifdef IS_IRIS
uniform sampler2D cloudstex;
#else
uniform sampler2D gaux1;
#endif
#include "/common/cloud_field.glsl"
#endif

// Working colours stay in the pack's existing scene-encoded domain. Each
// receiver evaluates its environment once, without a second lightmap palette.
vec3 lightColor = vec3(1.0);
vec3 ambientColor = vec3(0.0);

#ifdef OVERWORLD
#include "/common/surface_receiver.glsl"
float getSurfaceLeafTexelTransmission(vec3 untintedAtlasColor) {
   // Texture-painted veins/gaps transmit less than the bright leaf body.
   // Reuse the ordinary filtered atlas sample, not animated noise or a new map.
   return mix(0.45, 1.0, smoothstep(0.10, 0.80,
      clamp(luma(untintedAtlasColor), 0.0, 1.0)));
}

vec3 getSurfaceSkyLighting(
   vec3 normalView, vec3 worldNormal, vec3 playerPosition, vec2 lightmapUV,
   float shadowVisibility, float foliageAmount, float leafAmount, float leafSelfTransmission,
   out vec3 foliageBacklight
) {
   #ifdef YS_TERRAIN_ATMOSPHERE_ACTIVE
   AtmosphereState atmosphere = getTerrainAtmosphereState();
   #else
   AtmosphereState atmosphere = getAtmosphereSkyState(
       timeAngle, skyColor, fogColor, rainStrength, rainFactor);
   #endif
   bool flatResponse = FLAT_LIGHTING == 1;
   #if FLAT_LIGHTING != 1 && (defined(IS_GBUFFERS_TEXTURED) || defined(IS_GBUFFERS_TEXTURED_LIT))
      #if defined(YS_LOADER_HAS_RENDER_STAGE_PARTICLES) || defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11904
         flatResponse = renderStage == MC_RENDER_STAGE_PARTICLES;
      #else
         // Pre-1.19.4 OptiFine leaves renderStage == 0 and particles carry no
         // valid vertex normal; match BSL/Complementary flat particle response.
         flatResponse = true;
      #endif
   #endif
   vec3 viewPosition = playerToView(playerPosition);
   vec3 viewRay = viewPosition * inversesqrt(max(dot(viewPosition, viewPosition), 1e-8));
   ReceiverInput receiver = getReceiverInput(dot(normalView, sunVec), worldNormal.y,
      dot(sunVec, upVec), dot(viewRay, sunVec), lightmapUV.y, shadowVisibility,
      foliageAmount, leafAmount, leafSelfTransmission, atmosphere.weatherAmount,
      screenBrightness, isEyeInWater == 0, flatResponse);
   float exteriorWeight = 1.0 - receiver.interiorWeight;
   #ifdef YS_TERRAIN_FRAME_PALETTE_ACTIVE
   lightColor = getFramePaletteDirectColor(exteriorWeight, atmosphere.weatherAmount);
   ambientColor = getFramePaletteAmbientColor();
   #else
   lightColor = getAtmosphereDirectColor(atmosphere, exteriorWeight);
   ambientColor = getAtmosphereAmbientColor(atmosphere);
   #endif
   float cloudTransmission = 1.0;
   #if CLOUD_STYLE == 2 && CLOUD_SHADOWS > 0
      float cloudReceiverSunlight = max(receiver.sunlight,
         receiver.skyAccess * receiver.solarEnergy * leafSelfTransmission * leafAmount);
      float cloudShadowBlend = smoothstep(0.015, 0.10, clamp(receiver.sunUp, 0.0, 1.0));
      if (cloudReceiverSunlight > 0.001 && CLOUD_SHADOW_STRENGTH > 0.0 && cloudShadowBlend > 0.0) {
         vec3 cloudWorldPos = playerPosition + cameraPosition;
         vec3 worldLight = mat3(gbufferModelViewInverse) * sunVec;
         cloudTransmission = mix(1.0, getCloudSunTransmission(cloudWorldPos, worldLight), cloudShadowBlend);
      }
   #endif
   return applyNightVisionLift(getReceiverLighting(receiver, atmosphere, cloudTransmission, lightColor, ambientColor, foliageBacklight));
}

vec3 getSurfaceSkyLighting(
   vec3 normalView, vec3 worldNormal, vec3 playerPosition,
   vec2 lightmapUV, float shadowVisibility, float foliageAmount, float leafAmount,
   out vec3 foliageBacklight
) {
   return getSurfaceSkyLighting(normalView, worldNormal, playerPosition,
      lightmapUV, shadowVisibility, foliageAmount, leafAmount, 0.0, foliageBacklight);
}

vec3 getSurfaceSkyLighting(
   vec3 normalView,
   vec3 worldNormal,
   vec3 playerPosition,
   vec2 lightmapUV,
   float shadowVisibility,
   float foliageAmount,
   float leafAmount
) {
   // Non-terrain callers retain their original sky-lighting contract.
   vec3 unusedBacklight;
   return getSurfaceSkyLighting(normalView, worldNormal, playerPosition,
      lightmapUV, shadowVisibility, foliageAmount, leafAmount, unusedBacklight);
}

#else
#ifdef THE_END
#include "/common/end_ambient.glsl"
#endif

void doLighting(inout vec4 color, inout vec3 shadowMult, vec3 normalM,
                vec3 worldGeoNormal, vec2 lightmapUV) {
   float lm = max(clamp(lightmapUV.x, 0.0, 1.0), clamp(lightmapUV.y, 0.0, 1.0));
   lm = max(lm, clamp(nightVision, 0.0, 1.0) * 0.85);
   float faceShade = 1.0;
   #if FLAT_LIGHTING == 0
      bool flatParticleOrOrb = false;
      #if (defined(IS_GBUFFERS_TEXTURED) || defined(IS_GBUFFERS_TEXTURED_LIT)) && !defined(IS_GBUFFERS_ENTITIES) && !defined(IS_GBUFFERS_HAND)
         #if defined(YS_LOADER_HAS_RENDER_STAGE_PARTICLES) || defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11904
            flatParticleOrOrb = renderStage == MC_RENDER_STAGE_PARTICLES;
         #else
            flatParticleOrOrb = true;
         #endif
      #endif
      #ifdef IS_GBUFFERS_ENTITIES
         if (entityId == 11004) flatParticleOrOrb = true;
      #endif
      if (!flatParticleOrOrb) {
         vec3 normalWeight = worldGeoNormal * worldGeoNormal;
         float upShade = worldGeoNormal.y >= 0.0 ? 1.0 : 0.50;
         faceShade = dot(normalWeight, vec3(0.60, upShade, 0.80));
         faceShade = mix(1.0, faceShade, clamp(dot(normalWeight, vec3(1.0)), 0.0, 1.0));
      }
   #endif
   #ifdef THE_END
      color.rgb *= mix(0.86, 1.0, lm) * faceShade
                 * pow2(1.0 - darknessLightFactor);
   #else
      color.rgb *= mix(0.38, 1.0, lm) * faceShade
                 * pow2(1.0 - darknessLightFactor);
   #endif
}
#endif

#endif
