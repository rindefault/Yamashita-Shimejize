#define final

#include "/shader.h"

#ifndef IS_IRIS
// OptiFine reserves this sampler for the cloud bitmap in composite passes.
// Its original shadow attachment is not read or written. Limit any reservation
// the loader makes to one byte per texel and skip its redundant per-frame clear.
/*
const int shadowcolor1Format = R8;
const bool shadowcolor1Clear = false;
*/
#endif

// The lighting passes deliberately produce values above 1.0. Keep them until
// bloom and the final display shoulder instead of clipping
// emissive cores and sun glints to white in the default normalized buffer.
// The loader reads this directive from a block comment; the GPU compiler must
// never see the non-GLSL format token. This is the portable Iris/OptiFine form.
/*
const int colortex0Format = R11F_G11F_B10F;
// RG source effects, B coverage of the opaque cache, A packed classification.
// Pin the existing byte precision and reset coverage before opaque writers.
const int colortex2Format = RGBA8;
const bool colortex2Clear = true;
const vec4 colortex2ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
*/
// Only the reflection source needs coverage alpha. LOW/LOWEST retain the
// smaller bloom format; both branches remain loader-only comment directives.
#if REFLECTIONS == 0
/*
const int colortex5Format = R11F_G11F_B10F;
*/
#else
/*
const int colortex5Format = RGBA16F;
*/
#if defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11605
/*
// Per-frame glass/water records. RGB32 precision is necessary for depth and
// guarded packed payload divided by transmission; half float is insufficient.
const int colortex9Format = RGBA32F;
const bool colortex9Clear = true;
const vec4 colortex9ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
*/
#endif
#endif
#if defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11605
#if defined(YS_END_BLOOM_FOREGROUND) && REFLECTIONS > 0
// Match scene0 storage and its implicit destination alpha on every draw.
// This dimension's half-float bright pass reuses colortex5 after SSR.
/*
const int colortex1Format = R11F_G11F_B10F;
const bool colortex1Clear = true;
const vec4 colortex1ClearColor = vec4(0.0, 0.0, 0.0, 1.0);
*/
#else
/*
const int colortex1Format = RGBA16F;
*/
#endif
#if REFLECTIONS > 0 || defined(YS_END_BLOOM_FOREGROUND_ONLY)
// Source-over RGB of translucent draws, measured against black each frame.
/*
const int colortex8Format = R11F_G11F_B10F;
const bool colortex8Clear = true;
const vec4 colortex8ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
*/
#endif
#else
/*
const int colortex1Format = RGBA16F;
const vec4 colortex1ClearColor = vec4(0.0, 0.0, 0.0, 1.0);
*/
#endif

#if defined(IS_IRIS) && defined(IRIS_FEATURE_BLOCK_EMISSION_ATTRIBUTE) && defined(IRIS_FEATURE_COMPUTE_SHADERS)
// Non-temporal 0.5x compute scratch pool (clouds -> DH shading -> water/puddle SSR).
// Written solely via imageStore (never flipped); always stays on MAIN.
/*
const int colortex10Format = RGBA16F;
const bool colortex10Clear = false;
const bool colortex10Nearest = true;
const int colortex11Format = RGBA16F;
const bool colortex11Clear = false;
const bool colortex11Nearest = true;
*/
#endif

// No live consumer reads history: SSR follows the full deferred capture,
// and bloom reads only the region written by composite3's compact quad.
// Outside that bloom region colortex5 is undefined, not a cleared image.
// Keep lifetime directives in this always-loaded pass, including BLOOM=0.
/*
const bool colortex5Clear = false;
const vec4 colortex5ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
*/
// Full deferred overwrites every texel: heat cache, optional depth atlases,
// and zero in every unused region. No previous-frame atlas data may survive.
// Iris' reflection-free quarter viewport leaves a border unwritten: retain
// clearing there because linear-filter UV rounding can reach that border.
#if defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11605
#if REFLECTIONS > 0 || !defined(IS_IRIS)
/*
const bool colortex4Clear = false;
*/
#else
/*
const bool colortex4Clear = true;
*/
#endif
#else
/*
const bool colortex4Clear = true;
*/
#endif

uniform mat4 gbufferModelView;
uniform mat4 gbufferProjection;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferPreviousModelView;
uniform mat4 gbufferPreviousProjection;
uniform vec3 previousCameraPosition;

