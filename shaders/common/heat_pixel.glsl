#ifndef YS_HEAT_PIXEL_GLSL
#define YS_HEAT_PIXEL_GLSL

#include "/common/pixel_style.glsl"
#include "/common/effect_pixel_grid.glsl"

float getHeatPixelRank(vec2 screenPixel) {
    // One choice per effect cell, with the same size/origin as final dithering.
    // Keep the decorrelated rank pair: weak fractional movement must not be
    // cancelled by final colour rounding, or acquire random frame jitter.
    vec2 cell = getEffectPixelCell(screenPixel);
    float fineRank = getPixelOrderedThreshold(cell);
    float coarseRank = getPixelOrderedThreshold(floor(cell * 0.25));
    return fract(fineRank + coarseRank - 0.03125);
}

vec2 getHeatPixelCorner(vec2 phase, vec2 screenPixel) {
    // Reconstruct fractional refraction as ordered coverage of exact texels,
    // not blended RGB. This stationary rank selects a source coordinate;
    // it does not quantize colour again or change with frame time.
    vec2 fraction = clamp(phase, 0.0, 1.0);
    float rank = getHeatPixelRank(screenPixel);
    float lowerRow = 1.0 - fraction.y;
    float c00 = (1.0 - fraction.x) * lowerRow;
    float c01 = lowerRow + (1.0 - fraction.x) * fraction.y;
    // One CDF for the four bilinear probabilities. Rounding X and Y with
    // the same rank instead would never select 01/10 at phase (0.5, 0.5).
    if (rank < c00) return vec2(0.0, 0.0);
    if (rank < lowerRow) return vec2(1.0, 0.0);
    if (rank < c01) return vec2(0.0, 1.0);
    return vec2(1.0, 1.0);
}

#endif
