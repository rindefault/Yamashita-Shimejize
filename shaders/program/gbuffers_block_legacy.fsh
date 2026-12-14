#define gbuffers_block_legacy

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
uniform int isEyeInWater;
uniform int blockEntityId;
uniform sampler2D texture;
uniform vec3 fogColor;
uniform vec3 skyColor;

#ifdef IS_IRIS
uniform sampler2D endskytex;
#else
uniform sampler2D gaux2;
uniform sampler2D gaux3;
#endif
#if defined(IS_IRIS) && MC_VERSION < 260100
uniform sampler2D endportaltex;
#endif

float torchStrength;

varying vec3 upVec;
varying vec3 sunVec;
varying vec3 eastVec;
varying vec2 lmcoord;
varying vec3 normal;
varying float fogMix;
varying vec2 lightUV;
varying vec2 texUV;
varying vec3 worldPos;
varying vec4 color;
varying vec4 portalProj0;

#ifdef HAND_DYNAMIC_LIGHTING
uniform int heldBlockLightValue;
uniform int heldBlockLightValue2;
#endif

#include "/common/math.glsl"
#include "/common/pass_classes.glsl"
const int passType = PASS_TEXTURED;
#include "/common/transformations.fsh"
#include "/common/getTorchStrength.vsh"
#include "/common/getTorchColor.fsh"
#include "/common/getSkyAndFogColors.fsh"
#include "/common/getLightColor.fsh"
#include "/common/getSubmergedFogColor.glsl"
#include "/common/blindness_fog.glsl"
#include "/common/atmosphere_fog.glsl"
#include "/common/emissive_surface.glsl"
#include "/common/scene_fog_metadata.glsl"

#ifdef YS_SHADOW_MAP_ACTIVE
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;
uniform sampler2D shadowtex1;
#endif

#ifdef YS_DIRECTIONAL_LIGHT_ACTIVE
varying vec3 sunColor;
varying float diffuse;

#include "/common/getSunStrength.fsh"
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

const int BLOCK_ENTITY_END_PORTAL = 60025;
const mat4 END_PORTAL_SCALE_TRANSLATE = mat4(
   0.5, 0.0, 0.0, 0.25,
   0.0, 0.5, 0.0, 0.25,
   0.0, 0.0, 1.0, 0.0,
   0.0, 0.0, 0.0, 1.0
);

vec3 getEndPortalLayerColor(int idx) {
   if (idx == 0) return vec3(0.022087, 0.098399, 0.110818);
   if (idx == 1) return vec3(0.011892, 0.095924, 0.089485);
   if (idx == 2) return vec3(0.027636, 0.101689, 0.100326);
   if (idx == 3) return vec3(0.046564, 0.109883, 0.114838);
   if (idx == 4) return vec3(0.064901, 0.117696, 0.097189);
   if (idx == 5) return vec3(0.063761, 0.086895, 0.123646);
   if (idx == 6) return vec3(0.084817, 0.111994, 0.166380);
   if (idx == 7) return vec3(0.097489, 0.154120, 0.091064);
   if (idx == 8) return vec3(0.106152, 0.131144, 0.195191);
   if (idx == 9) return vec3(0.097721, 0.110188, 0.187229);
   if (idx == 10) return vec3(0.133516, 0.138278, 0.148582);
   if (idx == 11) return vec3(0.070006, 0.243332, 0.235792);
   if (idx == 12) return vec3(0.196766, 0.142899, 0.214696);
   if (idx == 13) return vec3(0.047281, 0.315338, 0.321970);
   if (idx == 14) return vec3(0.204675, 0.390010, 0.302066);
   return vec3(0.080955, 0.314821, 0.661491);
}

