#include "/program/voxy_common.glsl"
#include "/common/water_opacity.glsl"
#include "/common/scene_fog_metadata.glsl"
#include "/common/effect_metadata.glsl"
#include "/common/cloud_metadata.glsl"
#ifdef THE_NETHER
#include "/common/nether_portal.glsl"
#endif
#if REFLECTIONS > 0
#include "/common/water_glass_layer.glsl"
#endif

layout(location = 0) out vec4 ysVoxySceneOut;
layout(location = 1) out vec4 ysVoxyEffectOut;
#if REFLECTIONS > 0
layout(location = 2) out vec4 ysVoxyNormalOut;
layout(location = 3) out vec4 ysVoxyInfoOut;
layout(location = 4) out vec4 ysVoxyWaterForegroundOut;
layout(location = 5) out vec4 ysVoxyWaterPayloadOut;
layout(location = 6) out vec4 ysVoxyCloudOut;
#ifdef YS_END_BLOOM_FOREGROUND
layout(location = 7) out vec4 ysVoxyBloomForegroundOut;
#endif
#else
layout(location = 2) out vec4 ysVoxyInfoOut;
layout(location = 3) out vec4 ysVoxyCloudOut;
#ifdef YS_END_BLOOM_FOREGROUND_ONLY
layout(location = 4) out vec4 ysVoxyBloomForegroundOut;
#endif
#endif

void voxy_emitFragment(VoxyFragmentParameters parameters) {
    vec4 baseColor = parameters.sampledColour * parameters.tinting;
    vec3 faceNormal = ysVoxyFaceNormal(parameters.face);
    float materialId = float(parameters.customId);
    float waterMask = float(isWaterBlock(materialId));

    vec3 materialEffects = getMaterialEffectData(materialId);
    vec3 emissiveColor = getEmissiveSourceColor(materialId, parameters.sampledColour.rgb, baseColor.rgb);
    #ifdef THE_NETHER
    bool isPortal = isNetherPortalBlock(materialId);
    if (isPortal) emissiveColor = parameters.sampledColour.rgb;
    #endif
    vec4 emissiveSurface = getEmissiveSurfaceResponse(materialId,
        emissiveColor, baseColor.a, materialEffects);
    vec2 surfaceEffects = emissiveSurface.xy;

    vec3 viewPosition = ysVoxyViewPosition();
    vec3 sceneColor;
    float appliedFog = getStyledFogAmount(ysVoxyFogAmount(viewPosition), gl_FragCoord.xy);
    #ifdef THE_NETHER
    if (isPortal) {
        vec3 radiance = getNetherPortalSourceRadiance(parameters.sampledColour.rgb);
        float airGlow = 0.0;
        #ifdef ENABLE_FOG
        if (isEyeInWater == 0)
            airGlow = getNetherPortalAirGlow(radiance, length(viewPosition), appliedFog,
                fogEnd * NETHER_FOG, getAtmosphereTerrainRange(far));
        #endif
        float portalBlindFog = getBlindnessFogFactor(length(viewPosition));
        sceneColor = (mix(radiance, ysVoxyFogColor(viewPosition), appliedFog) + radiance * airGlow)
                   * (1.0 - portalBlindFog);
        surfaceEffects.y *= (1.0 - appliedFog + airGlow) * (1.0 - portalBlindFog);
    } else
    #endif
    {
        sceneColor = ysVoxyShadeSurface(
            baseColor.rgb, faceNormal, parameters.lightMap, surfaceEffects.y, materialId, emissiveSurface.z);
        sceneColor = getMaterialSourceRadiance(sceneColor, emissiveColor, emissiveSurface, materialId);
        sceneColor = ysVoxyApplyFog(sceneColor, viewPosition, appliedFog);
    }

    float outputAlpha = mix(baseColor.a, getWaterOpacity(baseColor.a, appliedFog), waterMask);
    ysVoxySceneOut = vec4(sceneColor, outputAlpha);
    // Match this backend's actual RGB: it does not trace foreground clouds.
    // Match native glass: attenuate hidden RG and accumulate opaque-cache
    // coverage in B, while retaining the destination classification in A.
    ysVoxyEffectOut = encodeTranslucentEffectData(surfaceEffects, outputAlpha,
        waterMask, float(isNetherPortalBlock(materialId)));
    #if REFLECTIONS > 0
        ysVoxyNormalOut = vec4(faceNormal * 0.5 + 0.5, 1.0);
    #endif
    ysVoxyInfoOut = encodeTranslucentSurfaceInfo(waterMask,
        float(isNetherPortalBlock(materialId)), outputAlpha, parameters.lightMap.y, appliedFog);
    #if REFLECTIONS > 0
        encodeWaterGlassLayer(ysVoxySceneOut, waterMask,
            float(isNetherPortalBlock(materialId)), faceNormal, -viewPosition.z,
            ysVoxyInfoOut.w, ysVoxyWaterForegroundOut, ysVoxyWaterPayloadOut);
    #endif
    #ifdef YS_END_BLOOM_FOREGROUND
        ysVoxyBloomForegroundOut = ysVoxySceneOut;
        ysVoxyCloudOut = encodeEndBloomBoundary(waterMask, float(isNetherPortalBlock(materialId)));
    #elif defined(THE_NETHER) && defined(ENABLE_FOG)
        ysVoxyCloudOut = encodeNetherTranslucentFog(outputAlpha, appliedFog);
    #else
        ysVoxyCloudOut = encodeTranslucentCloudMetadata(outputAlpha, 0.0);
    #endif
}
