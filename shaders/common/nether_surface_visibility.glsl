#if defined(THE_NETHER) && defined(ENABLE_FOG)

#include "/common/surface_fog.glsl"

float getNetherBackgroundVisibility(vec2 uv, float depth) {
    if (depth >= 1.0) return 0.0;
    return 1.0 - getFinalSurfaceFogAmount(reconstructViewPosition(uv, depth));
}

// Native RG accumulates visible surface weight and visual coverage via the
// exact same source-over order as scene0, including partial portals and water.
float resolveNetherFogLayers(vec2 uv, vec2 layers) {
    float weight = layers.x;
    if (layers.y < 1.0) {
        float opaqueDepth = texture2D(depthtex1, uv).r;
        weight += (1.0 - layers.y) * getNetherBackgroundVisibility(uv, opaqueDepth);
    }
    return clamp(weight, 0.0, 1.0);
}

// Zero is reserved for untouched pixels: terrain retains its texel-snapped
// fog from target7 and the clear sky needs no depth reconstruction.
float encodeNetherFogVisibility(vec2 uv, vec2 layers) {
    if (layers.y <= 0.0) return 0.0;
    return (1.0 + 254.0 * resolveNetherFogLayers(uv, layers)) / 255.0;
}

#ifdef YS_NETHER_FINAL_VISIBILITY
float getNetherSurfaceVisibility(vec2 uv, CameraSceneSample scene, vec4 info, vec2 layers) {
    if (isCameraSceneProtected(scene)) return 1.0;
    if (layers.y > 0.0) {
        #ifdef YS_CAMERA_C2_PRODUCER
            return clamp((255.0 * layers.y - 1.0) / 254.0, 0.0, 1.0);
        #else
            return resolveNetherFogLayers(uv, layers);
        #endif
    }
    if (hasSurfaceFogMetadata(info)) return 1.0 - getRecordedSurfaceFog(info);
    return getNetherBackgroundVisibility(uv, scene.depth);
}
#endif
#endif
