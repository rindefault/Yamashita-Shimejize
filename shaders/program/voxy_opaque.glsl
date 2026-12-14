#define YS_VOXY_OPAQUE
#include "/program/voxy_common.glsl"
#if defined(THE_NETHER) && ENABLE_COLORED_LIGHTING > 0
#include "/common/effect_metadata.glsl"
#endif

layout(location = 0) out vec4 ysVoxySceneOut;
layout(location = 1) out vec4 ysVoxyEffectOut;
layout(location = 2) out vec4 ysVoxyInfoOut;
#ifdef YS_END_BLOOM_FOREGROUND
layout(location = 3) out vec4 ysVoxyBloomForegroundOut;
#endif

void voxy_emitFragment(VoxyFragmentParameters parameters) {
    vec4 baseColor = parameters.sampledColour * parameters.tinting;
    vec3 faceNormal = ysVoxyFaceNormal(parameters.face);
    float materialId = float(parameters.customId);
    vec3 materialEffects = getMaterialEffectData(materialId);
    vec3 emissiveColor = getEmissiveSourceColor(materialId, parameters.sampledColour.rgb, baseColor.rgb);
    vec4 emissiveSurface = getEmissiveSurfaceResponse(materialId,
        emissiveColor, baseColor.a, materialEffects);
    vec2 surfaceEffects = emissiveSurface.xy;

    vec3 viewPosition = ysVoxyViewPosition();
    vec3 sceneColor = ysVoxyShadeSurface(
        baseColor.rgb, faceNormal, parameters.lightMap, surfaceEffects.y, materialId, emissiveSurface.z);
    sceneColor = getMaterialSourceRadiance(sceneColor, emissiveColor, emissiveSurface, materialId);
    sceneColor = ysVoxyApplyFog(sceneColor, viewPosition);

    ysVoxySceneOut = vec4(sceneColor, 1.0);
    #ifdef YS_END_BLOOM_FOREGROUND
        ysVoxyBloomForegroundOut = ysVoxySceneOut;
    #endif
    ysVoxyEffectOut = vec4(surfaceEffects.x, surfaceEffects.y, 0.0, 0.0);
    #if defined(THE_NETHER) && ENABLE_COLORED_LIGHTING > 0
        ysVoxyEffectOut.a = encodeNetherLavaReceiver(float(materialId == MATERIAL_HOT_LAVA));
    #endif
    ysVoxyInfoOut = vec4(0.0);
}
