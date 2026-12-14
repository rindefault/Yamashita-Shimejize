#ifndef YS_END_AMBIENT_GLSL
#define YS_END_AMBIENT_GLSL

#include "/common/night_vision.glsl"

vec3 getEndAmbient(vec3 rawAmbient) {
    float nv = clamp(nightVision, 0.0, 1.0);
    vec3 endFloor = mix(vec3(0.56, 0.50, 0.68), vec3(0.95, 0.90, 1.0), nv);
    return max(rawAmbient, endFloor);
}

#endif
