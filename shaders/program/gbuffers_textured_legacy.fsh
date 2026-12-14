#define gbuffers_textured_legacy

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
uniform float darknessLightFactor;
uniform float screenBrightness;
uniform float timeAngle;
uniform float frameTimeCounter;
uniform int entityId;
uniform int isEyeInWater;
uniform int renderStage;
uniform sampler2D texture;
uniform vec3 fogColor;
uniform vec3 skyColor;
uniform vec4 entityColor;
uniform float far;

uniform float viewHeight;
uniform float viewWidth;
uniform sampler2D noisetex;

float torchStrength;

varying vec3 upVec;
varying vec3 sunVec;
varying vec2 lmcoord;
varying vec3 normal;
varying float fogMix;
varying vec2 lightUV;
varying vec2 texUV;
varying vec3 worldPos;
varying vec4 color;
varying vec4 attrColor;
varying float foliageWindMask;

#ifdef HAND_DYNAMIC_LIGHTING
uniform int heldBlockLightValue;
uniform int heldBlockLightValue2;
#endif

#include "/common/math.glsl"
#include "/common/material_ids.glsl"
#include "/common/pass_classes.glsl"

const int passType = PASS_TEXTURED;

#include "/common/transformations.fsh"
#if defined(IS_GBUFFERS_ENTITIES) && defined(YS_SHADOW_MAP_ACTIVE)
#include "/common/entity_texel.glsl"
#endif
#include "/common/getTorchStrength.vsh"
#include "/common/getTorchColor.fsh"
#include "/common/getSkyAndFogColors.fsh"
#include "/common/getLightColor.fsh"
#include "/common/getSubmergedFogColor.glsl"
#include "/common/blindness_fog.glsl"
#include "/common/atmosphere_fog.glsl"
#include "/common/effect_metadata.glsl"
#include "/common/emissive_surface.glsl"
#include "/common/rain_particle_splash.glsl"
#include "/common/late_entity_cloud.glsl"

#ifndef MC_RENDER_STAGE_WORLD_BORDER
   #define MC_RENDER_STAGE_WORLD_BORDER 22
#endif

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

#include "/common/particle_shadow.glsl"
#include "/common/particle_opacity.glsl"

#if ENABLE_WATER_CAUSTICS > 0 && defined(OVERWORLD)
#include "/common/underwater_surface_lighting.glsl"
#endif

#define fragColor0 gl_FragData[0]
#define hotMaskOut gl_FragData[1]
#define infoOut gl_FragData[2]
#include "/common/end_bloom_geometry.glsl"
#if defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11605
#ifndef YS_END_BLOOM_FOREGROUND
#if defined(OVERWORLD) && defined(DISTANT_HORIZONS) && REFLECTIONS > 0
/* RENDERTARGETS: 0,2,7,9,14 */
#define dhWaterOverlayOut gl_FragData[4]
#elif REFLECTIONS > 0
/* RENDERTARGETS: 0,2,7,9 */
#else
/* DRAWBUFFERS:027 */
#endif
#endif
#else
/* DRAWBUFFERS:027 */
#endif
#if REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)
#define waterPayloadInvalidOut gl_FragData[3]
#endif

const int ENTITY_NAME_TAG = 11001;
const int ENTITY_SHADOW = 11002;

vec3 normalizeWorldBorderTint(vec3 tint) {
   float tintMax = max(max(tint.r, tint.g), tint.b);
   return tint / max(tintMax, 0.001);
}

float getWorldBorderTintScore(vec3 tint) {
   float tintMax = max(max(tint.r, tint.g), tint.b);
   float tintMin = min(min(tint.r, tint.g), tint.b);
   float tintSat = (tintMax - tintMin) / max(tintMax, 0.001);
   return step(0.05, tintMax) * max(tintSat - 0.04, 0.0);
}

