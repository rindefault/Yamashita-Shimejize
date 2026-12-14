#ifndef YS_EMISSIVE_DEPTH_GLSL
#define YS_EMISSIVE_DEPTH_GLSL

float getEmissiveDepthTolerance(float centerLinearDepth) {
    return mix(1.2, 8.0, smoothstep(6.0, 72.0, centerLinearDepth));
}

#endif
