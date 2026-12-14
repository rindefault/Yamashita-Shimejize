#include "/shader.h"
#include "/common/custom_textures.glsl"
#include "/common/math.glsl"
#include "/common/depth_utils.glsl"
#include "/common/scene_fog_metadata.glsl"
#include "/common/effect_metadata.glsl"
#include "/common/emissive_activity.glsl"
#if ENABLE_COLORED_LIGHTING > 0
#include "/common/emissive_depth.glsl"
#endif

uniform float viewWidth, viewHeight, aspectRatio;

uniform vec3 cameraPosition, shadowLightPosition;

uniform mat4 gbufferProjectionInverse, gbufferProjection;
uniform mat4 gbufferModelView, gbufferModelViewInverse;

uniform float frameTimeCounter;

uniform sampler2D colortex0;
uniform sampler2D colortex1; // quarter volume/depth; bloom reuses it later
uniform sampler2D colortex2; // hot-source mask from gbuffers_textured_lit
uniform sampler2D colortex3; // r = cloud mask, g = cloud alpha
uniform sampler2D colortex4; // lower-left emissive/heat cache
uniform sampler2D colortex5; // immutable opaque capture for puddles; later bloom
uniform sampler2D depthtex0;
uniform sampler2D depthtex1;
#if defined(OVERWORLD) && CLOUD_STYLE == 2 && REFLECTIONS > 0
#ifdef IS_IRIS
uniform sampler2D cloudstex;
#else
uniform sampler2D shadowcolor1;
#endif
#endif
#if ENABLE_RAIN_DROPS > 0 && defined(OVERWORLD) && !(defined(MC_OS_MAC) && defined(DISTANT_HORIZONS))
#ifdef IS_IRIS
uniform sampler2D waterdropstex;
#else
uniform sampler2D noisetex;
#endif
#endif
#if ENABLE_SNOWFLAKES > 0 && defined(OVERWORLD) && !(defined(MC_OS_MAC) && defined(DISTANT_HORIZONS))
uniform sampler2D snowflakestex;
uniform float snowScreenAmount;
uniform float snowScreenFacing;
#endif

uniform float near;
uniform float far;
uniform int   isEyeInWater;
uniform float rainStrength;
uniform float wetness;
uniform float rainbowWetMemory;
uniform float rainScreenWetness;
uniform float isCold;
uniform float isWarm;
uniform float timeBrightness; // 1.0 at noon, 0.0 at midnight
uniform float timeAngle;
uniform float rainFactor;
uniform vec3 skyColor, fogColor;
uniform int fogShape;
uniform float fogStart, fogEnd;
uniform sampler2D colortex6;
uniform sampler2D colortex7;
#if (REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)) || defined(YS_END_BLOOM_FOREGROUND_ONLY)
uniform sampler2D colortex8; // native foreground colour in front of retained water
#endif
#if REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)
uniform sampler2D colortex9; // retained water payload times glass transmission
#endif
#if defined(OVERWORLD) && defined(IS_IRIS) && defined(IRIS_FEATURE_BLOCK_EMISSION_ATTRIBUTE) && defined(IRIS_FEATURE_COMPUTE_SHADERS) && !defined(MC_OS_MAC) && REFLECTIONS > 0 && (defined(DISTANT_HORIZONS) || ENABLE_PUDDLES > 0)
#define YS_HALF_RES_SSR_ACTIVE
uniform sampler2D colortex10; // half-res SSR RGB/alpha from composite2_a.csh
uniform sampler2D colortex11; // half-res SSR (linearZ, class, 0, valid)
#endif
#if defined(DISTANT_HORIZONS) && defined(OVERWORLD)
uniform sampler2D dhDepthTex0;
uniform mat4 dhProjectionInverse;
#define YS_DH_DEPTH_UNIFORMS
#define YS_VOLUME_DH_DEPTH
#endif

#include "/common/transformations.fsh"
#if ENABLE_COLORED_LIGHTING > 0 || (REFLECTIONS > 0 && ENABLE_PUDDLES > 0) || (defined(OVERWORLD) && (ENABLE_RAINBOW > 0 || ENABLE_SHOOTING_STARS > 0 || ENABLE_LENS_FLARE > 0))
#define YS_OPAQUE_EFFECT_CACHE_VISIBILITY
#if defined(OVERWORLD) && (ENABLE_RAINBOW > 0 || ENABLE_SHOOTING_STARS > 0 || ENABLE_LENS_FLARE > 0)
#define YS_SKY_BACKGROUND_VISIBILITY
#endif
#include "/common/volume_scene.glsl"
#endif
#include "/common/pixel_style.glsl"
#if ENABLE_PIXEL_DOF > 0 || ENABLE_MOTIONBLUR > 0 || ENABLE_HEAT_HAZE > 0 || ENABLE_BIOME_HEAT > 0
#include "/common/camera_scene.glsl"
#endif
#include "/common/nether_surface_visibility.glsl"
#if (ENABLE_GODRAYS > 0 || ENABLE_UNDERWATER_GODRAYS > 0) && defined(OVERWORLD)
#include "/common/volume_resolve.glsl"
#endif
#if REFLECTIONS > 0
#define YS_REFLECTION_COMMON_UNIFORMS
#include "/common/surface_reflections.glsl"
#endif

