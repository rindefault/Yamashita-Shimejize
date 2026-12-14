#ifndef YS_BLINDNESS_FOG_GLSL
#define YS_BLINDNESS_FOG_GLSL

#ifndef YS_VOXY_PATCH
uniform float blindness;
#if defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11900
uniform float darknessFactor;
#endif
#endif

float getActiveDarknessFactor() {
#if defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11900
    return clamp(darknessFactor, 0.0, 1.0);
#else
    return 0.0;
#endif
}

float getBlindnessDarknessStrength() {
    return clamp(max(blindness, getActiveDarknessFactor()), 0.0, 1.0);
}

float getBlindnessFogFactor(float dist) {
    float activeDark = getActiveDarknessFactor();
    float blind = clamp(blindness, 0.0, 1.0);
    float blindFog = blind > 0.001 ? smoothstep(1.25, 5.0, dist) * blind : 0.0;
    float darkFog = activeDark > 0.001 ? smoothstep(3.0, 15.0, dist) * activeDark : 0.0;
    return clamp(max(blindFog, darkFog), 0.0, 1.0);
}

vec3 applyBlindnessFog(vec3 color, float dist) {
    float bf = getBlindnessFogFactor(dist);
    return color * (1.0 - bf);
}

#endif
