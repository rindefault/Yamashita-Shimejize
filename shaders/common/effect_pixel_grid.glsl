#ifndef YS_EFFECT_PIXEL_GRID_GLSL
#define YS_EFFECT_PIXEL_GRID_GLSL

// Heat and reflected detail share the final dither's physical cell size and
// origin, not its rank. Bloom keeps an independent, usually coarser footprint.
// Atlas-anchored surface lighting and world-space effects are unchanged.
float getEffectPixelSize() {
    return max(float(DITHER_PIXEL_SIZE), 1.0);
}

vec2 getEffectPixelCell(vec2 screenPixel) {
    return floor(screenPixel / getEffectPixelSize());
}

vec2 getScreenPixelCenter(vec2 screenPixel, vec2 resolution, float pixelSize) {
    vec2 size = max(resolution, vec2(1.0));
    float cellSize = max(pixelSize, 1.0);
    vec2 cell = floor(screenPixel / cellSize);
    // Always select a real raster texel, including even-sized cells and the
    // partial cell at a viewport edge. RGB and metadata may share this UV.
    vec2 pixel = floor((cell + 0.5) * cellSize);
    return clamp(pixel, vec2(0.0), size - 1.0) + 0.5;
}

vec2 getScreenPixelUV(vec2 uv, vec2 resolution, float pixelSize) {
    vec2 size = max(resolution, vec2(1.0));
    return getScreenPixelCenter(uv * size, size, pixelSize) / size;
}

vec2 getEffectPixelCenter(vec2 screenPixel, vec2 resolution) {
    return getScreenPixelCenter(screenPixel, resolution, getEffectPixelSize());
}

vec2 getEffectPixelUV(vec2 uv, vec2 resolution) {
    return getScreenPixelUV(uv, resolution, getEffectPixelSize());
}

#endif
