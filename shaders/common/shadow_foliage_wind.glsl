#ifndef YS_SHADOW_FOLIAGE_WIND_GLSL
#define YS_SHADOW_FOLIAGE_WIND_GLSL

#include "/common/foliage_wind_phase.glsl"

// Recover the local lightmap at the same atlas-texel centre as magnified view
// foliage. The inverse only changes coordinate basis; unlike the view's
// antialiasing fade it never uses shadow-camera magnification as wind strength.
// Local UV derivatives exclude a large atlas origin before interpolation.
float getShadowFoliageSkyAmount(vec2 baseUV, vec2 texSize,
                               vec2 localDx, vec2 localDy,
                               float skyDx, float skyDy) {
    vec2 texelPosition = baseUV * texSize;
    vec2 texelDelta = floor(texelPosition) + 0.5 - texelPosition;
    vec2 texelDx = localDx * texSize;
    vec2 texelDy = localDy * texSize;
    float determinant = texelDx.x * texelDy.y - texelDy.x * texelDx.y;
    float axisProduct = dot(texelDx, texelDx) * dot(texelDy, texelDy);
    float skyUV = shadowFoliageSkyUV;
    if (axisProduct >= 1e-30 && determinant * determinant > axisProduct * 1e-8) {
        vec2 texelOffset = vec2(
            texelDelta.x * texelDy.y - texelDelta.y * texelDy.x,
            texelDelta.y * texelDx.x - texelDelta.x * texelDx.y) / determinant;
        skyUV += clamp(skyDx * texelOffset.x + skyDy * texelOffset.y, -1.0, 1.0);
    }
    return (clamp(skyUV, 0.0, 1.0) - 0.03125) * (16.0 / 15.0);
}

vec2 getShadowFoliageWindUV(vec2 baseUV, vec2 localDx, vec2 localDy,
                           float skyDx, float skyDy,
                           vec2 worldPosXZ, vec2 worldDx, vec2 worldDy,
                           float rainAmount) {
    if (shadowCutoutMask <= 0.5) return baseUV;
    vec2 texSize = max(vec2(atlasSize), vec2(1.0));
    if (min(texSize.x, texSize.y) <= 1.0) return baseUV;
    vec4 spriteTexels = floor(shadowFoliageSpriteBounds * texSize.xyxy + 0.5);
    vec2 spriteSize = spriteTexels.zw - spriteTexels.xy;
    if (min(spriteSize.x, spriteSize.y) <= 0.0) return baseUV;
    float surfaceSkyAmount = getShadowFoliageSkyAmount(baseUV, texSize,
        localDx, localDy, skyDx, skyDy);
    #ifdef YS_FOLIAGE_AT_MIDBLOCK
    vec2 quadWorldXZ = worldPosXZ;
    #else
    vec2 quadWorldXZ = snapFoliageGustWorldXZ(baseUV, texSize, spriteTexels,
                                              localDx, localDy,
                                              worldPosXZ, worldDx, worldDy);
    #endif
    float shift = getFoliageWindShift(baseUV, texSize, spriteTexels,
                                     surfaceSkyAmount, frameTimeCounter,
                                     quadWorldXZ, rainAmount);
    // Same shifted atlas texel as the fully magnified visible path. Fixed LOD0
    // coverage cannot share the view's distance fade without camera-driven
    // shadow changes. Centering also prevents shifted rows from blending alpha.
    vec2 shifted = clamp(baseUV * texSize + vec2(shift, 0.0),
        spriteTexels.xy + 0.5, spriteTexels.zw - 0.5) / texSize;
    return (floor(shifted * texSize) + 0.5) / texSize;
}

#endif
