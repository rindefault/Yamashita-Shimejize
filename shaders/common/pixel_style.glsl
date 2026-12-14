#ifndef YS_PIXEL_STYLE_GLSL
#define YS_PIXEL_STYLE_GLSL

// Display dithering has ONE viewport-anchored grid, independent of the grids
// used to render clouds, bloom, water or quarter-resolution light. Effects
// carry continuous radiance and a weight until final colour quantization.
// Aurora keeps world-plane blocks but no baked Bayer sample phase: reflections,
// chroma and DoF never move an extra screen-dither grid stored in the sky.
float getPixelOrderedThreshold(vec2 cell) {
    vec2 p = mod(floor(cell), 4.0);
    vec2 low = mod(p, 2.0);
    vec2 high = floor(p * 0.5);
    float a = mod(low.x + low.y, 2.0) * 2.0 + low.y;
    float b = mod(high.x + high.y, 2.0) * 2.0 + high.y;
    return (a * 4.0 + b + 0.5) / 16.0;
}

float getPixelDitherThreshold(vec2 cell, float strength) {
    return mix(0.5, getPixelOrderedThreshold(cell), clamp(strength, 0.0, 1.0));
}

float getViewportDitherThreshold(vec2 screenPosition, float strength) {
    return getPixelDitherThreshold(screenPosition / float(DITHER_PIXEL_SIZE), strength);
}

float getEffectDitherWeight(vec3 radiance, float strength) {
    float peak = max(max(radiance.r, radiance.g), radiance.b);
    return smoothstep(0.001, 0.045, peak) * clamp(strength, 0.0, 1.0);
}

// Fragment callers pass the screen coordinate explicitly: this library also
// remains legal in shared vertex-stage atmosphere code.
// Radiance AND optical opacity stay continuous even with scene posterization
// disabled. The final pass still owns the selective effect-only dither then.
float getStyledFogAmount(float amount, vec2 screenPosition) {
    return clamp(amount, 0.0, 1.0);
}

vec3 getStyledAtmosphereColor(vec3 color, vec2 screenPosition) {
    return max(color, vec3(0.0));
}

#endif