vec4 sampleComposite2Texture(sampler2D tex, vec2 uv) {
#ifndef YS_GLSL_MODERN
    return texture2D(tex, uv);
#else
    return texture(tex, uv);
#endif
}

vec4 sampleComposite2ScreenNearest(sampler2D tex, vec2 uv) {
    vec2 texSize = vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
    vec2 clampedUV = clamp(uv, vec2(0.0), vec2(1.0) - 0.5 / texSize);
    vec2 snappedUV = (floor(clampedUV * texSize) + 0.5) / texSize;
    return sampleComposite2Texture(tex, snappedUV);
}

vec4 sampleComposite2AtlasTexel(sampler2D tex, ivec2 texelCoord, vec2 texSize) {
    vec2 clampedTexel = clamp(vec2(texelCoord), vec2(0.0), texSize - vec2(1.0));
    return sampleComposite2Texture(tex, (clampedTexel + 0.5) / texSize);
}

#include "/common/screen_snow.glsl"

float getHandMask(vec2 uv) {
    return getDepthHandMask(depthtex1, uv);
}

float getForegroundHandMask(vec2 uv) {
    return decodeEffectHandMask(sampleComposite2ScreenNearest(colortex2, uv).a);
}

#ifdef YS_EMISSIVE_CACHE_ACTIVE
vec2 getEmissiveCacheUV(vec2 uv) {
    vec2 fullRes = vec2(viewWidth, viewHeight);
    vec2 cacheRes = max(floor(fullRes * 0.25), vec2(1.0));
    vec2 cachePixel = clamp(floor(uv * cacheRes), vec2(0.0), cacheRes - 1.0);
    return (cachePixel + 0.5) / fullRes;
}

vec4 sampleEmissiveCache(vec2 uv) {
    return sampleComposite2Texture(colortex4, getEmissiveCacheUV(uv));
}
#endif

#if ENABLE_BLOOM > 0
#ifdef YS_END_BLOOM_FOREGROUND
// Every non-sky draw uses its scene blending on a black background. The
// optical boundary survives nearer panes and particles, even without SSR.
vec3 getEndBloomInput(vec3 sceneColor, vec3 selectedBase, vec2 coord) {
    if (sampleComposite2ScreenNearest(colortex3, coord).b > 0.0) return sceneColor;
    #if REFLECTIONS > 0
    vec3 foreground = sampleComposite2ScreenNearest(colortex1, coord).rgb;
    #else
    vec3 foreground = sampleComposite2ScreenNearest(colortex8, coord).rgb;
    #endif
    // Heat selects one whole texel. Retain lighting added to that texel
    // after refraction without bringing its underlying End sky back.
    return foreground + (sceneColor - selectedBase);
}
#endif

vec3 extractBloomSource(vec3 col, float emissiveMask, float cloudCoverage) {
    vec3 positiveColor = max(col, vec3(0.0));
    float lum = dot(positiveColor, vec3(0.2126, 0.7152, 0.0722));

    // Energy-proportional soft knee: a bright torch and the sun no longer
    // collapse to the same normalized colour. Emissive metadata can open the
    // knee for coloured particles and dim redstone without making them white.
    const float threshold = 0.62;
    const float kneeWidth = 0.32;
    float knee = clamp((lum - threshold + kneeWidth) / (2.0 * kneeWidth),
                       0.0, 1.0);
    knee = knee * knee * kneeWidth;
    float brightExcess = max(lum - threshold, 0.0) + knee;
    float brightWeight = brightExcess / max(lum, 0.0001);
    float emissiveWeight = smoothstep(0.015, 0.48, emissiveMask)
                         * mix(0.30, 1.15, smoothstep(0.03, 0.90, lum));
    // Thin clouds transmit solar bloom; their own bright rims can glow gently.
    float brightScale = mix(0.52, 0.10, clamp(cloudCoverage, 0.0, 1.0));
    vec3 bloomEnergy = positiveColor * (brightWeight * brightScale + emissiveWeight);
    // Float transport is averaged before filtering. Averaging sqrt-encoded
    // sources and decoding afterwards erased subpixel flames and fireflies.
    return max(bloomEnergy, vec3(0.0));
}
#endif