vec3 pickWorldBorderTint(vec3 attrTint, vec3 vertexTint) {
   float attrScore = getWorldBorderTintScore(attrTint);
   float vertexScore = getWorldBorderTintScore(vertexTint);

   if (attrScore >= vertexScore && attrScore > 0.0) {
      return normalizeWorldBorderTint(attrTint);
   }

   if (vertexScore > 0.0) {
      return normalizeWorldBorderTint(vertexTint);
   }

   return vec3(0.14, 0.40, 1.00);
}

float getColorSaturation(vec3 sampleColor) {
   float colorMax = max(max(sampleColor.r, sampleColor.g), sampleColor.b);
   float colorMin = min(min(sampleColor.r, sampleColor.g), sampleColor.b);
   return (colorMax - colorMin) / max(colorMax, 0.0001);
}

float getNameplateBackgroundMask(vec4 sampledAlbedo, vec4 vertexColor) {
   #ifndef IS_GBUFFERS_ENTITIES
      return 0.0;
   #endif

   if (entityId != ENTITY_NAME_TAG) {
      return 0.0;
   }

   float finalAlpha = sampledAlbedo.a * vertexColor.a;
   float texOpaque = step(0.95, sampledAlbedo.a);
   float texWhite = 1.0 - smoothstep(0.015, 0.060, max(max(abs(sampledAlbedo.r - 1.0), abs(sampledAlbedo.g - 1.0)), abs(sampledAlbedo.b - 1.0)));
   float darkTint = 1.0 - smoothstep(0.020, 0.120, luma(vertexColor.rgb));
   float lowSat = 1.0 - smoothstep(0.050, 0.220, getColorSaturation(vertexColor.rgb));
   float alphaBand = smoothstep(0.10, 0.18, finalAlpha) * (1.0 - smoothstep(0.38, 0.56, finalAlpha));
   return texOpaque * texWhite * darkTint * lowSat * alphaBand;
}

