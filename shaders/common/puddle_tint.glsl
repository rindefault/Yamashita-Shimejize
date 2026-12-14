#ifndef YS_PUDDLE_TINT_GLSL
#define YS_PUDDLE_TINT_GLSL

// Scene-encoded material colour before foreground clouds or opacity mixing.
vec3 getPuddleBaseTint() {
    float waterBright = clamp(WATER_BRIGHTNESS, 0.0, 1.0);
    float waterBlue = mix(1.0, 1.55, clamp(WATER_B - 1.0, 0.0, 1.0));
    vec3 tint = mix(FOG_COLOR, SKY_COLOR, 0.38);
    tint = mix(tint, vec3(0.10, 0.16, 0.24 * waterBlue), 0.34);
    tint *= mix(0.52, 0.92, waterBright);
    return tint;
}

#endif
