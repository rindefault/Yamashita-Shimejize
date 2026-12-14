#ifndef YS_WATER_OPACITY_GLSL
#define YS_WATER_OPACITY_GLSL

// Vanilla water_still.png uniform alpha (180/255) and mean luma (0.6945).
// DH 2.3.4-b 4-bit packing inflates 180 -> ((180>>4)<<4)|15 = 191/255 (0.7490).
const float WATER_MEAN_ALPHA = 180.0 / 255.0;
const float WATER_MEAN_LUMA = 0.6945;

float getWaterOpacity(float alpha, float fog) {
    return mix(alpha, 1.0, smoothstep(0.58, 1.0, fog));
}

#endif
