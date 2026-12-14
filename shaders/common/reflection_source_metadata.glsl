#ifndef YS_REFLECTION_SOURCE_METADATA_GLSL
#define YS_REFLECTION_SOURCE_METADATA_GLSL

// Opaque terrain publishes a geometric (not normal-map) axis in colortex7.y.
// Values are divided by eight to survive its normalized 8-bit attachment.
// Zero means no known axis. Never infer a face from neighbouring depth layers.
float encodeReflectionSourceAxis(vec3 normalWorld) {
    vec3 axis = abs(normalWorld);
    if (axis.x > 0.9999 && max(axis.y, axis.z) < 0.0001)
        return (normalWorld.x > 0.0 ? 1.0 : 2.0) / 8.0;
    if (axis.y > 0.9999 && max(axis.x, axis.z) < 0.0001)
        return (normalWorld.y > 0.0 ? 3.0 : 4.0) / 8.0;
    if (axis.z > 0.9999 && max(axis.x, axis.y) < 0.0001)
        return (normalWorld.z > 0.0 ? 5.0 : 6.0) / 8.0;
    return 0.0;
}

// Active capture stores only coverage 0/1 in colortex5.a.
float decodeReflectionSourceCoverage(float tag) {
    return step(0.5, tag);
}

#endif
