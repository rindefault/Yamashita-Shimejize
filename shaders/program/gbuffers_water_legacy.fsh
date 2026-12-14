#define gbuffers_water_legacy

#include "/shader.h"
#define YS_CUSTOM_TEXTURES_GBUFFERS
#include "/common/custom_textures.glsl"

uniform vec3 cameraPosition;
uniform vec3 fogColor;
uniform sampler2D texture;
uniform sampler2D lightmap;
uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjectionInverse;

uniform float timeAngle;
uniform float frameTimeCounter;
uniform float rainStrength;
uniform float rainFactor;
uniform float darknessLightFactor;
uniform float screenBrightness;
uniform float viewHeight;
uniform float viewWidth;
uniform vec3 skyColor;
uniform int isEyeInWater;

#if defined(OVERWORLD) || (defined(THE_NETHER) && defined(ENABLE_FOG))
uniform float far;
#endif
#if defined(THE_NETHER) && defined(ENABLE_FOG)
uniform float fogEnd;
#endif
#if defined(OVERWORLD) && CLOUD_STYLE == 2
uniform float fogEnd;
// Cloud shadows normally declare this sampler in getLightColor. Visible
// foreground clouds also need it when their ground shadows are disabled.
#if CLOUD_SHADOWS <= 0
   #ifdef IS_IRIS
      uniform sampler2D cloudstex;
   #else
      uniform sampler2D gaux1;
   #endif
#endif
#endif

varying vec2 texUV;
varying vec4 waterSpriteBounds;
varying vec2 lightUV;
varying vec3 worldPos;
varying vec3 viewPos;
varying vec4 color;
varying vec4 normal;
varying vec3 shadingNormal;
varying float fogMix;
varying float isWater;
varying float isNetherPortal;
varying float torchStrength;
varying vec3 upVec;
varying vec3 sunVec;

#ifdef HAND_DYNAMIC_LIGHTING
uniform int heldBlockLightValue;
uniform int heldBlockLightValue2;
#endif

uniform mat4 gbufferProjection;
#include "/common/math.glsl"
#include "/common/transformations.fsh"
#include "/common/pass_classes.glsl"
const int passType = PASS_TERRAIN;
#include "/common/getSkyAndFogColors.fsh"
#include "/common/getLightColor.fsh"
#include "/common/getTorchColor.fsh"
#include "/common/getTorchStrength.vsh"
#include "/common/getSubmergedFogColor.glsl"
#include "/common/blindness_fog.glsl"
#include "/common/nether_portal.glsl"
#include "/common/atmosphere_fog.glsl"
#include "/common/scene_fog_metadata.glsl"
#if REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)
#include "/common/water_glass_layer.glsl"
#endif
#include "/common/emissive_materials.glsl"
#include "/common/effect_metadata.glsl"
#include "/common/cloud_metadata.glsl"
#include "/common/pixel_specular.glsl"
#ifdef OVERWORLD
#include "/common/water_material.glsl"
#include "/common/water_atlas_relief.glsl"
#endif
#if defined(YS_WORLD0_WATER) && defined(DISTANT_HORIZONS)
#define YS_SHARED_WATER_MATERIAL
#endif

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

#if defined(OVERWORLD) && CLOUD_STYLE == 2
#include "/common/cloud_translucent.glsl"
#endif

