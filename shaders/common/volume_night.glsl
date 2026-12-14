#ifndef YS_VOLUME_NIGHT_GLSL
#define YS_VOLUME_NIGHT_GLSL

// Both solar integrators return zero below a solar height of -0.12. On the
// eased celestial path these midnight intervals stay below -0.14 even at
// the steepest matching rotation. The rotation is a shader-pack constant.
bool isSolarVolumeDark(float cycleAngle) {
    float halfWidth = abs(sunPathRotation) <= 60.0 ? 0.175 : 0.083;
    return abs(sunPathRotation) <= 80.0 && abs(cycleAngle - 0.75) < halfWidth;
}

bool isVolumeMediumActive(int medium) {
    if (medium == 0) return ENABLE_GODRAYS > 0 && GODRAYS_STRENGTH > 0.0;
    if (medium == 1) return ENABLE_UNDERWATER_GODRAYS > 0 && UNDERWATER_GODRAYS_STRENGTH > 0.0;
    return false;
}

#endif
