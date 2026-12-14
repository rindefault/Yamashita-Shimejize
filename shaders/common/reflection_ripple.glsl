#ifndef YS_REFLECTION_RIPPLE_GLSL
#define YS_REFLECTION_RIPPLE_GLSL

#include "/common/effect_pixel_grid.glsl"

vec2 getReflectionRipplePixels(vec2 screenPixel, float time, float rainAmount) {
    // Restore the pack's short, horizontal pixel rows. The previous pair of
    // seven-block world-space waves looked like broad smooth surface swells,
    // even though their final displacement was rounded to whole pixels.
    float storm = clamp(rainAmount, 0.0, 1.0);
    float row = getEffectPixelCell(screenPixel).y;
    float rowPhase = fract(row * 0.381966);
    float waveRate = mix(14.0, 26.0, storm);
    float waveTime = floor(time * waveRate) / waveRate;
    float waveA = sin(row * 0.42 + waveTime * 2.2 + rowPhase * 6.28318530718);
    float waveB = sin(row * 0.97 - waveTime * 1.6 + rowPhase * 4.1);
    float horizontalWave = 0.7 * waveA + 0.3 * waveB;

    if (storm > 0.001) {
        // Broad motion is reserved for rain, with the same stepped clock as
        // the fine rows. There is no random per-frame colour/jitter layer.
        float swellA = sin(row * 0.085 + waveTime * 0.95);
        float swellB = sin(row * 0.048 - waveTime * 0.62 + rowPhase * 1.7);
        float stormSwell = 0.65 * swellA + 0.35 * swellB;
        horizontalWave = mix(horizontalWave,
            horizontalWave * 0.50 + stormSwell * 1.05, storm);
    }

    // Keep the existing 4-to-8-pixel amplitude and zero-strength behaviour.
    // This changes only the reflected image, never depth, geometry or normals.
    float shift = clamp(horizontalWave, -1.0, 1.0)
                * mix(4.0, 8.0, storm) * WATER_WAVE_SIZE;
    return vec2(floor(shift + 0.5), 0.0);
}

#endif