#define fragColor0 gl_FragData[0]
#define fragColor1 gl_FragData[1]
#if defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11605
#if REFLECTIONS == 0
#ifdef YS_END_BLOOM_FOREGROUND_ONLY
/* RENDERTARGETS: 0,2,7,3,8 */
#define fragColor3 gl_FragData[2]
#define waterCloudOut gl_FragData[3]
#define endBloomForeground gl_FragData[4]
#else
/* RENDERTARGETS: 0,2,7,3 */
#define fragColor3 gl_FragData[2]
#define waterCloudOut gl_FragData[3]
#endif
#else
#define fragColor2 gl_FragData[2]
#define fragColor3 gl_FragData[3]
#ifdef YS_END_BLOOM_FOREGROUND
/* RENDERTARGETS: 0,2,6,7,8,9,3,1 */
#define endBloomForeground gl_FragData[7]
#elif defined(OVERWORLD) && defined(DISTANT_HORIZONS) && REFLECTIONS > 0
/* RENDERTARGETS: 0,2,6,7,8,9,3,14 */
#define dhWaterOverlayOut gl_FragData[7]
#else
/* RENDERTARGETS: 0,2,6,7,8,9,3 */
#endif
#define waterForegroundOut gl_FragData[4]
#define waterPayloadOut gl_FragData[5]
#define waterCloudOut gl_FragData[6]
#endif
#else
/* DRAWBUFFERS:02673 */
#define fragColor2 gl_FragData[2]
#define fragColor3 gl_FragData[3]
#define waterCloudOut gl_FragData[4]
#endif

