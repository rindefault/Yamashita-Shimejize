#ifndef YS_DAYLIGHT_BALANCE_GLSL
#define YS_DAYLIGHT_BALANCE_GLSL

#include "/common/noon_lighting.glsl"

// Rebalance direct and diffuse daylight above the low-sun palette. Weather
// retains its existing overcast balance; moonlight and twilight are untouched.
float getClearDaylightWeight(float solarHeight, float weatherAmount) {
    return smoothstep(0.25, 0.60, solarHeight)
         * (1.0 - clamp(weatherAmount, 0.0, 1.0));
}

vec3 getBalancedDirectColor(vec3 color, float daylightBalance, float highSunBalance) {
    return color * mix(1.0, 0.78, daylightBalance) * mix(1.0, 0.74, highSunBalance);
}
#endif
