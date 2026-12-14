#ifndef YS_VOLUME_DEPTH_GLSL
#define YS_VOLUME_DEPTH_GLSL

// Store the length of air/water that was actually integrated, not the depth
// of geometry beyond that interval. Two distant leaves and a sky gap can end
// at different scene depths yet contain exactly the same foreground volume.
float getVolumeIntegrationLength(float viewDistance) {
    if (isEyeInWater == 1)
        return min(viewDistance, min(max(far, 1.0), 64.0));
    return min(viewDistance, min(shadowDistance * 0.82, 112.0));
}

#endif
