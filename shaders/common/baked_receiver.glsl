#ifndef YS_BAKED_RECEIVER_GLSL
#define YS_BAKED_RECEIVER_GLSL

// DH provides no unshaded albedo. Project the receiver spectrum onto the
// observed pigment, keeping its scene-encoded luminance (including face shade).
vec3 applyBakedReceiver(vec3 pigment, vec3 diffuse, vec3 backlight, float skyShare) {
    vec3 transmitted = getSurfaceFoliageTransmissionTint(pigment);
    vec3 projected = pigment * diffuse + transmitted * backlight;
    float value = luma(projected);
    if (value <= 1e-8) return pigment;
    return mix(pigment, projected * (luma(pigment) / value), skyShare);
}
#endif
