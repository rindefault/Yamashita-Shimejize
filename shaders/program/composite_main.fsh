#include "/shader.h"
#include "/common/reflection_capture_route.glsl"

#include "/common/custom_textures.glsl"
#include "/common/math.glsl"
#include "/common/atmosphere_time.glsl"
#include "/common/atmosphere_fog.glsl"
#include "/common/blindness_fog.glsl"
#ifdef THE_NETHER
#include "/common/nether_atmosphere.glsl"
#include "/common/getSubmergedFogColor.glsl"
#endif

#include "/common/scene_fog_metadata.glsl"

#include "/common/cloud_tile_route.glsl"
#if defined(YS_CLOUD_TILE_AVAILABLE) && defined(YS_DEFERRED_CLOUD_TILE_FETCH)
    #define YS_CLOUD_TILE_MASK
    #include "/common/cloud_tile_grid.glsl"
    uniform sampler2D colortex13;
#endif
#if defined(YS_HALF_RES_CLOUDS_ACTIVE) && CLOUD_STYLE == 2
uniform sampler2D colortex10;
uniform sampler2D colortex11;
#endif
uniform sampler2D colortex0;
uniform sampler2D colortex2;
#if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300 && defined(OVERWORLD)
uniform sampler2D colortex3;
uniform sampler2D noisetex;
uniform int worldDay;
uniform int worldTime;
uniform float isCold;
uniform mat4 gbufferModelView;
#endif
uniform sampler2D colortex7;
#ifdef YS_REFLECTION_CAPTURE_FUSED
uniform sampler2D depthtex1;
#elif REFLECTIONS > 0
uniform sampler2D colortex5;
#endif
uniform sampler2D depthtex0;
#ifdef IS_IRIS
uniform sampler2D cloudstex;
#else
uniform sampler2D shadowcolor1;
#endif
#if defined(DISTANT_HORIZONS) && defined(OVERWORLD)
uniform sampler2D colortex15;
#endif
uniform float viewWidth;
uniform float viewHeight;
uniform float timeAngle;
uniform float frameTimeCounter;
uniform float rainFactor;
uniform float rainStrength;
uniform float fogEnd;
uniform float far;
uniform int isEyeInWater;
uniform int fogShape;
uniform vec3  cameraPosition;
uniform vec3  fogColor;
uniform vec3  skyColor;
uniform mat4  gbufferProjectionInverse;
uniform mat4  gbufferModelViewInverse;
#define YS_SCENE_DEPTH_RESOLVE
#include "/common/scene_depth.glsl"

varying vec2 texcoord;

#include "/common/effect_metadata_nearest.glsl"

#include "/common/cloud_field.glsl"
#include "/common/atmosphere_state.glsl"
#if defined(YS_DEFERRED_CLOUD_TILE_FETCH) && CLOUD_STYLE == 2
  #define YS_CLOUD_FRAME_FRAGMENT
  #include "/common/cloud_frame_atmosphere.glsl"
#endif
#include "/common/pixel_style.glsl"
#if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300 && defined(OVERWORLD)
#include "/common/getSubmergedFogColor.glsl"
vec3 upVec;
#define time float(worldTime)
#include "/common/getAurora.fsh"
#undef time
#endif

#if defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11605
#if REFLECTIONS == 0
/* RENDERTARGETS: 0,3 */
#else
/* DRAWBUFFERS:035 */
#define reflectionSourceOut gl_FragData[2]
#endif
#else
/* DRAWBUFFERS:035 */
#define reflectionSourceOut gl_FragData[2]
#endif
#define color gl_FragData[0]
#define cloudMaskOut gl_FragData[1]

vec4 sampleCompositeTexture(sampler2D tex, vec2 uv) {
#ifndef YS_GLSL_MODERN
  return texture2D(tex, uv);
#else
  return texture(tex, uv);
#endif
}

#include "/common/cloud_render.glsl"

#include "/common/cloud_fog.glsl"