varying vec4 color;
varying vec2 texcoord;

#define fragColor gl_FragData[0]
#define fragColor1 gl_FragData[1]

#include "/common/rainbow_effect.glsl"
#include "/common/heat_haze_effect.glsl"
#include "/common/shooting_stars_effect.glsl"
#include "/common/lens_flare_effect.glsl"
#include "/common/screen_rain_drops.glsl"

void main() {
  vec4 sceneSample = sampleComposite2Texture(colortex0, texcoord.xy);
  vec4 tex = sceneSample * color;
  // Cloud coverage remains in G; B carries only a continuous effect weight.
  // Combining weights with max prevents overlapping effects doubling dither.
  vec4 styleData = sampleComposite2Texture(colortex3, texcoord.xy);
  #if defined(THE_NETHER) && defined(ENABLE_FOG)
    vec2 netherFogLayers = styleData.rg;
    vec2 netherFogUV = texcoord.xy;
  #endif
  styleData.b = 0.0;
  #if ENABLE_PIXEL_DOF > 0 || ENABLE_MOTIONBLUR > 0 || ENABLE_HEAT_HAZE > 0 || ENABLE_BIOME_HEAT > 0
    // Incoming RA cloud flags stay readable until this pass finishes. Reuse
    // its output bytes for the camera's selected scene depth/class, without a new
    // attachment. Refraction transports this record with its selected RGB.
    styleData.ra = encodeCameraSceneSample(buildCameraSceneSample(texcoord.xy));
  #endif

  #if defined(YS_EMISSIVE_CACHE_ACTIVE) || ENABLE_BLOOM > 0 || REFLECTIONS > 0 || (defined(OVERWORLD) && (ENABLE_RAINBOW > 0 || ENABLE_SHOOTING_STARS > 0))
    vec4 centerEffectData = sampleComposite2ScreenNearest(colortex2, texcoord.xy);
  #endif

  #if ENABLE_BLOOM > 0 || ENABLE_HEAT_HAZE > 0
    float bloomEmissiveMask = centerEffectData.g;
    vec2 bloomSourceUV = texcoord.xy;
  #endif

  #ifdef YS_EMISSIVE_CACHE_ACTIVE
    float cacheHandMask = max(getHandMask(texcoord.xy), decodeEffectHandMask(centerEffectData.a));
  #endif

  #if ENABLE_HEAT_HAZE > 0
    // Only the local base image is refracted. Water SSR reads the incoming
    // unwarped colortex0/depthtex0 pair; puddles read colortex5/depthtex1.
    // Ping-pong keeps both sources separate from this draw's SSR output.
    float heatStyleWeight;
    #if defined(THE_NETHER) && defined(ENABLE_FOG)
      // Before heat no effect has contributed to B yet. Carry both layer
      // channels with the sampled RGB using the existing single style read.
      styleData.b = netherFogLayers.x;
    #endif
    tex.rgb = addHeatHaze(tex.rgb, texcoord.xy, cacheHandMask,
        centerEffectData.r, heatStyleWeight, styleData, bloomEmissiveMask, bloomSourceUV);
    #if defined(THE_NETHER) && defined(ENABLE_FOG)
      netherFogUV = bloomSourceUV;
      netherFogLayers = styleData.bg;
      styleData.b = 0.0;
    #endif
    styleData.b = max(styleData.b, heatStyleWeight);
  #endif

  #if defined(THE_END) && ENABLE_BLOOM > 0
    vec3 selectedBloomBase = tex.rgb;
  #endif

  bool airVolumeResolvedWithWater = false;
  #if REFLECTIONS > 0
    #ifdef YS_EMISSIVE_CACHE_ACTIVE
      float reflectionHandMask = cacheHandMask;
    #else
      float reflectionHandMask = max(getHandMask(texcoord.xy), decodeEffectHandMask(centerEffectData.a));
    #endif
    tex.rgb = applySurfaceReflections(tex.rgb, texcoord.xy, centerEffectData,
        reflectionHandMask, airVolumeResolvedWithWater);
  #endif

  #if (ENABLE_GODRAYS > 0 || ENABLE_UNDERWATER_GODRAYS > 0) && defined(OVERWORLD)
    // No intervening pass writes depth/effect metadata. Reuse the exact
    // centre samples already used by heat/reflections, including nearest UV.
    #ifdef YS_EMISSIVE_CACHE_ACTIVE
      float volumeHandMask = cacheHandMask;
    #elif REFLECTIONS > 0
      float volumeHandMask = reflectionHandMask;
    #else
      float volumeHandMask = max(getHandMask(texcoord.xy), getForegroundHandMask(texcoord.xy));
    #endif
    // Reflected water already mixes two air-composited scene colours. Adding
    // the receiver cache here again would double its mist. Puddles, ordinary
    // surfaces and all underwater views retain the original post-SSR order.
    if (volumeHandMask < 0.5 && !airVolumeResolvedWithWater) {
      vec3 volume = getResolvedVolumeLight(texcoord.xy);
      if (isEyeInWater == 0) {
        if (volume.r + volume.g + volume.b > 1e-5) {
          // Air scattering is linear radiance; add before display encoding.
          tex.rgb = pow(pow(max(tex.rgb, vec3(0.0)), vec3(2.2))
                      + max(volume, vec3(0.0)), vec3(1.0 / 2.2));
        }
      } else {
        // Preserve the independently calibrated underwater colour domain.
        tex.rgb += volume;
      }
      styleData.b = max(styleData.b, getEffectDitherWeight(volume, GODRAYS_DITHER_STRENGTH));
    }
  #endif

  #if ENABLE_COLORED_LIGHTING > 0

    tex.rgb = addPixelEmissiveLighting(
        tex.rgb,
        texcoord.xy,
        cacheHandMask,
        centerEffectData
    );

  #endif

  #if ENABLE_RAINBOW > 0 && defined(OVERWORLD)

    tex.rgb = addRainbow(tex.rgb, texcoord.xy, centerEffectData);

  #endif

  #if ENABLE_SHOOTING_STARS > 0 && defined(OVERWORLD)

    tex.rgb = addShootingStars(tex.rgb, texcoord.xy, centerEffectData);

  #endif

  #if ENABLE_RAIN_DROPS > 0 && defined(OVERWORLD) && !(defined(MC_OS_MAC) && defined(DISTANT_HORIZONS))

    tex.rgb = addRainDrops(tex.rgb, texcoord.xy);

  #endif

  #if ENABLE_LENS_FLARE > 0 && defined(OVERWORLD)

    tex.rgb = addLensFlare(tex.rgb, texcoord.xy);

  #endif

  #if ENABLE_BLOOM > 0
    vec3 bloomColor = tex.rgb;
    #ifdef YS_END_BLOOM_FOREGROUND
      bloomColor = getEndBloomInput(bloomColor, selectedBloomBase, bloomSourceUV);
    #endif
    #if defined(THE_NETHER) && defined(ENABLE_FOG)
      styleData.g = 0.0; // The Nether layer packet contains no cloud coverage.
    #endif
    vec3 bloomSource = extractBloomSource(bloomColor, bloomEmissiveMask, styleData.g);
  #endif

  #if ENABLE_SNOWFLAKES > 0 && defined(OVERWORLD) && !(defined(MC_OS_MAC) && defined(DISTANT_HORIZONS))
    // Face snow is not an emissive surface: extract the world's bloom first.
    // Its continuous fade shares the final pass's single dither grid.
    float snowCoverage;
    tex.rgb = getSnowScreenOverlay(tex.rgb, texcoord.xy, snowCoverage);
    styleData.b = max(styleData.b, snowCoverage * ATMOSPHERE_DITHER_STRENGTH);
  #endif

  #if defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11605
  #if ENABLE_BLOOM == 0
  // The volume cache has had its last read. No bright pass is consumed.
  /* RENDERTARGETS: 0,3 */
  #elif defined(YS_END_BLOOM_FOREGROUND) && REFLECTIONS > 0
  // The reflection capture has had its last read. The other side of target 5
  // now holds the half-float bright pass; target 1 kept native scene precision.
  /* RENDERTARGETS: 0,5,3 */
  #else
  /*DRAWBUFFERS:013*/
  #endif
  #else
  /*DRAWBUFFERS:013*/
  #endif
  fragColor = tex;
  #if ENABLE_BLOOM > 0
  fragColor1 = vec4(bloomSource, 0.0);
  #elif !defined(YS_EXTENDED_MRT)
  fragColor1 = vec4(0.0);
  #endif
  #if defined(THE_NETHER) && defined(ENABLE_FOG)
    styleData.g = encodeNetherFogVisibility(netherFogUV, netherFogLayers);
  #endif
  #if ENABLE_BLOOM > 0 || !defined(YS_EXTENDED_MRT)
  gl_FragData[2] = styleData;
  #else
  gl_FragData[1] = styleData;
  #endif
}
