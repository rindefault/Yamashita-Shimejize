#ifndef YS_REFLECTION_PIXEL_RECEIVER_GLSL
#define YS_REFLECTION_PIXEL_RECEIVER_GLSL

#include "/common/effect_pixel_grid.glsl"
#include "/common/volume_scene.glsl"

#if REFLECTIONS > 0
struct ReflectionPixelReceiver {
    float depth;
    vec3 normal;
    vec3 position;
    vec4 info;
};

bool isReflectionReceiverSamePlane(vec3 position, vec3 normal,
                                   vec3 candidatePosition, vec3 candidateNormal) {
    // Never replace a water level, opposite face or a distant imprecise plane
    // by its neighbour. The floor only covers raster/depth reconstruction
    // error; it is not an invented position snapped to a world grid.
    if (dot(normal, candidateNormal) < 0.9995) return false;
    float planePrecision = 2.0 * (getReflectionPlanePrecision(position, normal)
                          + getReflectionPlanePrecision(candidatePosition, normal));
    if (planePrecision > 0.03125) return false;
    float tolerance = max(0.00390625, planePrecision);
    return abs(dot(candidatePosition - position, normal)) <= tolerance;
}

ReflectionPixelReceiver getWaterReflectionPixelReceiver(
    vec2 uv, float depth, vec3 normal, vec3 position, vec4 info,
    bool covered, float foregroundMask
) {
    ReflectionPixelReceiver receiver;
    receiver.depth = depth;
    receiver.normal = normal;
    receiver.position = position;
    receiver.info = info;
    if (foregroundMask >= 0.5 || getEffectPixelSize() <= 1.0) return receiver;

    vec2 size = vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
    vec2 anchorUV = getEffectPixelUV(uv, size);
    vec4 anchorInfo = sampleSceneInfo(anchorUV);
    if (decodeEffectForegroundMask(sampleReflectionTexture(colortex2, anchorUV).a) > 0.5)
        return receiver;
    vec3 anchorNormal;
    vec3 anchorPosition;
    float anchorDepth;
    if (covered) {
        #ifdef YS_EXTENDED_MRT
        // Use the shared transparent selector, not the nearest pane depth.
        // A retained layer is required: opaque-only depth cannot invent water.
        if (!hasTranslucentFogMetadata(anchorInfo) || anchorInfo.y <= 0.0)
            return receiver;
        vec3 layer = sampleReflectionTexture(colortex9, anchorUV).rgb;
        if (layer.b <= 1.0 / 255.0 || layer.r <= 0.0) return receiver;
        float waterViewDepth = layer.r / layer.b;
        VolumeSceneRay scene = getTransparentSceneRay(anchorUV, true, anchorInfo, layer);
        anchorDepth = scene.depth;
        if (anchorDepth <= 0.0 || anchorDepth >= 1.0) return receiver;
        anchorPosition = reconstructViewPosition(anchorUV, anchorDepth);
        // The selector must actually have selected this water, not an opaque
        // object in front of a stale/unsupported retained layer.
        if (abs(-anchorPosition.z - waterViewDepth) > max(0.002, waterViewDepth * 0.00002))
            return receiver;
        anchorPosition *= waterViewDepth / max(-anchorPosition.z, 0.0001);
        vec3 worldNormal;
        float unusedFog;
        unpackWaterLayerNormalFog(layer.g / layer.b, worldNormal, unusedFog);
        anchorNormal = normalize(rotateWorldToView(worldNormal));
        #else
        return receiver;
        #endif
    } else {
        if (!isSceneInfoWater(anchorInfo)) return receiver;
        anchorDepth = sampleReflectionTexture(depthtex0, anchorUV).r;
        if (anchorDepth <= 0.0 || anchorDepth >= 1.0) return receiver;
        anchorPosition = reconstructViewPosition(anchorUV, anchorDepth);
        vec3 worldNormal = sampleReflectionTexture(colortex6, anchorUV).xyz * 2.0 - 1.0;
        worldNormal *= step(vec3(1.5 / 255.0), abs(worldNormal));
        anchorNormal = normalize(rotateWorldToView(worldNormal));
    }
    if (!isReflectionReceiverSamePlane(position, normal, anchorPosition, anchorNormal))
        return receiver;
    receiver.depth = anchorDepth;
    receiver.normal = anchorNormal;
    receiver.position = anchorPosition;
    receiver.info = anchorInfo;
    return receiver;
}

#if ENABLE_PUDDLES > 0
ReflectionPixelReceiver getPuddleReflectionPixelReceiver(
    vec2 uv, float depth, vec3 normal, vec3 position, vec4 info, float wetnessAmount
) {
    ReflectionPixelReceiver receiver;
    receiver.depth = depth;
    receiver.normal = normal;
    receiver.position = position;
    receiver.info = info;
    bool covered = hasTranslucentFogMetadata(info);
    if (getEffectPixelSize() <= 1.0 || (!hasTerrainFogMetadata(info) && !covered)) return receiver;
    vec2 size = vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
    vec2 anchorUV = getEffectPixelUV(uv, size);
    vec4 anchorInfo = sampleSceneInfo(anchorUV);
    bool anchorCovered = hasTranslucentFogMetadata(anchorInfo);
    if (covered != anchorCovered || (!hasTerrainFogMetadata(anchorInfo) && !anchorCovered))
        return receiver;
    vec4 anchorEffects = sampleReflectionTexture(colortex2, anchorUV);
    float anchorMetadata = anchorEffects.a;
    if (decodeEffectPuddleMask(anchorMetadata) * wetnessAmount <= 0.12) return receiver;
    float anchorDepth = sampleReflectionTexture(depthtex0, anchorUV).r;
    if (covered) {
        float opaqueDepth = sampleReflectionTexture(depthtex1, anchorUV).r;
        if (opaqueDepth <= anchorDepth ||
            getOpaqueEffectCacheTransmission(anchorUV, anchorEffects, opaqueDepth) <= 0.0)
            return receiver;
        anchorDepth = opaqueDepth;
    }
    if (anchorDepth <= 0.0 || anchorDepth >= 1.0) return receiver;
    vec3 anchorPosition = reconstructViewPosition(anchorUV, anchorDepth);
    if (!isReflectionReceiverSamePlane(position, normal, anchorPosition, normal)) return receiver;
    receiver.depth = anchorDepth;
    receiver.position = anchorPosition;
    receiver.info = anchorInfo;
    return receiver;
}
#endif
#endif

#endif
