#ifndef YS_SOURCE_RADIANCE_GLSL
#define YS_SOURCE_RADIANCE_GLSL

// Intrinsic source floor in the existing scene-encoded RGB domain. This is
// not additive illumination: retain stronger incident luminance and derive
// every emitted channel from the authored texture, including HDR colours.
// Call before surface fog; the same material support drives effect metadata.
vec3 getSourceRadianceFloor(vec3 litColor, vec3 rawColor, float support, float radianceFloor) {
    if (support <= 0.0) return litColor;
    vec3 source = max(rawColor, vec3(0.0));
    const vec3 lumaWeights = vec3(0.299, 0.587, 0.114);
    float scale = max(radianceFloor,
        dot(litColor, lumaWeights) / max(dot(source, lumaWeights), 0.0001));
    return mix(litColor, source * scale, support);
}

#endif
