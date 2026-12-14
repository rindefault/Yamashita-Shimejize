#ifndef YS_VOLUME_SCENE_GLSL
#define YS_VOLUME_SCENE_GLSL

#include "/common/scene_fog_metadata.glsl"
#include "/common/scene_depth.glsl"

#ifndef YS_VOLUME_SCENE_VISIBILITY_ONLY
struct VolumeSceneRay {
    float depth;
    float frontDistance;
    float transmission;
    bool retainedWater;
};
#endif

#ifdef YS_OPAQUE_EFFECT_CACHE_VISIBILITY
// Unlike getTransparentSceneRay, this consumer belongs to the opaque epoch:
// retained water is NOT its receiver. B records all intervening glass layers,
// independently of REFLECTIONS; nearest info.y alone cannot represent them.
float getOpaqueEffectCacheTransmission(vec2 coord, vec4 effectData, float opaqueDepth) {
    float transmission = 1.0 - clamp(effectData.b, 0.0, 1.0);
    if (transmission <= 0.0 || decodeEffectHandMask(effectData.a) > 0.0) return 0.0;
    float frontDepth = texture2D(depthtex0, coord).r;
    if (frontDepth >= opaqueDepth) return transmission;
    vec2 resolution = max(vec2(viewWidth, viewHeight), vec2(1.0));
    vec2 pixel = clamp(floor(coord * resolution), vec2(0.0), resolution - 1.0);
    vec4 info = texture2D(colortex7, (pixel + 0.5) / resolution);
    if (hasTranslucentFogMetadata(info)) return transmission;
    // Water, portals and untracked nearer geometry are not glass fallbacks.
    return 0.0;
}
#endif

#ifdef YS_SKY_BACKGROUND_VISIBILITY
// Distant celestial overlays belong behind every foreground layer. The cloud
// original A record predates translucent draws: it may attenuate sky, never turn a later
// frame, hand, portal or water surface into sky. B contains accumulated native
// coverage even when reflection-layer attachments are disabled.
float getSkyBackgroundTransmission(vec2 coord, vec4 effectData, float originalCloudCoverage) {
    if (isEyeInWater != 0) return 0.0;
    vec2 resolution = max(vec2(viewWidth, viewHeight), vec2(1.0));
    vec2 pixel = clamp(floor(coord * resolution), vec2(0.0), resolution - 1.0);
    vec2 sourceUV = (pixel + 0.5) / resolution;
    float opaqueDepth = texture2D(depthtex1, sourceUV).r;
    if (!isSceneSky(sourceUV, opaqueDepth)) return 0.0;
    float transmission = getOpaqueEffectCacheTransmission(sourceUV, effectData, opaqueDepth);
    float cloudTransmission = 1.0 - clamp(originalCloudCoverage, 0.0, 1.0);
    return transmission * cloudTransmission;
}
#endif

#ifndef YS_VOLUME_SCENE_VISIBILITY_ONLY
// Shared visible-background selector. Camera filters use it in every dimension;
// atmospheric consumers retain their existing air-only policy in the wrapper.
// Reused metadata must be from the same current scene epoch and the exact
// clamped texel centre used below. Depth samples keep their original coord.
// Literal false retains lazy reads for callers that have not sampled metadata.
VolumeSceneRay getTransparentSceneRay(vec2 coord, bool metadataSampled,
                                     vec4 sampledInfo, vec3 sampledLayer) {
    VolumeSceneRay scene;
    scene.retainedWater = false;
    scene.depth = texture2D(depthtex0, coord).r;
    scene.frontDistance = 1e20;
    scene.transmission = 1.0;
        if (scene.depth < 1.0) {
            vec2 resolution = max(vec2(viewWidth, viewHeight), vec2(1.0));
            vec2 pixel = clamp(floor(coord * resolution), vec2(0.0), resolution - 1.0);
            vec4 info = metadataSampled ? sampledInfo
                : texture2D(colortex7, (pixel + 0.5) / resolution);
            // Classification is sampled at a texel centre: linear filtering
            // across glass/water/terrain tags must not invent a new class.
            if (hasTranslucentFogMetadata(info) && info.y > 0.0) {
                float opaqueDepth = texture2D(depthtex1, coord).r;
                if (opaqueDepth > scene.depth) {
                    vec3 frontPosition = reconstructViewPositionFast(vec3(coord, scene.depth));
                    scene.frontDistance = length(frontPosition);
                    scene.transmission = clamp(info.y, 0.0, 1.0);
                    scene.depth = opaqueDepth;
                    #if REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)
                        // Glass can hide a nearer water receiver than depth1.
                        // Stop camera-path air at that retained surface, just
                        // as depth0 does for uncovered water. Keep the same
                        // front-glass transmission and the existing one march.
                        vec3 waterLayer = metadataSampled ? sampledLayer
                            : texture2D(colortex9, (pixel + 0.5) / resolution).rgb;
                        if (waterLayer.b < 0.0) {
                            // A clear near face must not expose terrain behind
                            // an opaque farther frame. Recover that frame's
                            // actual endpoint, not the near pane's depth.
                            float frameViewDepth = waterLayer.r / waterLayer.b;
                            if (frameViewDepth > -frontPosition.z + 0.0001) {
                                vec3 framePosition = frontPosition
                                    * (frameViewDepth / max(-frontPosition.z, 0.0001));
                                vec4 frameClip = gbufferProjection * vec4(framePosition, 1.0);
                                if (frameClip.w > 0.0) {
                                    float frameDepth = frameClip.z / frameClip.w * 0.5 + 0.5;
                                    if (frameDepth > 0.0 && frameDepth < scene.depth) {
                                        scene.depth = frameDepth;
                                        scene.transmission = clamp(-waterLayer.b, 0.0, 1.0);
                                    }
                                }
                            }
                        } else if (waterLayer.b > 1.0 / 255.0) {
                            float waterViewDepth = waterLayer.r / waterLayer.b;
                            if (waterViewDepth > -frontPosition.z + 0.0001) {
                                vec3 waterPosition = frontPosition
                                    * (waterViewDepth / max(-frontPosition.z, 0.0001));
                                vec4 waterClip = gbufferProjection * vec4(waterPosition, 1.0);
                                if (waterClip.w > 0.0) {
                                    float waterDepth = waterClip.z / waterClip.w * 0.5 + 0.5;
                                    if (waterDepth > 0.0 && waterDepth < scene.depth) {
                                        scene.depth = waterDepth;
                                        scene.retainedWater = true;
                                    }
                                }
                            }
                        }
                    #endif
                }
            }
        }
    return scene;
}

