#version 430 compatibility
#define YS_GLSL_MODERN
#if defined(IS_IRIS) && defined(IRIS_FEATURE_BLOCK_EMISSION_ATTRIBUTE) && defined(IRIS_FEATURE_COMPUTE_SHADERS) && !defined(MC_OS_MAC)
#define OVERWORLD
#define YS_COMPUTE_SHADER
#include "/shader.h"
#if REFLECTIONS > 0
#include "/common/custom_textures.glsl"
#include "/common/math.glsl"
#include "/common/depth_utils.glsl"
#include "/common/scene_fog_metadata.glsl"
#include "/common/effect_metadata.glsl"

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const vec2 workGroupsRender = vec2(0.5, 0.5);

layout(rgba16f) writeonly uniform image2D colorimg10;
layout(rgba16f) writeonly uniform image2D colorimg11;

uniform float viewWidth, viewHeight;
uniform mat4 gbufferProjectionInverse, gbufferProjection;
uniform mat4 gbufferModelView, gbufferModelViewInverse;
uniform float frameTimeCounter;
uniform sampler2D colortex0;
uniform sampler2D colortex1;
uniform sampler2D colortex2;
uniform sampler2D colortex5;
uniform sampler2D colortex6;
uniform sampler2D colortex7;
uniform sampler2D depthtex0;
uniform sampler2D depthtex1;
#ifdef YS_EXTENDED_MRT
uniform sampler2D colortex8;
uniform sampler2D colortex9;
#endif
#ifdef DISTANT_HORIZONS
uniform sampler2D dhDepthTex0;
uniform mat4 dhProjectionInverse;
#define YS_DH_DEPTH_UNIFORMS
#define YS_VOLUME_DH_DEPTH
#endif
uniform float near, far;
uniform int isEyeInWater;
uniform float rainStrength, wetness, timeAngle, rainFactor;
uniform vec3 skyColor, fogColor;
uniform int fogShape;
uniform float fogStart, fogEnd;

#include "/common/transformations.fsh"
#if ENABLE_PUDDLES > 0
#define YS_OPAQUE_EFFECT_CACHE_VISIBILITY
#endif
#include "/common/volume_scene.glsl"
#include "/common/pixel_style.glsl"
#if ENABLE_GODRAYS > 0 || ENABLE_UNDERWATER_GODRAYS > 0
#include "/common/volume_resolve.glsl"
#endif
#define YS_REFLECTION_COMMON_UNIFORMS
#include "/common/getReflectionColor.fsh"
#include "/common/miniature_water_reflection.glsl"
#include "/common/surface_fog.glsl"
#ifdef YS_EXTENDED_MRT
#include "/common/water_glass_layer.glsl"
#endif
#include "/common/reflection_pixel_receiver.glsl"
#ifdef DISTANT_HORIZONS
#include "/common/unified_water.glsl"
#endif

