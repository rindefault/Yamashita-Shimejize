#ifndef YS_BLOOM_RESOLVE_GLSL
#define YS_BLOOM_RESOLVE_GLSL

#include "/common/effect_pixel_grid.glsl"

vec2 snapBloomResolveUV(vec2 uv) {
    vec2 resolution = vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
    return getScreenPixelUV(uv, resolution, float(BLOOM_PIXEL_SIZE));
}

vec3 readBloomTile(float lod, vec2 sourceUV, vec2 tileOffset) {
    float scale = exp2(lod);
    vec2 tileSize = vec2(1.0 / scale);
    vec2 resolution = max(vec2(viewWidth, viewHeight), vec2(1.0));
    // Match the writer's half-open bounds at physical pixel centres.
    // The last test uses its source-coordinate arithmetic for exact ties.
    vec2 first = floor(tileOffset * resolution) + 0.5;
    first += 1.0 - step(tileOffset, first / resolution);
    vec2 last = floor((tileOffset + tileSize) * resolution) + 0.5;
    last -= step(vec2(1.0), (last / resolution - tileOffset) * scale);
    if (any(lessThan(last, first))) return vec3(0.0);
    vec2 atlasUV = clamp(sourceUV / scale + tileOffset,
                         first / resolution, last / resolution);
    return max(texture2D(colortex5, atlasUV).rgb, vec3(0.0));
}

vec3 resolvePixelBloom(vec2 uv) {
    vec2 sourceUV = snapBloomResolveUV(uv);
    vec3 bloom = readBloomTile(2.0, sourceUV, vec2(0.0000, 0.0000)) * 0.38;
    bloom += readBloomTile(3.0, sourceUV, vec2(0.0000, 0.2600)) * 0.27;
    bloom += readBloomTile(4.0, sourceUV, vec2(0.1350, 0.2600)) * 0.18;
    bloom += readBloomTile(5.0, sourceUV, vec2(0.2075, 0.2600)) * 0.11;
    float weightSum = 0.94;

    #if EFFECTS_QUALITY >= 2
        bloom += readBloomTile(6.0, sourceUV, vec2(0.1350, 0.3325)) * 0.06;
        weightSum += 0.06;
    #endif
    #if EFFECTS_QUALITY >= 3
        bloom += readBloomTile(7.0, sourceUV, vec2(0.160625, 0.3325)) * 0.035;
        weightSum += 0.035;
    #endif

    return bloom / max(weightSum, 0.001);
}

#endif
