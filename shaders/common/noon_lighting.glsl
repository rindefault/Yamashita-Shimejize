#ifndef YS_NOON_LIGHTING_GLSL
#define YS_NOON_LIGHTING_GLSL

// A local clear-noon balance, not a global exposure or palette adjustment.
// Preserve low sun, night and fully overcast lighting exactly.
float getClearHighSunWeight(float solarHeight, float weatherAmount) {
    return smoothstep(0.55, 0.85, solarHeight)
         * (1.0 - clamp(weatherAmount, 0.0, 1.0));
}

#endif
