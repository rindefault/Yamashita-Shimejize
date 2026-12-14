#ifndef YS_VOLUME_COMPOSITION_GLSL
#define YS_VOLUME_COMPOSITION_GLSL

// Scene RGB is display-referred; the air cache stores linear radiance.
// An empty/disabled cache must preserve the incoming colour bit-for-bit.
vec3 addAirVolumeLight(vec3 displayRGB, vec3 linearVolume) {
    vec3 radiance = max(linearVolume, vec3(0.0));
    if (max(radiance.r, max(radiance.g, radiance.b)) <= 0.0)
        return displayRGB;
    return pow(pow(max(displayRGB, vec3(0.0)), vec3(2.2))
               + radiance, vec3(1.0 / 2.2));
}

#endif
