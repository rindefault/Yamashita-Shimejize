#ifndef YS_FOLIAGE_WIND_GLSL
#define YS_FOLIAGE_WIND_GLSL

#include "/common/texture_grad_capabilities.glsl"

#if PIXEL_FOLIAGE_WIND > 0 && (defined(YS_GLSL_MODERN) || defined(YS_TEXTURE_GRAD_ARB))
#include "/common/foliage_wind_phase.glsl"
#endif

varying vec4 foliageSpriteBounds;
#ifdef YS_FOLIAGE_AT_MIDBLOCK
varying vec2 foliageGustXZ;
#endif

vec2 getFoliageWindUV(vec2 baseUV, float surfaceSkyAmount, vec2 worldPosXZ, float rainAmount) {
#if PIXEL_FOLIAGE_WIND <= 0 || (!defined(YS_GLSL_MODERN) && !defined(YS_TEXTURE_GRAD_ARB))
    // Without explicit gradients an animated UV would select false mip levels.
    // Keep the original texture on that old-hardware path.
    return baseUV;
#else
    vec2 texSize = max(vec2(atlasSize), vec2(1.0));
    vec2 baseUvDx = dFdx(baseUV);
    vec2 baseUvDy = dFdy(baseUV);
    #ifndef YS_FOLIAGE_AT_MIDBLOCK
    vec2 worldDx = dFdx(worldPosXZ);
    vec2 worldDy = dFdy(worldPosXZ);
    #endif
    vec2 baseDx = baseUvDx * texSize;
    vec2 baseDy = baseUvDy * texSize;
    float footprint = max(length(baseDx), length(baseDy));
    if (foliageWindMask <= 0.5) return baseUV;
    float detail = 1.0 - smoothstep(0.65, 1.5, footprint);
    // Keep wind strictly integer-texel: once minification drops detail below 0.5,
    // stop shifting cleanly rather than blending fractional sub-texel UVs.
    if (detail < 0.5) return baseUV;
    // The bounds arrive as ordinary varyings on legacy GLSL. Even a constant
    // sprite corner may interpolate just below/above its integer atlas edge.
    // Round that metadata ONCE before it feeds floor/phase: flooring the raw
    // varying made neighbouring fragments choose different wind texels.
    vec4 spriteTexels = floor(foliageSpriteBounds * texSize.xyxy + 0.5);
    vec2 spriteSize = spriteTexels.zw - spriteTexels.xy;
    if (min(spriteSize.x, spriteSize.y) <= 0.0) return baseUV;

    #ifdef YS_FOLIAGE_AT_MIDBLOCK
    vec2 quadWorldXZ = foliageGustXZ;
    #else
    vec2 quadWorldXZ = snapFoliageGustWorldXZ(baseUV, texSize, spriteTexels,
                                              baseUvDx, baseUvDy,
                                              worldPosXZ, worldDx, worldDy);
    #endif
    float shift = getFoliageWindShift(baseUV, texSize, spriteTexels,
                                     surfaceSkyAmount, frameTimeCounter,
                                     quadWorldXZ, rainAmount);
    // Zero exposure skips the wave, not this clamp: atlas-edge UVs still need
    // the original stationary result while detail is resolved.
    vec2 shifted = clamp(baseUV * texSize + vec2(shift, 0.0),
        spriteTexels.xy + 0.5, spriteTexels.zw - 0.5) / texSize;
    return shifted;
#endif
}

vec4 getFoliageTexture(sampler2D tex, vec2 baseUV, vec2 sampleUV) {
    vec2 baseDx = dFdx(baseUV);
    vec2 baseDy = dFdy(baseUV);
#if defined(YS_GLSL_MODERN) || defined(YS_TEXTURE_GRAD_ARB)
    if (foliageWindMask > 0.5) {
        vec2 texSize = max(vec2(atlasSize), vec2(1.0));
        float footprint = max(length(baseDx * texSize), length(baseDy * texSize));
        // Magnified cutout colour AND coverage belong to one atlas texel.
        // Center only the lookup, never its gradients. Subpixel foliage keeps
        // continuous minification instead of using a noisy fixed-LOD mask.
        vec2 texelCenter = (floor(sampleUV * texSize) + 0.5) / texSize;
        float magnification = 1.0 - smoothstep(0.75, 1.5, footprint);
        // Hold strict texel-centre sampling whenever integer wind shift is active
        // so moving pixels never bilinearly split across neighbouring texels.
        if (any(notEqual(sampleUV, baseUV))) magnification = 1.0;
        sampleUV = mix(sampleUV, texelCenter, magnification);
    }
#endif
#ifdef YS_GLSL_MODERN
    return textureGrad(tex, sampleUV, baseDx, baseDy);
#elif defined(YS_TEXTURE_GRAD_ARB)
    return texture2DGradARB(tex, sampleUV, baseDx, baseDy);
#else
    return texture2D(tex, sampleUV);
#endif
}

#endif
