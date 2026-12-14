#ifndef YS_NIGHT_VISION_GLSL
#define YS_NIGHT_VISION_GLSL

#ifndef YS_VOXY_PATCH
uniform float nightVision;
#endif

vec3 applyNightVisionLift(vec3 illum) {
    float nv = clamp(nightVision, 0.0, 1.0);
    if (nv <= 0.0) return illum;
    return max(illum, vec3(0.42, 0.44, 0.50) * nv);
}

#endif