VolumeSceneRay getTransparentSceneRayCached(vec2 coord, bool infoSampled, vec4 sampledInfo,
                                            bool depthSampled, float sampledNearestDepth, float sampledOpaqueDepth) {
    VolumeSceneRay scene;
    scene.retainedWater = false;
    scene.depth = depthSampled ? sampledNearestDepth : texture2D(depthtex0, coord).r;
    scene.frontDistance = 1e20;
    scene.transmission = 1.0;
    if (scene.depth < 1.0) {
        vec2 resolution = max(vec2(viewWidth, viewHeight), vec2(1.0));
        vec2 pixel = clamp(floor(coord * resolution), vec2(0.0), resolution - 1.0);
        vec4 info = infoSampled ? sampledInfo : texture2D(colortex7, (pixel + 0.5) / resolution);
        if (hasTranslucentFogMetadata(info) && info.y > 0.0) {
            float opaqueDepth = depthSampled ? sampledOpaqueDepth : texture2D(depthtex1, coord).r;
            if (opaqueDepth > scene.depth) {
                vec3 frontPosition = reconstructViewPositionFast(vec3(coord, scene.depth));
                scene.frontDistance = length(frontPosition);
                scene.transmission = clamp(info.y, 0.0, 1.0);
                scene.depth = opaqueDepth;
                #if REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)
                    vec3 waterLayer = texture2D(colortex9, (pixel + 0.5) / resolution).rgb;
                    if (waterLayer.b < 0.0) {
                        float frameViewDepth = waterLayer.r / waterLayer.b;
                        if (frameViewDepth > -frontPosition.z + 0.0001) {
                            vec3 framePosition = frontPosition
                                * (frameViewDepth / max(-frontPosition.z, 0.0001));
                            vec4 frameClip = gbufferProjection * vec4(framePosition, 1.0);
                            if (frameClip.w > 0.0) {
                                float frameDepth = frameClip.z / frameClip.w * 0.5 + 0.5;
                                if (frameDepth > 0.0 && frameDepth < scene.depth) {
                                    scene.depth = frameDepth;
                                    scene.transmission = clamp(-waterLayer.b, 0.0, 1.0);
                                }
                            }
                        }
                    } else if (waterLayer.b > 1.0 / 255.0) {
                        float waterViewDepth = waterLayer.r / waterLayer.b;
                        if (waterViewDepth > -frontPosition.z + 0.0001) {
                            vec3 waterPosition = frontPosition
                                * (waterViewDepth / max(-frontPosition.z, 0.0001));
                            vec4 waterClip = gbufferProjection * vec4(waterPosition, 1.0);
                            if (waterClip.w > 0.0) {
                                float waterDepth = waterClip.z / waterClip.w * 0.5 + 0.5;
                                if (waterDepth > 0.0 && waterDepth < scene.depth) {
                                    scene.depth = waterDepth;
                                    scene.retainedWater = true;
                                }
                            }
                        }
                    }
                #endif
            }
        }
    }
    return scene;
}

VolumeSceneRay getTransparentSceneRay(vec2 coord, bool infoSampled, vec4 sampledInfo) {
    return getTransparentSceneRayCached(coord, infoSampled, sampledInfo, false, 0.0, 0.0);
}

VolumeSceneRay getTransparentSceneRay(vec2 coord, bool infoSampled, vec4 sampledInfo,
                                     float nearestDepth, float opaqueDepth) {
    return getTransparentSceneRayCached(coord, infoSampled, sampledInfo, true, nearestDepth, opaqueDepth);
}

VolumeSceneRay getTransparentSceneRay(vec2 coord) {
    return getTransparentSceneRay(coord, false, vec4(0.0), vec3(0.0));
}

VolumeSceneRay getVolumeSceneRay(vec2 coord) {
    #ifdef OVERWORLD
        if (isEyeInWater == 0) return getTransparentSceneRay(coord);
    #endif
    VolumeSceneRay scene;
    scene.retainedWater = false;
    scene.depth = texture2D(depthtex0, coord).r;
    scene.frontDistance = 1e20;
    scene.transmission = 1.0;
    return scene;
}

float getVolumeIntervalTransmission(
    VolumeSceneRay scene, float intervalStart, float stepLength,
    float density, float stepTransmission
) {
    float frontLength = scene.frontDistance - intervalStart;
    if (frontLength >= stepLength) return 1.0;
    if (frontLength <= 0.0) return scene.transmission;
    // Only the interval straddling glass needs another exponential. Weight
    // its front/back scattering exactly for the density already used by this
    // step, instead of moving the glass to a raymarch sample midpoint.
    float scatter = 1.0 - stepTransmission;
    float frontFraction = frontLength / max(stepLength, 0.00001);
    if (scatter > 0.000001)
        frontFraction = (1.0 - exp(-density * frontLength)) / scatter;
    return mix(scene.transmission, 1.0, clamp(frontFraction, 0.0, 1.0));
}
#endif

#endif