void main() {
   float frontCloudCoverage = 0.0;
   vec2 pixelationOffset = computeTexelOffset(texture, texUV);
   vec3 texelPlayerPos = snapToTexel(worldPos, pixelationOffset);
   #if LIGHT_PIXEL_DENSITY > 0
      vec2 lightOffset = computeTexelOffset(texture, texUV, float(LIGHT_PIXEL_DENSITY) / 16.0);
      vec3 lightPlayerPos = snapToTexel(worldPos, lightOffset);
   #else
      vec2 lightOffset = vec2(0.0);
      vec3 lightPlayerPos = worldPos;
   #endif
   vec3 texelViewPos = playerToView(texelPlayerPos);
	vec4 albedo = texture2D(texture, texUV);
	#ifdef OVERWORLD
	vec2 waterPosDxXZ = dFdx(worldPos.xz);
	vec2 waterPosDyXZ = dFdy(worldPos.xz);
	vec2 waterUvDx = dFdx(texUV);
	vec2 waterUvDy = dFdy(texUV);
	vec2 facetSpan = fwidth(worldPos.xz) * 16.0;
	float waterSpan = max(facetSpan.x, facetSpan.y);
	vec2 worldWaterGrain = getWaterSurfaceGrainLuma(texelPlayerPos, cameraPosition, waterSpan);
	float rawWaterAtlasLuma = luma(albedo.rgb);
	#if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300
	if (isWater > 0.5) {
		// Pre-1.13 water_still.png is deeply saturated cobalt blue rather than neutral grey * biome tint.
		// Softly balance its channels toward natural 1.13+ water and keep glint crest luma calibrated.
		vec3 legacyWaterTint = vec3(0.24, 0.44, 0.78);
		float grainScale = clamp(rawWaterAtlasLuma / 0.34, 0.75, 1.30);
		albedo.rgb = mix(albedo.rgb, legacyWaterTint * (WATER_MEAN_LUMA * grainScale), 0.72);
		albedo.a = min(albedo.a, WATER_MEAN_ALPHA);
		rawWaterAtlasLuma = clamp(rawWaterAtlasLuma * (WATER_MEAN_LUMA / 0.34), 0.50, 0.96);
	}
	#endif
	#endif
	#ifdef YS_SHARED_WATER_MATERIAL
	vec3 sharedWaterAlbedo = mix(albedo.rgb, vec3(worldWaterGrain.x),
		smoothstep(0.75, 2.0, waterSpan)) * color.rgb;
	#endif
	#ifdef THE_NETHER
		vec3 portalTexel = albedo.rgb;
	#endif
	vec2 runtimeLightUV = clamp(snapToTexel(lightUV, lightOffset), 0.0, 1.0);
	vec4 ambient = vec4(0.0);
	#ifndef OVERWORLD
	ambient = texture2D(lightmap, vec2(AMBIENT_UV.s, runtimeLightUV.t));
	#endif

	float isPortal = isNetherPortal;
	float waterSurfaceMask = clamp(isWater, 0.0, 1.0);
	vec3 geometricWorldNormal = safeNormalize(mat3(gbufferModelViewInverse) * shadingNormal, vec3(0.0, 1.0, 0.0));
	#ifdef OVERWORLD
	float waterAtlasWeight = 0.0;
	vec2 waterAtlasSlope = vec2(0.0);
	float waterGlintLuma = worldWaterGrain.x;
	if (isEyeInWater == 0 && isWater > 0.5 && geometricWorldNormal.y > 0.5) {
		float waterHorizDist = length(texelPlayerPos.xz);
		waterAtlasWeight = (1.0 - smoothstep(0.55, 1.45, waterSpan))
			* (1.0 - smoothstep(far * 0.45, far * 0.72, waterHorizDist));
		if (waterAtlasWeight > 0.001) {
			waterAtlasSlope = getWaterAtlasGlintSlope(texture, texUV, waterSpriteBounds,
				waterPosDxXZ, waterPosDyXZ, waterUvDx, waterUvDy);
		}
		waterGlintLuma = mix(worldWaterGrain.x, rawWaterAtlasLuma, waterAtlasWeight);
	}
	#endif
	#ifdef YS_SHARED_WATER_MATERIAL
	bool sharedWater = isEyeInWater == 0 && isWater > 0.5 && geometricWorldNormal.y > 0.5;
	#endif
	float waterDetail = getWaterDetailVisibility(
		worldPos + cameraPosition, geometricWorldNormal);
	vec3 materialWorldNormal = safeNormalize(geometricWorldNormal, vec3(0.0, 1.0, 0.0));
	vec3 materialViewNormal = safeNormalize(mat3(gbufferModelView) * materialWorldNormal, vec3(0.0, 0.0, 1.0));
	vec4 encodedSurfaceNormal = vec4(materialWorldNormal * 0.5 + 0.5, 1.0);

	#ifdef THE_NETHER
	// The portal mask and its radiance share the same unshaded atlas texel.
	if (isPortal < 0.5)
	#endif
		albedo.rgb *= color.rgb;
	vec3 albedoUnlit = albedo.rgb;
	vec2 translucentEffects = getMaterialSurfaceEffects(
		albedoUnlit, albedo.a, 0.0, isPortal, EMISSIVE_FAMILY_PURPLE);

	vec3 ambientRgb = ambient.rgb;
	vec3 directSpecular = vec3(0.0);
	float dayBright = smoothstep(-0.06, 0.10, dot(sunVec, upVec));
	float surfaceShadowVisibility = 1.0;
	#ifdef YS_SHADOW_MAP_ACTIVE
		#if SHADOW_PIXEL > 0
      vec3 shadowSamplePos = snapToTexel(worldPos,
         computeTexelOffset(texture, texUV, float(SHADOW_PIXEL) / 16.0));
      ShadowPixelContext shadowPixelContext = getShadowPixelContext(worldPos, shadowSamplePos);
      #else
      ShadowPixelContext shadowPixelContext = getShadowPixelContext(worldPos);
      #endif
	#endif

	#ifdef YS_DIRECTIONAL_LIGHT_ACTIVE
		float sunStrength;
		#ifdef YS_SHADOW_MAP_ACTIVE
			getSunLighting(dayBright, shadowPixelContext,
			               sunStrength, surfaceShadowVisibility);
		#else
			getSunLighting(dayBright, sunStrength, surfaceShadowVisibility);
		#endif
	#endif

	#ifdef YS_SHARED_WATER_MATERIAL
	if (!sharedWater)
	#endif
	{
	#ifdef OVERWORLD
	   vec3 surfaceIllumination = getSurfaceSkyLighting(
	      materialViewNormal, materialWorldNormal, texelPlayerPos, runtimeLightUV,
	      surfaceShadowVisibility, 0.0, 0.0);
	   albedo.rgb = albedoUnlit * mix(surfaceIllumination, vec3(1.0), isPortal);
	   ambientRgb = surfaceIllumination;
	#else
	   vec3 shadowMult = vec3(1.0);
	   vec4 dimensionLighting = vec4(albedoUnlit, albedo.a);
	   doLighting(dimensionLighting, shadowMult, materialViewNormal,
	              materialWorldNormal, runtimeLightUV);
	   #ifdef THE_NETHER
	      ambientRgb = getNetherCavernAmbient(ambientRgb, runtimeLightUV.x, 1.0, isEyeInWater);
	      ambientRgb = max(ambientRgb, vec3(0.72, 0.66, 0.62) * clamp(nightVision, 0.0, 1.0));
	   #endif
	   #ifdef THE_END
	      ambientRgb = getEndAmbient(ambientRgb);
	   #endif
	   albedo.rgb = mix(dimensionLighting.rgb * ambientRgb, albedoUnlit, isPortal);
	#endif

	#ifdef YS_DIRECTIONAL_LIGHT_ACTIVE

		#if ENABLE_SPECULAR > 0
			#ifdef OVERWORLD
				if (waterSurfaceMask > 0.5 && geometricWorldNormal.y > 0.5 && isEyeInWater == 0) {
					vec3 specularColor = getSpecularLightColor(sunColor, lightColor);
					directSpecular = getWaterDirectGlint(runtimeLightUV.y, surfaceShadowVisibility,
						texelPlayerPos, materialWorldNormal, waterSpan, waterGlintLuma,
						waterAtlasSlope, waterAtlasWeight, sunVec, upVec, specularColor);
				}
			#else
				float rainSpecularTransmission = 1.0 - rainStrength * 0.58;
				float waterDirectVisibility = dayBright
					* surfaceShadowVisibility
					* smoothstep(0.45, 0.90, runtimeLightUV.y)
					* rainSpecularTransmission;
				float maximumContribution = waterDirectVisibility
				                          * WATER_SPECULAR_STRENGTH * waterSurfaceMask;
				if (maximumContribution > 0.001) {
					float specularTerm = getPixelWaterSpecularTerm(
						materialViewNormal, sunVec, -texelViewPos,
						getPixelWaterRoughness(waterDetail), 0.020);
					vec3 specularColor = getSpecularLightColor(sunColor, lightColor);
					directSpecular = specularColor * specularTerm * maximumContribution;
				}
			#endif
		#endif
	#endif

	vec3 torchContrib = getTorchColorAt(ambientRgb, getTorchStrength(runtimeLightUV.x), lightPlayerPos,
	   runtimeLightUV.y, geometricWorldNormal);
	albedo.rgb += albedoUnlit * torchContrib * (1.0 - isPortal);
	albedo.rgb += directSpecular;
	#ifdef OVERWORLD
	   albedo.rgb *= pow2(1.0 - darknessLightFactor);
	#endif
	}


	vec3 effectiveFog;
	#ifdef THE_NETHER
		if (isPortal > 0.5) {
			portalTexel = getNetherPortalSourceRadiance(portalTexel);
			albedo.rgb = portalTexel;
		}
	#else
		if (isPortal > 0.5) albedo.rgb = getNetherPortalSourceRadiance(albedo.rgb);
	#endif
	// Keep main single-exit: Iris appends its final-alpha test after this body.
	float appliedTranslucentFog = 0.0;
	if (isEyeInWater <= 0) {
		float waterFogMix;
		#if defined(THE_NETHER)
			effectiveFog = getNetherAirFogColor(fogColor);
			waterFogMix = clamp(fogMix, 0.0, 1.0);
		#elif defined(THE_END)
			effectiveFog = fogColor;
			waterFogMix = clamp(fogMix, 0.0, 1.0);
		#else
		float dither = 0.46875;
		vec3 viewRay = safeNormalize(viewPos, vec3(0.0, 0.0, -1.0));
		float VoU = clamp(dot(viewRay, upVec), 0.0, 1.0);
		float VoL = clamp(dot(viewRay, sunVec), 0.0, 1.0);
		float rainAmtFog = getRainAtmosphereAmount(rainStrength, rainFactor);
		effectiveFog = getSky(VoU, VoL, dither);

		waterFogMix = getStyledFogAmount(applyRainFogDensity(fogMix, rainAmtFog, 0.22, 0.76, 0.36), gl_FragCoord.xy);
		#endif
		float edgeOpacity = smoothstep(0.58, 1.0, waterFogMix);
		#ifdef YS_SHARED_WATER_MATERIAL
		if (sharedWater) {
			float waterBaseAlpha = mix(albedo.a, WATER_MEAN_ALPHA, smoothstep(0.75, 2.0, waterSpan));
			float waterPlacedBlock = getTorchStrength(runtimeLightUV.x);
			float waterBlockStrength = waterPlacedBlock;
			#ifdef HAND_DYNAMIC_LIGHTING
				float heldWaterLight = getHeldLightLevel(heldBlockLightValue, heldBlockLightValue2);
				if (heldWaterLight > 0.0) {
					waterBlockStrength = max(waterBlockStrength,
						getHeldBlockLightStrength(heldWaterLight, getHeldLightDistance(lightPlayerPos)));
				}
			#endif
			float waterCloudTransmission = 1.0;
			#if CLOUD_STYLE == 2 && CLOUD_SHADOWS > 0
				float cloudShadowBlend = smoothstep(0.015, 0.10, clamp(dot(sunVec, upVec), 0.0, 1.0));
				if (CLOUD_SHADOW_STRENGTH > 0.0 && cloudShadowBlend > 0.0 && runtimeLightUV.y > 0.04) {
					vec3 cloudWorldPos = texelPlayerPos + cameraPosition;
					vec3 worldLight = mat3(gbufferModelViewInverse) * sunVec;
					waterCloudTransmission = mix(1.0, getCloudSunTransmission(cloudWorldPos, worldLight), cloudShadowBlend);
				}
			#endif
			albedo = getWaterMaterial(vec4(sharedWaterAlbedo, waterBaseAlpha), runtimeLightUV,
				surfaceShadowVisibility, waterBlockStrength, waterPlacedBlock,
				texelPlayerPos, materialWorldNormal, waterSpan, waterGlintLuma,
				waterAtlasSlope, waterAtlasWeight, sunVec, upVec,
				waterCloudTransmission, waterFogMix, true);
		} else
		#endif
		// Ordinary glass keeps its authored transmission even beyond the fog end.
		if (waterSurfaceMask > 0.5 || isPortal > 0.5)
			albedo.a = mix(albedo.a, 1.0, edgeOpacity);
		float fogMixForSurface = waterFogMix;
		appliedTranslucentFog = fogMixForSurface;
		albedo.rgb = mix(albedo.rgb, effectiveFog, fogMixForSurface);

		if (isPortal > 0.5) {
			#ifdef THE_NETHER
			#ifdef ENABLE_FOG
			#if defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11300
			float netherPortalRange = fogEnd * NETHER_FOG;
			#else
			float netherPortalRange = min(max(far, 16.0), 192.0) * 0.5 * NETHER_FOG;
			#endif
			float airGlow = getNetherPortalAirGlow(portalTexel, length(viewPos), fogMixForSurface,
			    netherPortalRange, getAtmosphereTerrainRange(far));
			albedo.rgb += portalTexel * airGlow;
			translucentEffects.y *= 1.0 - fogMixForSurface + airGlow;
			#endif
			#else
			translucentEffects.y *= 1.0 - fogMixForSurface;
			#endif
			albedo.a = max(albedo.a, 0.78);
		}
		float blindFog = getBlindnessFogFactor(length(viewPos));
		albedo.rgb *= 1.0 - blindFog;
		if (isPortal > 0.5) translucentEffects.y *= 1.0 - blindFog;

		#if defined(OVERWORLD) && CLOUD_STYLE == 2
			albedo.rgb = getCloudTranslucentColor(albedo.rgb, worldPos, frontCloudCoverage);
			if (isPortal > 0.5) translucentEffects.y *= 1.0 - frontCloudCoverage;
		#endif

		fragColor0 = albedo;
		fragColor1 = encodeTranslucentEffectData(translucentEffects, albedo.a, waterSurfaceMask, isPortal);
		#if REFLECTIONS > 0
			fragColor2 = encodedSurfaceNormal;
		#elif !defined(YS_EXTENDED_MRT)
			fragColor2 = vec4(0.0);
		#endif
		// Preserve this exact (interpolated/styled) water fog for the late SSR pass.
		fragColor3 = encodeTranslucentSurfaceInfo(
			waterSurfaceMask, isPortal, albedo.a, runtimeLightUV.y, fogMixForSurface);
		#if REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)
			encodeWaterGlassLayer(albedo, waterSurfaceMask, isPortal,
				materialWorldNormal, -viewPos.z, fogMixForSurface,
				waterForegroundOut, waterPayloadOut);
		#endif
	} else {
		effectiveFog = getSubmergedFogColor(isEyeInWater, fogColor);
		float fogMixFinal = getStyledFogAmount(fogMix, gl_FragCoord.xy);
		appliedTranslucentFog = fogMixFinal;
		albedo.rgb = mix(albedo.rgb, effectiveFog, fogMixFinal);
		float blindFogSub = getBlindnessFogFactor(length(viewPos));
		albedo.rgb *= 1.0 - blindFogSub;
		if (isPortal > 0.5) {
			translucentEffects.y *= (1.0 - fogMixFinal) * (1.0 - blindFogSub);
			albedo.a = max(albedo.a, 0.78);
		}

		#if defined(OVERWORLD) && CLOUD_STYLE == 2
			albedo.rgb = getCloudTranslucentColor(albedo.rgb, worldPos, frontCloudCoverage);
			if (isPortal > 0.5) translucentEffects.y *= 1.0 - frontCloudCoverage;
		#endif

		fragColor0 = albedo;
		fragColor1 = encodeTranslucentEffectData(translucentEffects, albedo.a, waterSurfaceMask, isPortal);
		#if REFLECTIONS > 0
			fragColor2 = encodedSurfaceNormal;
		#elif !defined(YS_EXTENDED_MRT)
			fragColor2 = vec4(0.0);
		#endif
		fragColor3 = encodeTranslucentSurfaceInfo(
			waterSurfaceMask, isPortal, albedo.a, runtimeLightUV.y, fogMixFinal);
		#if REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)
			encodeWaterGlassLayer(albedo, waterSurfaceMask, isPortal,
				materialWorldNormal, -viewPos.z, fogMixFinal,
				waterForegroundOut, waterPayloadOut);
		#endif
	}
	#ifdef dhWaterOverlayOut
		dhWaterOverlayOut = vec4(0.0, 0.0, 0.0,
			(waterSurfaceMask > 0.5 || isPortal > 0.5) ? 1.0 : clamp(albedo.a, 0.0, 1.0));
	#endif
	#ifdef YS_END_BLOOM_FOREGROUND
		endBloomForeground = albedo;
		waterCloudOut = encodeEndBloomBoundary(waterSurfaceMask, isPortal);
	#elif defined(THE_NETHER) && defined(ENABLE_FOG)
		waterCloudOut = encodeNetherTranslucentFog(albedo.a, appliedTranslucentFog);
	#else
		waterCloudOut = encodeTranslucentCloudMetadata(albedo.a, frontCloudCoverage);
	#endif
}