void main() {
    bool activeDhWater = false;
    #ifdef DISTANT_HORIZONS
    activeDhWater = (isEyeInWater == 0);
    #endif
    #if ENABLE_PUDDLES > 0
    float puddleWetness = smoothstep(0.05, 0.24, max(rainStrength, wetness));
    bool activePuddles = (puddleWetness > 0.12);
    #else
    bool activePuddles = false;
    #endif
    if (!activeDhWater && !activePuddles) return;

    ivec2 hp = ivec2(gl_GlobalInvocationID.xy);
    ivec2 halfSize = imageSize(colorimg10);
    if (any(greaterThanEqual(hp, halfSize))) return;

    ivec2 fullSize = ivec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
    vec2 invFull = 1.0 / vec2(fullSize);
    ivec2 maxPx = fullSize - ivec2(1);
    ivec2 base = hp * 2;
    const ivec2 offs[4] = ivec2[4](ivec2(0, 0), ivec2(1, 0), ivec2(0, 1), ivec2(1, 1));

    // Class 1: Unified water SSR (native, DH, or behind glass) when above water.
    #ifdef DISTANT_HORIZONS
    if (isEyeInWater == 0) {
        for (int k = 0; k < 4; ++k) {
            ivec2 px = min(base + offs[k], maxPx);
            vec2 uv = (vec2(px) + 0.5) * invFull;
            float depth = texelFetch(depthtex0, px, 0).r;
            vec4 info = texelFetch(colortex7, px, 0);
            vec4 effectData = texelFetch(colortex2, px, 0);
            bool mayHaveUnifiedWater = depth >= 1.0 || isSceneInfoWater(info)
                || hasTranslucentFogMetadata(info) || effectData.a > 0.75;
            #if CLOUD_STYLE != 2
            mayHaveUnifiedWater = mayHaveUnifiedWater || texelFetch(colortex14, px, 0).a > 0.0;
            #else
            if (!mayHaveUnifiedWater && !hasTerrainFogMetadata(info))
                mayHaveUnifiedWater = texelFetch(colortex14, px, 0).a > 0.0;
            #endif
            if (!mayHaveUnifiedWater) continue;

            vec4 layer = texelFetch(colortex9, px, 0);
            bool nativeWater = layer.b > 1.0 / 255.0;
            if (nativeWater && isMiniatureSourceHand(uv)) continue;
            vec4 lod = texelFetch(colortex14, px, 0);
            if (nativeWater) {
                if (layer.b <= 1.0 / 255.0) continue;
            } else {
                if (lod.a <= 1.0 / 255.0 || layer.b < 0.0) continue;
            }
            float transmission = nativeWater ? layer.b : 1.0;

            vec3 origin, worldNormal;
            if (nativeWater) {
                vec3 ray = reconstructViewPosition(uv, 0.5);
                origin = ray * (layer.r / (transmission * -ray.z));
                float unusedFog;
                unpackWaterLayerNormalFog(layer.g / transmission, worldNormal, unusedFog);
            } else {
                float dhDepth = texelFetch(dhDepthTex0, px, 0).r;
                vec4 h = dhProjectionInverse * vec4(uv * 2.0 - 1.0, dhDepth * 2.0 - 1.0, 1.0);
                origin = h.xyz / h.w;
                worldNormal = vec3(0.0, 1.0, 0.0);
            }
            vec4 env = sampleUnifiedWater(origin, normalize(rotateWorldToView(worldNormal)));
            imageStore(colorimg10, hp, env);
            imageStore(colorimg11, hp, vec4(max(-origin.z, 0.0), 1.0, 0.0, 1.0));
            return;
        }
    }
    #endif

    // Class 2: Puddle SSR (open or behind glass) when surfaces are wet.
    #if ENABLE_PUDDLES > 0
    if (activePuddles) {
        vec3 puddleNormal = normalize(rotateWorldToView(vec3(0.0, 1.0, 0.0)));
        vec3 geometricNormal = puddleNormal;
        float reflectionStrength = clamp(0.1 * REFLECTIONS, 0.0, 1.0);
        for (int k = 0; k < 4; ++k) {
            ivec2 px = min(base + offs[k], maxPx);
            vec2 uv = (vec2(px) + 0.5) * invFull;
            vec4 effectData = texelFetch(colortex2, px, 0);
            float opaqueDepth = texelFetch(depthtex1, px, 0).r;
            float handMask = max(1.0 - step(0.56, opaqueDepth), decodeEffectHandMask(effectData.a));
            if (handMask >= 0.5) continue;
            float puddleCandidate = decodeEffectPuddleMask(effectData.a) * puddleWetness * (1.0 - handMask);
            if (puddleCandidate <= 0.12) continue;

            float depth = texelFetch(depthtex0, px, 0).r;
            vec4 info = texelFetch(colortex7, px, 0);
            if (info.x > 0.99) continue;
            bool puddleTranslucent = hasTranslucentFogMetadata(info);
            if (!puddleTranslucent && !(hasTerrainFogMetadata(info) && depth < 0.9999)) continue;

            float puddleDepth = depth;
            float puddleTransmission = 1.0 - clamp(effectData.b, 0.0, 1.0);
            if (puddleTranslucent) {
                puddleTransmission = getOpaqueEffectCacheTransmission(uv, effectData, opaqueDepth);
                if (puddleTransmission > 0.0 && opaqueDepth > depth && opaqueDepth < 0.9999) {
                    puddleDepth = opaqueDepth;
                } else {
                    continue;
                }
            }
            if (puddleTransmission <= 0.0 || puddleDepth >= 0.9999) continue;

            vec3 puddleFragPos = reconstructViewPosition(uv, puddleDepth);
            float puddleFogFade = getPuddleFogFade(puddleFragPos);
            float puddleNoV = clamp(abs(dot(
                puddleNormal, normalizeReflectionVector(-puddleFragPos))), 0.0, 1.0);
            float fresnel = getReflectionFresnel(puddleNoV, 0.025);
            float bodyMask = smoothstep(0.10, 0.34, puddleCandidate);
            float puddleCoverage = clamp(bodyMask * 0.34 + puddleCandidate * 0.24, 0.0, 1.0);
            float maximumReflectionWeight = fresnel * reflectionStrength * puddleCoverage;
            if (maximumReflectionWeight * puddleFogFade <= 0.015) continue;

            ReflectionPixelReceiver receiver = getPuddleReflectionPixelReceiver(
                uv, puddleDepth, puddleNormal, puddleFragPos, info, puddleWetness);
            vec4 puddleReflection = getReflectionColor(
                receiver.depth, receiver.normal, geometricNormal, receiver.position);
            imageStore(colorimg10, hp, puddleReflection);
            imageStore(colorimg11, hp, vec4(max(-puddleFragPos.z, 0.0), 2.0, 0.0, 1.0));
            return;
        }
    }
    #endif

    // Readers gate colortex10 strictly on meta.w > 0.5 in colortex11; skip idle colorimg10 store.
    imageStore(colorimg11, hp, vec4(0.0));
}
#else
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
void main() {}
#endif
#else
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
void main() {}
#endif
