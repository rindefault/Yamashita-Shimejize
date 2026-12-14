#ifndef YS_LAVA_FRAME_VSH
#define YS_LAVA_FRAME_VSH

#if defined(YS_GLSL_MODERN) || defined(YS_TEXTURE_GRAD_ARB)
vec4 sampleLavaLod(sampler2D atlas, vec2 uv, float lod) {
    #ifdef YS_GLSL_MODERN
    return textureLod(atlas, uv, lod);
    #else
    return texture2DLod(atlas, uv, lod);
    #endif
}
#endif

// Whole quads of a still lava pool share one animated atlas frame. Estimate
// its large-scale brightness at the vertices; individual texels keep their
// hue and flow detail. A rotated or partial fluid UV is not a sprite extent.
float getLavaFrameGain(sampler2D atlas, vec2 uv, vec2 midUV, vec3 faceNormal, ivec2 atlasDimensions) {
    #if !defined(YS_GLSL_MODERN) && !defined(YS_TEXTURE_GRAD_ARB)
    return 1.0;
    #else
    if (faceNormal.y < 0.99) return 1.0;
    vec2 atlasPixels = vec2(atlasDimensions);
    vec2 size = abs(uv - midUV) * (2.0 * atlasPixels);
    float level = floor(log2(max(size.x, 1.0)) + 0.5);
    float side = exp2(level);
    if (side < 8.0 || any(greaterThan(abs(size - side), vec2(0.6)))) return 1.0;
    vec2 center = midUV * atlasPixels;
    vec2 tileCenter = (floor(center / side) + 0.5) * side;
    if (any(greaterThan(abs(center - tileCenter), vec2(0.25)))) return 1.0;

    vec2 quarter = vec2(0.25 * side) / atlasPixels;
    vec2 middle = tileCenter / atlasPixels;
    float lod = level - 1.0;
    // Without enough mip levels these taps cover only part of the sprite;
    // keep noisy local samples from setting the whole pool's brightness.
    float confidence = 0.65;
    #ifdef MC_MIPMAP_LEVEL
    if (float(MC_MIPMAP_LEVEL) >= lod) confidence = 1.0;
    else if (side > 16.0) return 1.0;
    #else
    if (side > 16.0) return 1.0;
    #endif
    vec3 mean = 0.25 * (sampleLavaLod(atlas, middle - quarter, lod).rgb
                      + sampleLavaLod(atlas, middle + vec2(quarter.x, -quarter.y), lod).rgb
                      + sampleLavaLod(atlas, middle + vec2(-quarter.x, quarter.y), lod).rgb
                      + sampleLavaLod(atlas, middle + quarter, lod).rgb);
    // In orange lava, red carries the stable energy while green controls
    // most visible lightness. Preserve a pack's distinct palette outside
    // this small orange interval. Black and grey sources are identities.
    float red = max(mean.r, 0.0001);
    float greenRatio = mean.g / red;
    float warm = smoothstep(0.26, 0.38, greenRatio) * (1.0 - smoothstep(0.52, 0.65, greenRatio))
               * (1.0 - smoothstep(0.18, 0.32, mean.b / red));
    return mix(1.0, clamp(0.44 / max(greenRatio, 0.001), 0.82, 1.18), warm * confidence);
    #endif
}

#endif