vec4 getEndPortalLayerProj(vec4 projCoord, float layer) {
   float portalTime = frameTimeCounter * END_STARS_SPEED * 0.011;
   float angle = radians((layer * layer * 4321.0 + layer * 9.0) * 2.0);
   float layerScale = (4.5 - layer / 4.0) * 2.0;
   float rotCos = cos(angle);
   float rotSin = sin(angle);

   mat4 scaleRotate = mat4(
      layerScale * rotCos, -layerScale * rotSin, 0.0, 0.0,
      layerScale * rotSin,  layerScale * rotCos, 0.0, 0.0,
      0.0, 0.0, 1.0, 0.0,
      0.0, 0.0, 0.0, 1.0
   );

   mat4 translate = mat4(
      1.0, 0.0, 0.0, 17.0 / layer,
      0.0, 1.0, 0.0, (2.0 + layer / 1.5) * (portalTime * 1.5),
      0.0, 0.0, 1.0, 0.0,
      0.0, 0.0, 0.0, 1.0
   );

   return projCoord * scaleRotate * translate * END_PORTAL_SCALE_TRANSLATE;
}

vec3 sampleEndSkyTexture(vec4 projCoord) {
   return texture2DProj(endskytex, projCoord).rgb;
}

vec3 sampleEndPortalTexture(vec4 projCoord) {
   #if defined(IS_IRIS) && MC_VERSION >= 260100
   return texture2DProj(texture, projCoord).rgb;
   #else
   return texture2DProj(endportaltex, projCoord).rgb;
   #endif
}

vec3 getEndPortalSourceColor() {
   vec3 portalColor = sampleEndSkyTexture(portalProj0) * getEndPortalLayerColor(0);

   for (int i = 0; i < 16; ++i) {
      float layer = float(i + 1);
      vec4 layerProj = getEndPortalLayerProj(portalProj0, layer);
      vec3 layerColor = sampleEndPortalTexture(layerProj) * getEndPortalLayerColor(i);
      portalColor += layerColor;
   }

   portalColor = clamp(portalColor * 1.15, 0.0, 1.0);
   return portalColor;
}

