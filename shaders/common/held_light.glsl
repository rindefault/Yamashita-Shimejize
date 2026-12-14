#ifndef YS_HELD_LIGHT_GLSL
#define YS_HELD_LIGHT_GLSL

#ifdef HAND_DYNAMIC_LIGHTING
#ifdef IS_IRIS
// Iris supplies camera minus player-eye position in world-aligned coordinates.
// Unlike subtracting two absolute positions, this also survives camera wrapping.
// Iris 1.6.11 provides this but not IRIS_VERSION. Earlier Iris leaves the
// unknown uniform at zero, preserving its camera-centred compatibility path.
uniform vec3 relativeEyePosition;
uniform bool firstPersonCamera;
#endif

float getHeldLightLevel(int mainHand, int offHand) {
    float mainLevel = float(mainHand);
    float offLevel = float(offHand);
    #ifndef IS_IRIS
        if (mainLevel > 15.1 || mainLevel < 0.0) mainLevel = 0.0;
        if (offLevel > 15.1 || offLevel < 0.0) offLevel = 0.0;
    #endif
    return max(mainLevel, offLevel);
}

float getHeldLightDistance(vec3 cameraRelativePosition) {
    #ifdef IS_IRIS
        return length(cameraRelativePosition + relativeEyePosition);
    #elif defined(MC_VERSION) && MC_VERSION < 11300
        // Pre-1.13 OptiFine supplies worldPos relative to player feet; shift up to
        // chest/hand height so held-item light stays centered on the player in 1st & 3rd person.
        return length(cameraRelativePosition - vec3(0.0, 1.35, 0.0));
    #else
        // These loaders do not expose a verified player/camera displacement.
        // Preserve their old path rather than use an unbound position uniform.
        return length(cameraRelativePosition);
    #endif
}

float getHeldLightRainFloor(float sourceLightLevel) {
    #ifdef IS_IRIS
        // The first-person splash readability floor must not illuminate rain
        // around a detached F5 camera, irrespective of distance to the player.
        if (!firstPersonCamera) return 0.0;
    #endif
    return (sourceLightLevel / 15.0) * 0.22;
}
#endif

#endif