void main() {
   #if REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)
      waterPayloadInvalidOut = vec4(0.0);
   #endif
   #if defined(YS_SHADOW_MAP_ACTIVE) && defined(IS_GBUFFERS_ENTITIES)
      vec3 entityShadowSamplePos = getEntityShadowSamplePosition(texture, texUV, worldPos);
      ShadowPixelContext entityShadowContext = getShadowPixelContext(worldPos, entityShadowSamplePos);
   #elif defined(YS_WORLD_PARTICLE_SHADOWS)
      vec3 particleShadowSamplePos = getParticleShadowSamplePosition(texture, texUV, worldPos);
      ShadowPixelContext particleShadowContext = getShadowPixelContext(worldPos, particleShadowSamplePos);
   #endif
   vec2 sampleUV = texUV;
   vec4 albedo = texture2D(texture, sampleUV);
   vec3 particleSampleColor = albedo.rgb;

   if (entityId == ENTITY_SHADOW) {
      // Exact fallback for Iris versions that expose the vanilla projected
      // shadow as a custom entity, regardless of its selected gbuffer route.
      discard;
   }

   if (albedo.a < 0.1) {
      discard;
   }
   #ifdef YS_PARTICLE_OPACITY_ACTIVE
      float particleOpacity = getParticleOpacity(renderStage, color.a);
      if (particleOpacity <= 0.0) discard;
      albedo.a *= particleOpacity;
   #endif

   if (renderStage == MC_RENDER_STAGE_WORLD_BORDER) {
      vec3 worldBorderTint = pickWorldBorderTint(attrColor.rgb, color.rgb);
      vec3 worldBorderColor = particleSampleColor * worldBorderTint;
      worldBorderColor = mix(worldBorderColor, worldBorderTint, 0.18);

      fragColor0 = vec4(worldBorderColor, albedo.a);
      #ifdef dhWaterOverlayOut
          dhWaterOverlayOut = vec4(0.0, 0.0, 0.0, clamp(albedo.a, 0.0, 1.0));
      #endif
      #ifdef YS_END_BLOOM_FOREGROUND
          endGeometryColor = vec4(worldBorderColor, albedo.a);
      #endif
      #ifdef YS_PER_BUFFER_BLEND
         hotMaskOut = vec4(0.0, 0.0, 0.0, 1.0);
         infoOut = vec4(0.0, 0.0, 0.0, 1.0);
      #else
         hotMaskOut = vec4(0.0);
         infoOut = vec4(0.0);
      #endif
      return;
   }

   float nameplateBackgroundMask = getNameplateBackgroundMask(albedo, color);
   if (nameplateBackgroundMask > 0.5) {
      vec4 nameplateBackground = vec4(albedo.rgb * color.rgb, albedo.a * color.a);
      nameplateBackground.a *= 0.62;
      nameplateBackground.rgb = getLateEntityCloudColor(nameplateBackground.rgb, worldPos);

      fragColor0 = nameplateBackground;
      #ifdef dhWaterOverlayOut
          dhWaterOverlayOut = vec4(0.0, 0.0, 0.0, clamp(nameplateBackground.a, 0.0, 1.0));
      #endif
      #ifdef YS_END_BLOOM_FOREGROUND
          endGeometryColor = nameplateBackground;
      #endif
      #ifdef YS_PER_BUFFER_BLEND
         hotMaskOut = vec4(0.0, 0.0, 0.0, 1.0);
         infoOut = vec4(0.0, 0.0, 0.0, 1.0);
      #else
         hotMaskOut = vec4(0.0);
         infoOut = vec4(0.0);
      #endif
      return;
   }

   // Entity and hand draws may carry authored opacity (notably see-through text,
   // translucent items and invisibility). Keep texture cutout above independent.
   #if defined(IS_GBUFFERS_ENTITIES) || defined(IS_GBUFFERS_HAND)
      float entityOpacity = clamp(color.a, 0.0, 1.0);
      if (entityOpacity <= 0.0) discard;
      albedo.a *= entityOpacity;
   #endif

   vec2 runtimeLightUV = clamp(lightUV, 0.0, 1.0);

   vec4 ambient = vec4(0.0);
   #ifndef OVERWORLD
   ambient = texture2D(lightmap, vec2(AMBIENT_UV.s, runtimeLightUV.t));
   #endif

   vec3 sourceColor = albedo.rgb;
   albedo.rgb *= color.rgb;

   vec3 playerPos = worldPos;
   vec3 viewPos = playerToView(playerPos);
   #ifdef HAND_DYNAMIC_LIGHTING
      float heldLightDistDenom = pow2(getHeldLightDistance(playerPos) + 1.5);
   #endif
   float dayBright = smoothstep(-0.06, 0.10, dot(sunVec, upVec));
   float surfaceShadowVisibility = 1.0;
   #if defined(YS_SHADOW_MAP_ACTIVE) && defined(IS_GBUFFERS_ENTITIES)
      if (entityId != ENTITY_NAME_TAG) {
         float sampledSunStrength;
         getSunLighting(dayBright, entityShadowContext,
                        sampledSunStrength, surfaceShadowVisibility);
      }
   #elif defined(YS_WORLD_PARTICLE_SHADOWS)
      // Shadow only the surface sky/direct term. Block light, emissive source
      // metadata, authored alpha and the later fog/composition stay separate.
      surfaceShadowVisibility = getParticleShadowVisibility(
         renderStage, dayBright, runtimeLightUV, worldPos, particleShadowContext);
   #endif

   float dither = 0.5;
   float ditheredFog = clamp(fogMix, 0.0, 1.0);

   vec3 viewRay = viewPos / max(length(viewPos), 0.0001);
   float VoU = clamp(dot(viewRay, upVec), 0.0, 1.0);
   float VoL = clamp(dot(viewRay, sunVec), 0.0, 1.0);
   float rainAmtFog = getRainAtmosphereAmount(rainStrength, rainFactor);

   vec3 finalFogColor = fogColor;
   if (isEyeInWater != 0) {
      finalFogColor = getSubmergedFogColor(isEyeInWater, fogColor);
   }
   #if defined OVERWORLD
      else {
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

   vec2 lmCoordM = runtimeLightUV;
   float blockLight = runtimeLightUV.s;
   float skyLight = runtimeLightUV.t;
   blockLight = max(blockLight, mix(TORCH_UV_SCALE.x, TORCH_UV_SCALE.y, clamp(lmcoord.x, 0.0, 1.0)));
   blockLight = max(blockLight, clamp(lightUV.s, 0.0, 1.0));
   #ifdef IS_GBUFFERS_ENTITIES
      // Cap fullbright entity/XP-orb block light so s^6 torch response does not
      // clip yellow-green XP orbs and bright mobs to flat white.
      blockLight = min(blockLight, 0.90);
   #endif

   vec3 normalM = normal;
   #if defined(IS_GBUFFERS_ENTITIES) || defined(IS_GBUFFERS_HAND)
      normalM *= inversesqrt(max(dot(normalM, normalM), 1e-20));
      normalM = gl_FrontFacing ? normalM : -normalM;
   #endif
   vec3 shadowMult = vec3(1.0);
   vec3 worldGeoNormal = mat3(gbufferModelViewInverse) * normalM;
   vec3 absoluteWorldPos = worldPos + cameraPosition;
   const float puddleMask = 0.0;

   vec3 albedoUnlit = albedo.rgb;
   #ifdef OVERWORLD
      // Billboard particles use their real lightmap for sky access; entities
      // retain their geometric normal. The environment is applied exactly once.
      ambient.rgb = getSurfaceSkyLighting(normalM, worldGeoNormal,
         playerPos, lmCoordM, surfaceShadowVisibility, 0.0, 0.0);
   #else
      doLighting(albedo, shadowMult, normalM, worldGeoNormal, lmCoordM);
   #endif

   albedo.a = entityId == 11000 ? 0.15 : albedo.a;

   float ambientOcclusion = 1.0;
   torchStrength = getTorchStrength(blockLight);
   vec3 torchContrib = getTorchColor(ambient.rgb, lmCoordM.y, worldGeoNormal);

   #ifdef THE_NETHER
      ambient.rgb = getNetherCavernAmbient(ambient.rgb, runtimeLightUV.x, 1.0, isEyeInWater);
      ambient.rgb = max(ambient.rgb, vec3(0.72, 0.66, 0.62) * clamp(nightVision, 0.0, 1.0));
   #endif
   #ifdef THE_END
      ambient.rgb = getEndAmbient(ambient.rgb);
   #endif
   albedo.rgb *= ambient.rgb;

   albedo.rgb += albedoUnlit * torchContrib;
   albedo.rgb *= ambientOcclusion;
   #ifdef OVERWORLD
      albedo.rgb *= pow2(1.0 - darknessLightFactor);
   #endif
   float emissiveMaterialId = 0.0;
   vec3 emissiveMaterialEffects = vec3(0.0);
   #ifdef IS_GBUFFERS_ENTITIES
      if (entityId == ENTITY_FLAME) {
         emissiveMaterialId = MATERIAL_HOT_WARM_STRONG;
         emissiveMaterialEffects = getMaterialEffectData(emissiveMaterialId);
      }
   #endif
   vec4 emissiveSurface = vec4(0.0);
   if (emissiveMaterialId > 0.5) {
      vec3 emissiveColor = getEmissiveSourceColor(emissiveMaterialId, sourceColor, albedoUnlit);
      emissiveSurface = getEmissiveSurfaceResponse(emissiveMaterialId, emissiveColor,
         albedo.a, emissiveMaterialEffects);
      albedo.rgb = getMaterialSourceRadiance(albedo.rgb, emissiveColor, emissiveSurface, emissiveMaterialId);
   }

   #if ENABLE_WATER_CAUSTICS > 0 && defined(OVERWORLD) && (defined(IS_GBUFFERS_ENTITIES) || defined(IS_GBUFFERS_TEXTURED))
      if (isEyeInWater <= 1) {
         vec3 worldLightDirection = mat3(gbufferModelViewInverse) * sunVec;
         vec3 causticColor = addUnderwaterSurfaceCaustics(
            albedo.rgb,
            albedoUnlit,
            absoluteWorldPos,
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
            - clamp(emissiveMaterialEffects.y, 0.0, 1.0) * 0.92;
         albedo.rgb = mix(albedo.rgb, causticColor, causticReceiver);
      }
   #endif

   #ifdef IS_GBUFFERS_ENTITIES
      // Flame sprites are separate geometry; mob hurt/creeper flash belongs to its skin.
      if (entityId != ENTITY_FLAME) {
         albedo.rgb = mix(albedo.rgb, entityColor.rgb, entityColor.a);
      }
   #endif

   float fogMixFinal = clamp(ditheredFog, 0.0, 1.0);
   fogMixFinal = applyRainFogDensity(fogMixFinal, rainAmtFog, 0.22, 0.76, 0.36);
   fogMixFinal = getStyledFogAmount(fogMixFinal, gl_FragCoord.xy);
   albedo.rgb = applyRainFogDesaturation(albedo.rgb, rainAmtFog, fogMixFinal, 0.26, 0.84, 1.0);
   albedo.rgb = mix(albedo.rgb, finalFogColor, fogMixFinal);
   albedo.rgb = applyBlindnessFog(albedo.rgb, length(viewPos));

   bool isParticleStage = false;
   #if (defined(IS_GBUFFERS_TEXTURED) || defined(IS_GBUFFERS_TEXTURED_LIT)) && !defined(IS_GBUFFERS_ENTITIES) && !defined(IS_GBUFFERS_HAND)
      #if defined(YS_LOADER_HAS_RENDER_STAGE_PARTICLES) || defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11904
         isParticleStage = renderStage == MC_RENDER_STAGE_PARTICLES;
      #else
         isParticleStage = true;
      #endif
   #endif

   if (rainAmtFog > 0.02 && isParticleStage) {
      float lumP = luma(albedo.rgb);
      float waterLike = getWaterSplashLikeParticleMask(particleSampleColor, albedo.a);
      float physicsRainLike = getPhysicsRainLikeParticleMask(particleSampleColor, albedo.a);
      float rainLike = max(waterLike, physicsRainLike);
      if (rainLike > 0.01) {
         float blockL = clamp(blockLight * 1.25, 0.0, 1.0);
         #ifdef HAND_DYNAMIC_LIGHTING
            int heldLight = int(getHeldLightLevel(heldBlockLightValue, heldBlockLightValue2));
            if (heldLight > 0) {
               float heldMaskWorld = min(1.0, float(heldLight) / heldLightDistDenom);
               vec2 heldScreenUV = gl_FragCoord.xy / vec2(viewWidth, viewHeight);
               vec4 heldClipPos = vec4((heldScreenUV) * 2.0 - 1.0, gl_FragCoord.z * 2.0 - 1.0, 1.0);
               vec4 heldViewPos = gbufferProjectionInverse * heldClipPos;
               float heldDistView = length(heldViewPos.xyz / max(heldViewPos.w, 0.0001));
               #ifdef IS_IRIS
                  if (!firstPersonCamera) {
                     vec3 heldPlayerPos = viewToPlayer(heldViewPos.xyz / max(heldViewPos.w, 0.0001));
                     heldDistView = getHeldLightDistance(heldPlayerPos);
                  }
               #endif
               float heldMaskView = min(1.0, float(heldLight) / pow2(heldDistView + 1.5));

               float heldMask = max(heldMaskWorld, heldMaskView);
               float heldFloor = getHeldLightRainFloor(float(heldLight));
               blockL = max(blockL, max(heldMask * 2.4, heldFloor));
            }
         #endif
         float lightInfluence = max(lumP, blockL);
         float shade = smoothstep(0.06, 0.88, lightInfluence);
         shade = shade * shade * (3.0 - 2.0 * shade);
         vec3 splashColor = getRainSplashParticleColor(shade);
         albedo.rgb = mix(albedo.rgb, mix(splashColor, finalFogColor, fogMixFinal), rainLike);

         if (waterLike > 0.01) {
            float splashCoverage = getVanillaRainSplashCoverage(shade);
            if (bayer4(gl_FragCoord.xy) > splashCoverage) {
               discard;
            }
         }

         if (physicsRainLike > 0.01) {
            float splashOpacity = WEATHER_OPACITY;
            albedo.a *= mix(1.0, splashOpacity, physicsRainLike);
         }
      }
   }

   float hotMaskHaze = 0.0;
   float hotMaskGlow = 0.0;
   vec2 surfaceEffects = emissiveSurface.xy;
   hotMaskHaze = surfaceEffects.x;
   hotMaskGlow = surfaceEffects.y;

   // New particle implementations (including 1.21.5 fireflies) may not use
   // an RGB convention. Fullbright is identified by its render stage and
   // packed block-light coordinate instead.
   float particleEmission = getFullbrightParticleEmission(
      renderStage, lmcoord, albedoUnlit);
   #if defined(IS_GBUFFERS_TEXTURED) || defined(IS_GBUFFERS_TEXTURED_LIT)
      float particleAlpha = clamp(albedo.a, 0.0, 1.0);
      hotMaskHaze *= particleAlpha;
      hotMaskGlow = max(hotMaskGlow * particleAlpha, particleEmission * particleAlpha);
   #else
      hotMaskGlow = max(hotMaskGlow, particleEmission * step(0.1, albedo.a));
   #endif

   float foregroundMarker = 0.0;
   if (isParticleStage) hotMaskGlow *= 1.0 - fogMixFinal;
   #if defined(IS_GBUFFERS_ENTITIES) || defined(IS_GBUFFERS_TEXTURED) || defined(IS_GBUFFERS_TEXTURED_LIT)
      foregroundMarker = 1.0;
   #endif
   float handMarker = 0.0;
   #ifdef IS_GBUFFERS_HAND
      handMarker = 1.0;
   #endif
   float effectMaskData = encodeEffectMetadata(puddleMask, foregroundMarker, handMarker);

   albedo.rgb = getLateEntityCloudColor(albedo.rgb, worldPos);
   fragColor0 = albedo;
   #ifdef dhWaterOverlayOut
       dhWaterOverlayOut = vec4(0.0, 0.0, 0.0, clamp(albedo.a, 0.0, 1.0));
   #endif
   #ifdef YS_END_BLOOM_FOREGROUND
       endGeometryColor = albedo;
   #endif
   #ifdef YS_PER_BUFFER_BLEND
      hotMaskOut = vec4(hotMaskHaze, hotMaskGlow, 0.0, effectMaskData);
      infoOut = vec4(0.0);
   #else
      // Without per-buffer blend, SRC_ALPHA blending multiplies colortex2.a by
      // itself (0.82^2 = 0.6724 < 0.75 -> spoofed puddle!). Keep alpha 0 or 1,
      // and wipe colortex7 with alpha 1.0 only for the hand so blended particles
      // do not punch holes in water reflections while opaque entities overwrite.
      hotMaskOut = vec4(hotMaskHaze, hotMaskGlow, 0.0, handMarker > 0.5 ? 1.0 : 0.0);
      infoOut = vec4(0.0, 0.0, 0.0, handMarker > 0.5 ? 1.0 : 0.0);
   #endif
}