void main() {
   #if REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)
      waterPayloadInvalidOut = vec4(0.0);
   #endif
   #ifdef YS_SHADOW_MAP_ACTIVE
      // Chests and other block models may rotate independently of world axes.
      // Their receiver uses the real position, not the terrain atlas grid.
      ShadowPixelContext blockShadowContext = getShadowPixelContext(worldPos, worldPos);
   #endif
   vec2 sampleUV = texUV;
   vec4 albedo = texture2D(texture, sampleUV);

   vec3 playerPos = worldPos;
   vec3 viewPos = playerToView(playerPos);
   float dayBright = smoothstep(-0.06, 0.10, dot(sunVec, upVec));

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
         finalFogColor = getSky(VoU, VoL, 0.5);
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

   float fogMixFinal = getStyledFogAmount(fogMix, gl_FragCoord.xy);

   if (blockEntityId == BLOCK_ENTITY_END_PORTAL) {
      vec3 portalSourceColor = getEndPortalSourceColor();
      vec3 portalColor = mix(portalSourceColor, finalFogColor, fogMixFinal);
      portalColor = applyBlindnessFog(portalColor, length(viewPos));
      // Strength follows sightline transmission; hue travels separately.
      float portalGlow = clamp(luma(portalSourceColor) * 0.12 + 0.02, 0.0, 1.0)
         * (1.0 - fogMixFinal) * (1.0 - getBlindnessFogFactor(length(viewPos)));

      fragColor0 = vec4(portalColor, 1.0);
      #ifdef dhWaterOverlayOut
          dhWaterOverlayOut = vec4(0.0, 0.0, 0.0, 1.0);
      #endif
      #ifdef YS_END_BLOOM_FOREGROUND
          endGeometryColor = vec4(portalColor, 1.0);
      #endif
      #ifdef YS_PER_BUFFER_BLEND
         hotMaskOut = vec4(0.0, portalGlow, 0.0, 0.82);
      #else
         hotMaskOut = vec4(0.0, portalGlow, 0.0, 0.0);
      #endif
      infoOut = encodeEndPortalHue(portalSourceColor);
      return;
   }

   if (albedo.a < 0.1) {
      discard;
   }
   #ifdef IS_GBUFFERS_BLOCK_TRANSLUCENT
      float blockOpacity = clamp(color.a, 0.0, 1.0);
      if (blockOpacity <= 0.0) discard;
      albedo.a *= blockOpacity;
   #endif

   vec2 runtimeLightUV = clamp(lightUV, 0.0, 1.0);
   vec4 ambient = vec4(0.0);
   #ifndef OVERWORLD
   ambient = texture2D(lightmap, vec2(AMBIENT_UV.s, runtimeLightUV.t));
   #endif

   vec3 sourceColor = albedo.rgb;
   vec3 emissiveColor = getEmissiveSourceColor(float(blockEntityId), sourceColor, sourceColor * color.rgb);
   vec4 emissiveSurface = getEmissiveSurfaceResponse(float(blockEntityId),
      emissiveColor, albedo.a, getMaterialEffectData(float(blockEntityId)));
   albedo.rgb *= color.rgb;

   vec3 normalM = normal * inversesqrt(max(dot(normal, normal), 1e-20));
   normalM = gl_FrontFacing ? normalM : -normalM;
   vec3 worldGeoNormal = mat3(gbufferModelViewInverse) * normalM;
   vec3 shadowMult = vec3(1.0);
   vec3 albedoUnlit = albedo.rgb;
   float surfaceShadowVisibility = 1.0;
   #ifdef YS_SHADOW_MAP_ACTIVE
      float sampledSunStrength;
      getSunLighting(dayBright, blockShadowContext,
                     sampledSunStrength, surfaceShadowVisibility);
   #endif
   #ifdef OVERWORLD
      ambient.rgb = getSurfaceSkyLighting(normalM, worldGeoNormal, playerPos,
         runtimeLightUV, surfaceShadowVisibility, 0.0, 0.0);
   #else
      doLighting(albedo, shadowMult, normalM, worldGeoNormal, runtimeLightUV);
   #endif

   torchStrength = getTorchStrength(runtimeLightUV.x);
   vec3 torchContrib = getTorchColor(ambient.rgb, runtimeLightUV.y, worldGeoNormal);

   #if defined(THE_NETHER)
      ambient.rgb = getNetherCavernAmbient(ambient.rgb, runtimeLightUV.x, 1.0, isEyeInWater);
      ambient.rgb = max(ambient.rgb, vec3(0.72, 0.66, 0.62) * clamp(nightVision, 0.0, 1.0));
   #endif
   #ifdef THE_END
      ambient.rgb = getEndAmbient(ambient.rgb);
   #endif
   albedo.rgb *= ambient.rgb;
   albedo.rgb += albedoUnlit * torchContrib;
   #ifdef OVERWORLD
      albedo.rgb *= pow2(1.0 - darknessLightFactor);
   #endif
   albedo.rgb = getMaterialSourceRadiance(albedo.rgb, emissiveColor, emissiveSurface, float(blockEntityId));
   albedo.rgb = mix(albedo.rgb, finalFogColor, fogMixFinal);
   albedo.rgb = applyBlindnessFog(albedo.rgb, length(viewPos));

   fragColor0 = albedo;
   #ifdef dhWaterOverlayOut
       dhWaterOverlayOut = vec4(0.0, 0.0, 0.0, clamp(albedo.a, 0.0, 1.0));
   #endif
   #ifdef YS_END_BLOOM_FOREGROUND
       endGeometryColor = albedo;
   #endif
   #ifdef YS_PER_BUFFER_BLEND
      hotMaskOut = vec4(emissiveSurface.xy, 0.0, 0.82);
      infoOut = vec4(0.0);
   #else
      hotMaskOut = vec4(emissiveSurface.xy, 0.0, 0.0);
      infoOut = vec4(0.0);
   #endif
}