void main() {
  vec2 screenTexcoord = texcoord;
  vec2 shadowTexcoord = screenTexcoord;
  #ifndef YS_GLSL_MODERN
    vec2 screenSize = vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
    shadowTexcoord = clamp(gl_FragCoord.xy / screenSize, vec2(0.0), vec2(1.0));
    #if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300
      screenTexcoord = shadowTexcoord;
    #endif
  #endif

  // Keep colour and depth aligned until screen-space reflections finish.
  // Optional chromatic separation is a final display effect, never an input
  // distortion of the reflection source.
  vec4 texColor = sampleCompositeTexture(colortex0, screenTexcoord);
  #ifdef THE_NETHER
    // Pre-1.13 OptiFine skips RenderGlobal.renderSky in the Nether, leaving
    // clear-depth pixels at the default colortex0 clear colour. Fill them with
    // the active Nether fog/submerged colour without touching solid geometry.
    bool netherSkyFilled = false;
    if (sampleCompositeTexture(depthtex0, shadowTexcoord).r >= 1.0) {
      vec3 netherBg = (isEyeInWater != 0)
          ? getSubmergedFogColor(isEyeInWater, fogColor)
          : getNetherAirFogColor(fogColor);
      texColor.rgb = netherBg * (1.0 - getBlindnessDarknessStrength());
      netherSkyFilled = true;
    }
  #endif
  #if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300 && defined(OVERWORLD)
    // Seamless deferred sky dome for pre-1.13 OptiFine (BSL SKY_DEFERRED pattern):
    // gbuffers_skybasic cleared sky to 0 and gbuffers_skytextured drew sun/moon over it.
    // Reconstruct one continuous sky + stars + aurora across every clear-depth pixel
    // and add the preserved sun/moon radiance, eliminating the glSkyList horizon seam.
    bool legacySkyFilled = false;
    if (sampleCompositeTexture(depthtex0, shadowTexcoord).r >= 1.0) {
      if (isEyeInWater != 0) {
        texColor.rgb = getSubmergedFogColor(isEyeInWater, fogColor);
      } else {
        upVec = normalize(gbufferModelView[1].xyz);
        vec4 legacyClip = vec4(shadowTexcoord * 2.0 - 1.0, 1.0, 1.0);
        vec4 legacyEyeH = gbufferProjectionInverse * legacyClip;
        vec3 legacyEyePos = legacyEyeH.xyz / max(legacyEyeH.w, 1e-6);
        vec3 legacySkyDir = normalize(mat3(gbufferModelViewInverse) * legacyEyePos);
        AtmosphereState legacyAir = getAtmosphereSkyState(
            timeAngle, skyColor, fogColor, rainStrength, rainFactor);
        vec3 legacySunDir = getAtmosphereSunDirection(timeAngle);
        vec3 skyDome = getStyledAtmosphereColor(
            evaluateAtmosphereSky(legacyAir, max(legacySkyDir.y, 0.0), max(dot(legacySkyDir, legacySunDir), 0.0)),
            gl_FragCoord.xy);
        skyDome += getStars(legacyEyePos);
        #if ENABLE_AURORA > 0
          skyDome += getAurora(legacyEyePos);
        #endif
        // Add sun/moon radiance ONLY where gbuffers_skytextured wrote its 0.02 marker
        // in colortex7.r; below glSkyList unrendered pixels must not add vanilla fogColor.
        bool hasLegacyCelestial = sampleCompositeTexture(colortex7, shadowTexcoord).r > 0.005;
        vec3 legacyCelestial = hasLegacyCelestial ? max(texColor.rgb, vec3(0.0)) : vec3(0.0);
        #if CLOUD_STYLE != 2
          float legacyCloudCov = clamp(sampleCompositeTexture(colortex3, shadowTexcoord).r, 0.0, 1.0);
          texColor.rgb = legacyCloudCov > 0.001
              ? (skyDome * (1.0 - legacyCloudCov) + max(texColor.rgb, vec3(0.0)))
              : (skyDome + legacyCelestial);
        #else
          texColor.rgb = skyDome + legacyCelestial;
        #endif
      }
      texColor.rgb *= 1.0 - getBlindnessDarknessStrength();
      legacySkyFilled = true;
    }
  #endif
  #if defined(DISTANT_HORIZONS) && defined(OVERWORLD)
    // On runtimes where SkyDisc/celestials draw into colortex0 after dh_terrain
    // (passing native depthtex0 == 1.0), colortex15 retains the intact DH colour.
    // Restore it before reflection capture and cloud composition.
    float dhGuardVanillaDepth = sampleCompositeTexture(depthtex0, shadowTexcoord).r;
    if (dhGuardVanillaDepth >= 1.0 && sampleCompositeTexture(dhDepthTex0, shadowTexcoord).r < 1.0) {
      vec4 dhBank = sampleCompositeTexture(colortex15, screenTexcoord);
      if (dhBank.a >= 0.5) {
        texColor.rgb = dhBank.rgb;
      }
    }
  #endif

  #if REFLECTIONS > 0
    #ifdef YS_REFLECTION_CAPTURE_FUSED
    // Same opaque epoch as the old deferred capture: neither cache work nor
    // this draw has changed incoming scene0/depth1/effect2. Capture BEFORE
    // cloud composition, including underwater and all later early returns.
    vec4 capturedReflection = vec4(0.0);
    float opaqueDepth = sampleCompositeTexture(depthtex1, screenTexcoord).r;
    if (opaqueDepth < 1.0) {
      float handMask = decodeEffectHandMask(sampleCompositeTexture(colortex2, screenTexcoord).a);
      float opaqueCoverage = 1.0 - handMask;
      if (opaqueCoverage > 0.0)
        capturedReflection = vec4(max(texColor.rgb, vec3(0.0)) * opaqueCoverage, 1.0);
    } else {
      capturedReflection = vec4(max(texColor.rgb, vec3(0.0)), 0.0);
    }
    #else
    // Preserve the opaque source exactly, including its categorical tag.
    // This draw can update only clear-depth sky RGB, never geometry or hand.
    vec4 capturedReflection = sampleCompositeTexture(colortex5, screenTexcoord);
    #endif
    #ifdef THE_NETHER
    if (netherSkyFilled && capturedReflection.a < 0.5) {
      capturedReflection.rgb = max(texColor.rgb, vec3(0.0));
    }
    #endif
    #if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300 && defined(OVERWORLD)
    if (legacySkyFilled && capturedReflection.a < 0.5) {
      capturedReflection.rgb = max(texColor.rgb, vec3(0.0));
    }
    #endif
    reflectionSourceOut = capturedReflection;
  #elif !defined(YS_EXTENDED_MRT)
    reflectionSourceOut = vec4(0.0);
  #endif

  #if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300 && defined(OVERWORLD) && CLOUD_STYLE != 2
    // Preserve vanilla gbuffers_clouds coverage written into colortex3 before deferred1.
    cloudMaskOut = sampleCompositeTexture(colortex3, screenTexcoord);
  #else
    cloudMaskOut = vec4(0.0);
  #endif

  #if CLOUD_STYLE == 2 && !defined(THE_NETHER) && !defined(THE_END) && !defined(NETHER) && !defined(END)
  // A submerged camera never renders this cloud pass. Preserve its exact
  // pass-through colour/mask without reading depth or reconstructing rays.
  if (isEyeInWater != 0) {
    color = texColor;
    return;
  }
  float vanillaDepth = sampleCompositeTexture(depthtex0, shadowTexcoord).r;
  #ifdef YS_CLOUD_TILE_MASK
    vec2 tileScreenSize = vec2(viewWidth, viewHeight);
    ivec2 grid = getCloudTileGrid(tileScreenSize);
    ivec2 tile = clamp(ivec2(gl_FragCoord.xy / tileScreenSize * vec2(grid)), ivec2(0), grid - ivec2(1));
    #ifdef YS_GLSL_MODERN
    vec2 tileHint = texelFetch(colortex13, tile, 0).rg;
    #else
    vec2 tileHint = texelFetch2D(colortex13, tile, 0).rg;
    #endif
    #if ENABLE_CLOUD_LAYER2 == 0
      tileHint.g = 1.0;
    #endif
    #ifdef DISTANT_HORIZONS
      bool dhTileProjMatch = all(equal(dhProjectionInverse[2].xy, vec2(0.0)))
          && all(equal(dhProjectionInverse[3].xy, vec2(0.0)))
          && all(lessThan(abs(vec2(dhProjectionInverse[0][0], dhProjectionInverse[1][1])
                            - vec2(gbufferProjectionInverse[0][0], gbufferProjectionInverse[1][1])), vec2(1e-4)));
      if (!dhTileProjMatch) tileHint = vec2(0.0);
    #endif
    // Opaque and far-plane directions agree only for a central, untranslated eye.
    if (all(greaterThan(tileHint, vec2(0.5))) &&
        all(equal(gbufferModelViewInverse[3].xyz, vec3(0.0))) &&
        all(equal(gbufferProjectionInverse[2].xyz, vec3(0.0)))) {
      #if REFLECTIONS > 0
        if (!(vanillaDepth < 1.0) && capturedReflection.a < 0.5)
          reflectionSourceOut = vec4(texColor.rgb, capturedReflection.a);
      #endif
      color = texColor; // Both cloud decks are certified empty.
      return;
    }
  #endif
  vec3 nearestEyePos;
  float nearestDist;
  bool sceneHasGeometry;
  bool sceneUsesDh;
  resolveNearestScene(shadowTexcoord, vanillaDepth, nearestEyePos, nearestDist, sceneHasGeometry, sceneUsesDh);
  vec3 sceneViewPos = (gbufferModelViewInverse * vec4(nearestEyePos, 1.0)).xyz;

  // Enhanced cloud layer bounds, shared with translucent receivers
  vec2 layer1Bounds = getCloudLayer1Bounds();
  float L1_BOT = layer1Bounds.x;
  float L1_TOP = layer1Bounds.y;
  #if ENABLE_CLOUD_LAYER2 > 0
    vec2 layer2Bounds = getCloudLayer2Bounds();
    float L2_BOT = layer2Bounds.x;
    float L2_TOP = layer2Bounds.y;
  #endif
  // Cloud visibility is applied to direct irradiance in the gbuffers pass.
  // Darkening this already-composited RGB would also darken ambient, block
  // light and the exact sky-matched fog target.

  // ---------------------------------------------------------------------------
  // Visible terrain retains depth occlusion. Dense fog can instead show its
  // cloud background, so fully hidden terrain cannot cut a hole in the sky.
  // Per-layer ray marching keeps L1 stable even if L2 is much higher.
  // Each layer uses the shared finite cloud-volume integrator.
  // The producer and translucent receivers resolve the same material.
  // Rain: sky desaturated/darkened to overcast grey as rainStrength increases.
  // ---------------------------------------------------------------------------
  bool isSkyPixel = !sceneHasGeometry;
  vec3 rayDir = safeNormalize(sceneViewPos, vec3(0.0, 1.0, 0.0));
  float sceneT = isSkyPixel ? 1e20 : length(sceneViewPos);
  float cloudFogWeight = 0.0;
  #if defined(ENABLE_FOG)
    // Both native terrain and DH terrain/generic share getOverworldSurfaceVisibility
    // (including dhRenderDistance under YS_DH_AIR_RANGE). Native receivers refine with
    // recorded colortex7 metadata; DH receivers keep the analytic visibility without
    // reading native colortex7/colortex2.
    if (sceneHasGeometry) {
      float fogDistance = fogShape == 1
          ? max(length(sceneViewPos.xz), abs(sceneViewPos.y)) : sceneT;
      float sceneFog = 1.0 - getOverworldSurfaceVisibility(
          fogDistance, sceneViewPos.y, far, timeAngle, rainStrength, rainFactor);
      if (!sceneUsesDh) {
        // Terrain/water provide their actually applied opacity, including texel
        // snapping and vertex interpolation. Generic receivers retain the shared
        // analytic fallback; metadata must not change the real occlusion depth.
        vec4 sceneInfo = sampleCompositeTexture(colortex7, shadowTexcoord);
        if (hasSurfaceFogMetadata(sceneInfo)) sceneFog = getRecordedSurfaceFog(sceneInfo);
      }
      cloudFogWeight = getCloudFogReveal(sceneFog);
      if (cloudFogWeight > 0.0 && !sceneUsesDh) {
        // Compressed first-person depth must never reveal sky over the hand.
        cloudFogWeight *= 1.0 - sampleEffectHandMaskNearest(colortex2, shadowTexcoord);
      }
    }
  #endif
  // Extending only dense-fog rays keeps the old near/disabled-fog traversal.
  // The actual surface distance is retained for front/behind composition.
  float cloudTraceEnd = cloudFogWeight > 0.0 ? 1e20 : sceneT;

  float tL1Start = 0.0;
  float tL1End = 0.0;
  float tL2Start = 0.0;
  float tL2End = 0.0;
  bool hitL1 = getCloudLayerSegment(L1_BOT, L1_TOP, cameraPosition, rayDir, tL1Start, tL1End);
  bool hitL2 = false;
  #if ENABLE_CLOUD_LAYER2 > 0
    hitL2 = getCloudLayerSegment(L2_BOT, L2_TOP, cameraPosition, rayDir, tL2Start, tL2End);
  #endif

  bool hitL1Visible = hitL1 && tL1Start < cloudTraceEnd;
  bool hitL2Visible = hitL2 && tL2Start < cloudTraceEnd;

  if (hitL1Visible || hitL2Visible) {
      // First-person depth is compressed, not a real endpoint inside a cloud.
      // Keep the hand intact even when cloud density begins at the camera.
      if (sceneHasGeometry && sampleEffectHandMaskNearest(colortex2, shadowTexcoord) > 0.5) {
        color = texColor;
        return;
      }
      vec4 frontCloud = vec4(0.0);
      vec4 backCloud = vec4(0.0);
      vec4 finalClouds = vec4(0.0);
      bool usedHalfResClouds = false;
      #if defined(YS_HALF_RES_CLOUDS_ACTIVE)
      if (!sceneHasGeometry) {
        vec2 halfRes = max(floor(vec2(viewWidth, viewHeight) * 0.5), vec2(1.0));
        vec2 halfInv = 1.0 / halfRes;
        vec2 hp = clamp(floor(gl_FragCoord.xy * 0.5), vec2(0.0), halfRes - vec2(1.0));
        vec2 hUV = (hp + 0.5) * halfInv;
        float vC = sampleCompositeTexture(colortex11, hUV).a;
        if (vC > 0.5) {
          vec2 hL = (max(hp - vec2(1.0, 0.0), vec2(0.0)) + 0.5) * halfInv;
          vec2 hR = (min(hp + vec2(1.0, 0.0), halfRes - vec2(1.0)) + 0.5) * halfInv;
          vec2 hD = (max(hp - vec2(0.0, 1.0), vec2(0.0)) + 0.5) * halfInv;
          vec2 hU = (min(hp + vec2(0.0, 1.0), halfRes - vec2(1.0)) + 0.5) * halfInv;
          float vN = min(min(sampleCompositeTexture(colortex11, hL).a,
                             sampleCompositeTexture(colortex11, hR).a),
                         min(sampleCompositeTexture(colortex11, hD).a,
                             sampleCompositeTexture(colortex11, hU).a));
          if (vN > 0.5) {
            vec4 cC = sampleCompositeTexture(colortex10, hUV);
            float aL = sampleCompositeTexture(colortex10, hL).a;
            float aR = sampleCompositeTexture(colortex10, hR).a;
            float aD = sampleCompositeTexture(colortex10, hD).a;
            float aU = sampleCompositeTexture(colortex10, hU).a;
            float maxDiff = max(max(abs(cC.a - aL), abs(cC.a - aR)),
                                max(abs(cC.a - aD), abs(cC.a - aU)));
            if (maxDiff < 0.08) {
              finalClouds = cC;
              usedHalfResClouds = true;
            }
          }
        }
      }
      #endif
      if (!usedHalfResClouds) {
        getCloudRayLayers(cameraPosition, rayDir, sceneT, cloudTraceEnd,
            #ifdef YS_CLOUD_TILE_MASK
            tileHint,
            #endif
            frontCloud, backCloud);
        finalClouds = compositeCloudLayers(frontCloud, backCloud);
      }
      if (finalClouds.a > 0.0) {
        // During rain, thin out cloud alpha slightly so weather particles
        // remain visually in front instead of being drowned by cloud layer.
        float weatherAlpha = mix(1.0, 0.76, rainStrength) * (1.0 - getBlindnessDarknessStrength());
        // The shared trace already separates every bank at the actual
        // receiver. These are ordered foreground/background groups, not two
        // arbitrary first-hit layers.
        if (sceneHasGeometry && backCloud.a > 0.0) {
          // This is the same ray-dependent target used by surface fog. Undo
          // only the view-to-player translation when recovering its direction.
          vec3 fogRay = normalize(sceneViewPos - gbufferModelViewInverse[3].xyz);
          AtmosphereState atmosphere = getCloudAirState();
          vec3 cloudLightDir = getCloudWorldSunDir();
          vec3 fogTarget = getStyledAtmosphereColor(evaluateAtmosphereFog(atmosphere,
              max(fogRay.y, 0.0), max(dot(fogRay, cloudLightDir), 0.0)), gl_FragCoord.xy);
          vec4 fogComposite = compositeCloudsWithFog(texColor.rgb, frontCloud, backCloud,
              cloudFogWeight, fogTarget, weatherAlpha);
          texColor.rgb = fogComposite.rgb;
          finalClouds.a = fogComposite.a;
        } else {
          // Keep the original arithmetic for clear sky and visible receivers.
          finalClouds.a *= weatherAlpha;
          texColor.rgb = mix(texColor.rgb, finalClouds.rgb, finalClouds.a);
        }
        if (finalClouds.a > 0.0)
          cloudMaskOut = vec4(1.0, finalClouds.a, 0.0, finalClouds.a);
      }
  }
  #if REFLECTIONS > 0
    // !sceneHasGeometry includes native clear depth AND no visible DH hit.
    // Source-only sky colour is not a general cloud geometry representation:
    // opaque geometry RGB/tag retain their pre-cloud capture bit for bit.
    if (!sceneHasGeometry && capturedReflection.a < 0.5)
      reflectionSourceOut = vec4(texColor.rgb, capturedReflection.a);
  #endif
  #endif

  // Keep the scene HDR for bloom and the final display transform. Optional
  // posterization belongs only to final; repeated quantization flattened
  // emissive hue even when the upper clamp was removed.
  color = texColor;
}
