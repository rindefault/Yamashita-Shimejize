#ifndef YS_COLOR_GRADING_GLSL
#define YS_COLOR_GRADING_GLSL

// The gbuffer uses Minecraft's existing scene-encoded colour domain. Grade it
// once after HDR effects; the display transform below explicitly decodes and
// re-encodes that domain rather than treating texture RGB as linear radiance.
#include "/common/biome_palette.glsl"
#include "/common/final_context.glsl"

vec3 preserveGradingLuminance(vec3 sourceColor, vec3 tintedColor) {
   float sourceLuma = max(luma(sourceColor), 0.0001);
   float tintedLuma = max(luma(tintedColor), 0.0001);
   return tintedColor * (sourceLuma / tintedLuma);
}

vec3 applyHighlightShoulder(vec3 sourceColor) {
   vec3 color = max(sourceColor, vec3(0.0));
   vec3 linearColor = pow(color, vec3(2.2));
   // Continuous rational shoulder: preserve dark/middle texels while giving
   // bright clouds, reflections and emission room to roll smoothly into white.
   // At the default, encoded 0.18/0.50 map to about 0.18/0.495. There is no
   // threshold seam and no independent second exposure in the bloom passes.
   // Change the shoulder shape, not the display-white ceiling. Every setting
   // tends to 1.0; multiplying the old denominator by strength dimmed white.
   const float rolloff = 2.0 / TONEMAP_SHOULDER;
   vec3 shoulder = pow(vec3(1.0) + pow(linearColor, vec3(rolloff)),
                       vec3(1.0 / rolloff));
   vec3 mapped = linearColor / shoulder;
   return pow(clamp(mapped, vec3(0.0), vec3(1.0)), vec3(1.0 / 2.2));
}

vec3 applySaturationAndVibrance(vec3 color) {
   float luminance = luma(color);
   float colorMax = max(max(color.r, color.g), color.b);
   float colorMin = min(min(color.r, color.g), color.b);
   float chroma = (colorMax - colorMin) / max(colorMax, 0.0001);
   float highlightProtection = 1.0 - smoothstep(0.65, 1.15, luminance);
   float mutedBoost = 1.0 + VIBRANCE * (1.0 - clamp(chroma, 0.0, 1.0))
                   * highlightProtection;
   return mix(vec3(luminance), color, max(SATURATION * mutedBoost, 0.0));
}

vec3 applyLuminanceContrast(vec3 color) {
   float sourceLuma = max(luma(color), 0.0001);
   float targetLuma = max((sourceLuma - 0.5) * CONTRAST + 0.5
                        + BRIGHTNESS * 0.12, 0.0);
   return color * (targetLuma / sourceLuma);
}

vec3 applyColorGrade(vec3 sourceColor, float surfaceMask) {
   vec3 neutralColor = max(sourceColor, vec3(0.0));
#if ENABLE_COLOR_GRADING == 0
   // HDR-to-display compression is a pipeline requirement, not a creative
   // look, so it remains active even when the grade itself is disabled.
   return applyHighlightShoulder(neutralColor);
#else
   // Exposure is measured in stops of linear light, not gamma-encoded RGB.
   vec3 graded = neutralColor * exp2(EXPOSURE / 2.2);

   vec3 temperatureTint = vec3(1.0 + TEMPERATURE * 0.12,
                               1.0,
                               1.0 - TEMPERATURE * 0.12);
   vec3 greenMagentaTint = vec3(1.0 + TINT * 0.040,
                                1.0 - TINT * 0.065,
                                1.0 + TINT * 0.040);
   graded *= temperatureTint * greenMagentaTint;

#ifdef YS_FINAL_CONTEXT_ACTIVE
   vec3 biomeTinted = preserveGradingLuminance(graded, graded * getFinalBiomePaletteTint());
#else
   vec3 biomeTinted = preserveGradingLuminance(graded, graded * getBiomePaletteTint());
#endif
   graded = mix(graded, biomeTinted,
                BIOME_COLOR_STRENGTH * clamp(surfaceMask, 0.0, 1.0));
   vec3 displayed = applyHighlightShoulder(
      mix(neutralColor, max(graded, vec3(0.0)), COLOR_GRADE_STRENGTH));
   vec3 styled = applyLuminanceContrast(applySaturationAndVibrance(displayed));
   return max(mix(displayed, styled, COLOR_GRADE_STRENGTH), vec3(0.0));
#endif
}

vec3 applyPalettePosterization(
   vec3 sourceColor,
   float bandCount,
   float dither
) {
   vec3 safeColor = clamp(sourceColor, 0.0, 1.0);
   float intervals = max(bandCount - 1.0, 1.0);
   // Exactly N display-space levels PER CHANNEL, including black and white.
   // No luminance-only quantizer or mixing with unquantized colour afterwards.
   // All channels share one ordered threshold, so neutral greys stay neutral.
   return floor(safeColor * intervals + clamp(dither, 0.0, 0.9999)) / intervals;
}

#endif