uniform sampler2D colortex0;
uniform sampler2D colortex2;
uniform sampler2D colortex3;
#if defined(IS_IRIS) && ENABLE_PIXEL_DOF == 0 && !(ENABLE_ANAGLYPH > 0 && ENABLE_BIOME_HEAT > 0) && !defined(THE_END) && !defined(END) && ENABLE_BLOOM > 0
uniform sampler2D colortex5;
#endif
uniform sampler2D colortex7;
#if REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)
uniform sampler2D colortex8;
uniform sampler2D colortex9;
#endif
// composite may be skipped on LOW. Its metadata must then remain empty.
const bool colortex3Clear = true;
const vec4 colortex3ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
// Iris (PackDirectives) and OptiFine (including 1.8.9) read wetness/dryness
// halflife strictly from GLSL const float directives in an always-loaded pass.
const float wetnessHalflife = 120.0;
const float drynessHalflife = 1800.0;
// Keep one renderer-visible shadow sampler in an always-loaded pass. OptiFine
// discovers the shadow pipeline from sampler declarations, while Iris also
// honours shadow.enabled in shaders.properties. The sampler stays unused when
// SHADOW_MODE is Disabled; its declaration merely prevents Minecraft's
// projected circular entity-shadow fallback on both loaders.
uniform sampler2D shadowtex0;
uniform sampler2D shadowtex1;
uniform int fogShape;
uniform int isEyeInWater;
uniform float fogStart, fogEnd;

uniform sampler2D depthtex0;
uniform sampler2D depthtex1;
uniform float wetness;
uniform float rainFactor;
uniform float near;
uniform float far;
uniform float centerDepthSmooth;
uniform float viewWidth, viewHeight;
uniform float rainStrength, timeAngle;
uniform vec3 cameraPosition, skyColor, fogColor;
#if defined(OVERWORLD) && ENABLE_COLD_VIGNETTE > 0
uniform float coldVignetteAmount;
#endif
#if defined(IS_IRIS) && ENABLE_PIXEL_DOF == 0 && !(ENABLE_ANAGLYPH > 0 && ENABLE_BIOME_HEAT > 0) && !defined(THE_END) && !defined(END) && (defined(OVERWORLD) || defined(THE_NETHER)) && ENABLE_BIOME_HEAT > 0
uniform float frameTimeCounter;
#ifdef OVERWORLD
uniform float biomeHeatAmount;
uniform float biomeHeatEyeExposure;
#endif
#endif

#if defined(THE_NETHER) || defined(NETHER)
uniform float isSoulSandValley;
uniform float isCrimsonForest;
uniform float isWarpedForest;
uniform float isBasaltDeltas;
#elif !defined(THE_END) && !defined(END)
uniform float isCold;
uniform float isWarm;
uniform float isDesert;
uniform float isMesa;
uniform float isSwamp;
uniform float isMushroom;
uniform float isSavanna;
uniform float isJungle;
uniform float isPaleGarden;
uniform float isCherryGrove;
uniform float isLushCaves;
uniform float isDeepDark;
#endif

varying vec2 texUV;

#include "/common/math.glsl"
#include "/common/atmosphere_fog.glsl"
#include "/common/pixel_style.glsl"
#include "/common/color_grading.glsl"
#include "/common/depth_utils.glsl"
#include "/common/effect_metadata.glsl"
#include "/common/scene_fog_metadata.glsl"
#include "/common/transformations.fsh"
#include "/common/surface_fog.glsl"
#define YS_CAMERA_AFTER_CLIMATE
#include "/common/camera_scene.glsl"
#define YS_NETHER_FINAL_VISIBILITY
#include "/common/nether_surface_visibility.glsl"
#define YS_MOTION_CAMERA_MATRICES_AVAILABLE
#include "/common/pixel_motion_blur.glsl"

#define fragColor gl_FragData[0]

#include "/common/pixel_dof.glsl"
#if defined(YS_FINAL_OWNS_COMPOSITE4) && (defined(OVERWORLD) || defined(THE_NETHER)) && ENABLE_BIOME_HEAT > 0
#include "/common/effect_pixel_grid.glsl"
#include "/common/heat_haze.glsl"
#endif
#if defined(YS_FINAL_OWNS_COMPOSITE4) && ENABLE_BLOOM > 0
#include "/common/bloom_resolve.glsl"
#endif
#include "/common/climate_lens.glsl"

void main() {
	vec4 color = sampleFinalTexture(colortex0, texUV);
#ifdef YS_MINIMAL_FINAL_ACTIVE
	// No camera filters or source of selective palette weight is active.
	// The scene is already composited, including glass and surface fog; no
	// depth reconstruction is needed. Grading OFF still applies the display
	// shoulder, so retain that exact transform rather than copying raw HDR.
	color.rgb = applyColorGrade(color.rgb, 0.0);
#else
	float opaqueDepth = sampleFinalTexture(depthtex1, texUV).r;
	vec2 cameraUV = getCameraSceneUV(texUV);
	vec4 styleData = sampleFinalTexture(colortex3, cameraUV);
	#ifdef YS_CAMERA_PACKET_INPUT
		CameraSceneSample finalScene = getCameraSceneFromPacket(cameraUV, styleData.ra);
	#else
		CameraSceneSample finalScene = getCameraSceneSample(texUV);
	#endif
	float depth = finalScene.depth;
	vec4 effectData = sampleFinalEffectDataNearest(texUV);
	float packedEffectMask = effectData.a;
	float handMask = 1.0 - step(0.56, opaqueDepth);
	float effectBlockMask = max(handMask, decodeEffectHandMask(packedEffectMask));
	if (isCameraSceneProtected(finalScene)) effectBlockMask = 1.0;
	#if defined(YS_FINAL_OWNS_COMPOSITE4) && (defined(OVERWORLD) || defined(THE_NETHER)) && ENABLE_BIOME_HEAT > 0
		#ifndef YS_CAMERA_C2_PRODUCER
			styleData.ra = encodeCameraSceneSample(finalScene);
		#endif
		#ifdef OVERWORLD
		if (biomeHeatAmount > 0.001)
		#endif
		{
			float climateHeatStyle = 0.0;
			color.rgb = applyClimateHeat(color.rgb, texUV,
				sampleFinalTexture(depthtex0, texUV).r, effectBlockMask, climateHeatStyle, styleData);
			styleData.b = max(styleData.b, climateHeatStyle);
			CameraSceneSample heatedScene = decodeCameraSceneDepth(styleData.ra);
			if (heatedScene.valid) {
				finalScene = heatedScene;
				depth = finalScene.depth;
			}
		}
	#endif
	#if ENABLE_ANAGLYPH > 0
		// Optional lens colour separation belongs after scene reflections.
		if (effectBlockMask < 0.5) {
			vec2 chromaOffset = (texUV - 0.5) * 0.0018;
			vec2 uvR = clamp(texUV + chromaOffset, 0.0, 1.0);
			vec2 uvB = clamp(texUV - chromaOffset, 0.0, 1.0);
			if (sampleFinalTexture(depthtex1, uvR).r >= 0.56
			    && decodeEffectHandMask(sampleFinalEffectDataNearest(uvR).a) <= 0.0) {
				color.r = sampleFinalTexture(colortex0, uvR).r;
			}
			if (sampleFinalTexture(depthtex1, uvB).r >= 0.56
			    && decodeEffectHandMask(sampleFinalEffectDataNearest(uvB).a) <= 0.0) {
				color.b = sampleFinalTexture(colortex0, uvB).b;
			}
		}
	#endif
	// Raw opaque depth protects the hand; motion reconstruction selects the
	// transported camera-scene depth rather than treating glass as the scene.
	// Sample the viewport matrix once. Motion uses its rank for shutter strata,
	// then the final colour quantizer reuses it after filtering and grading.
	float viewportRank = getViewportDitherThreshold(gl_FragCoord.xy, 1.0);
	float motionDitherWeight = 0.0;
	float shutterDepth = isCameraSceneProtected(finalScene) ? 0.0 : depth;
	color.rgb = applyViewportShutter(color.rgb, texUV, shutterDepth, viewportRank, motionDitherWeight);
	vec4 info  = sampleFinalScreenNearest(colortex7, texUV);

	#if defined(THE_NETHER) && defined(ENABLE_FOG)
		float cloudCoverage = 0.0;
	#else
		float cloudCoverage = clamp(styleData.g, 0.0, 1.0);
	#endif
	// A selected sky background does not erase the visible foreground pane.
	// Its own grading fraction is retained by the glass branch below.
	float surfacePresence = hasTranslucentFogMetadata(info) ? 1.0 : (1.0 - step(1.0, depth));
	bool dhSurface = false;
	vec3 dhSurfaceViewPos = vec3(0.0);
	#if defined(DISTANT_HORIZONS) && defined(OVERWORLD)
		if (depth >= 1.0 && !isCameraSceneProtected(finalScene)) {
			float dhDepth = sampleFinalTexture(dhDepthTex0, texUV).r;
			if (dhDepth < 1.0 && reconstructDhViewPos(texUV, dhDepth, dhSurfaceViewPos)) {
				dhSurface = true;
				surfacePresence = 1.0;
			}
		}
	#endif
	float surfaceMask = surfacePresence
	                  * (1.0 - getCloudPresenceFromCoverage(cloudCoverage));
	#if defined OVERWORLD
		if (surfaceMask > 0.0) {
			// Surface-only biome grading must vanish with the surface itself.
			// Otherwise a fully fogged RGB value is tinted again in final and a
			// dark terrain silhouette reappears against an identical sky target.
			if (hasTranslucentFogMetadata(info)) {
				// Grade the selected endpoint: retained water or an opaque frame
				// must not inherit fog from the hidden depth1 terrain behind it.
				// Keep the nearest pane's own fog. Partial stacks still use this
				// nearest-pane mixture; their separate fog weights are not stored.
				float glassVisibility = 1.0 - getRecordedSurfaceFog(info);
				float backgroundVisibility = 0.0;
				if (depth < 1.0) {
					vec3 backgroundViewPos = reconstructViewPosition(texUV, depth);
					backgroundVisibility = getPuddleFogFade(backgroundViewPos);
				}
				#if defined(DISTANT_HORIZONS) && defined(OVERWORLD)
				if (dhSurface && depth >= 1.0) {
					backgroundVisibility = getPuddleFogFade(dhSurfaceViewPos);
				}
				#endif
				surfaceMask *= mix(glassVisibility, backgroundVisibility,
					clamp(info.y, 0.0, 1.0));
			} else if (hasSurfaceFogMetadata(info)) {
				// Reconstructing fog from per-pixel depth reintroduced a gradient
				// inside each terrain texel through grading AND dither strength.
				surfaceMask *= 1.0 - getRecordedSurfaceFog(info);
			} else if (dhSurface) {
				surfaceMask *= getPuddleFogFade(dhSurfaceViewPos);
			} else {
				vec3 gradeViewPos = reconstructViewPosition(texUV, depth);
				surfaceMask *= getPuddleFogFade(gradeViewPos);
			}
		}
	#elif defined(THE_NETHER) && defined(ENABLE_FOG)
		surfaceMask = getNetherSurfaceVisibility(texUV, finalScene, info, styleData.rg);
	#endif
	float waterSurfaceMask = isCameraSceneWater(finalScene) ? 1.0 : 0.0;
	#if defined(YS_FINAL_OWNS_COMPOSITE4) && ENABLE_BLOOM > 0
		if (effectBlockMask < 0.5) {
			vec3 finalBloom = resolvePixelBloom(texUV);
			styleData.b = max(styleData.b,
				getEffectDitherWeight(finalBloom * BLOOM_STRENGTH, BLOOM_DITHER_STRENGTH));
			color.rgb += finalBloom * BLOOM_STRENGTH;
		}
	#endif

	// composite5 has already resolved DoF over the completed heated scene.
	// Motion above is the last camera gather and reads that complete result.
	#if defined(THE_NETHER) && NETHER_CAVERN_LIGHT > 0 && ENABLE_COLOR_GRADING > 0
		if (isEyeInWater == 0 && !isCameraSceneProtected(finalScene))
			color.rgb = recoverNetherShadowColor(color.rgb, fogColor);
	#endif
	color.rgb = applyColorGrade(color.rgb, surfaceMask);
	float coldVignetteStyle = 0.0;
	color.rgb = applyColdVignette(color.rgb, texUV, effectBlockMask, coldVignetteStyle);

	// One viewport matrix, after all compositing, distortion, camera filtering
	// and grading. This display-quantization pattern is never fed back into
	// reflections or blur. Aurora's world-plane blocks contain no baked Bayer.
	float effectDither = max(clamp(styleData.b, 0.0, 1.0), motionDitherWeight);
	effectDither = max(effectDither, coldVignetteStyle);
	#if PIXEL_ATMOSPHERE > 0
		effectDither = max(effectDither, (1.0 - surfaceMask) * ATMOSPHERE_DITHER_STRENGTH);
	#endif
	#if REFLECTIONS > 0
		// A retains the opaque puddle tag through translucent draws. Its
		// style must cross the same accumulated coverage as that hidden surface;
		// a water receiver keeps its own independent style weight.
		float puddleTransmission = 1.0 - clamp(effectData.b, 0.0, 1.0);
		float wetSurface = max(waterSurfaceMask,
			decodeEffectPuddleMask(packedEffectMask) * smoothstep(0.05, 0.24, max(rainStrength, wetness)) * puddleTransmission);
		effectDither = max(effectDither, wetSurface);
	#endif
	effectDither *= 1.0 - effectBlockMask;
	float paletteDitherStrength = POSTERIZE_DITHER * clamp(effectDither, 0.0, 1.0);
	float viewportThreshold = mix(0.5, viewportRank, clamp(paletteDitherStrength, 0.0, 1.0));
	#if ENABLE_POSTERIZATION > 0
		float paletteLevels = float(POSTERIZE_STRENGTH);
	#else
		// With scene posterization off, keep the old selective effect styling
		// without touching ordinary terrain or stacking intermediate patterns.
		float paletteLevels = float(ATMOSPHERE_COLOR_STEPS);
	#endif
	vec3 paletteColor = applyPalettePosterization(color.rgb, paletteLevels, viewportThreshold);
	#if ENABLE_POSTERIZATION > 0
		color.rgb = paletteColor;
	#else
		color.rgb = mix(color.rgb, paletteColor, clamp(effectDither, 0.0, 1.0));
	#endif
#endif // YS_MINIMAL_FINAL_ACTIVE
	fragColor = vec4(clamp(color.rgb, 0.0, 1.0), color.a);
}
