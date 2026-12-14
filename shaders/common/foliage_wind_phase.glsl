#ifndef YS_FOLIAGE_WIND_PHASE_GLSL
#define YS_FOLIAGE_WIND_PHASE_GLSL

// Legacy fallback (< 1.17 without at_midBlock): project a foliage fragment to
// its sprite centre in world XZ using the UV-to-world Jacobian without harsh
// half-block floor() quantization that would flip on random grass offsets.
vec2 snapFoliageGustWorldXZ(vec2 baseUV, vec2 texSize, vec4 spriteTexels,
                            vec2 localDx, vec2 localDy,
                            vec2 worldPosXZ, vec2 worldDx, vec2 worldDy) {
    vec2 spriteDelta = 0.5 * (spriteTexels.xy + spriteTexels.zw) - baseUV * texSize;
    vec2 texelDx = localDx * texSize;
    vec2 texelDy = localDy * texSize;
    float determinant = texelDx.x * texelDy.y - texelDy.x * texelDx.y;
    float axisProduct = dot(texelDx, texelDx) * dot(texelDy, texelDy);
    vec2 centerXZ = worldPosXZ;
    if (axisProduct >= 1e-30 && determinant * determinant > axisProduct * 1e-8) {
        vec2 screenOffset = vec2(
            spriteDelta.x * texelDy.y - spriteDelta.y * texelDy.x,
            spriteDelta.y * texelDx.x - spriteDelta.x * texelDx.y) / determinant;
        vec2 worldOffset = clamp(worldDx * screenOffset.x + worldDy * screenOffset.y,
                                 vec2(-0.75), vec2(0.75));
        centerXZ += worldOffset;
    }
    return centerXZ;
}

// Sprite-local, integer-texel animation shared by visible colour/coverage and
// shadow coverage. Coherent world-space gusts and rain amplification stay
// strictly locked between visible terrain and shadow casters; projection and
// filter footprints belong to callers, never to the wave.
float getFoliageWindShift(vec2 baseUV, vec2 texSize, vec4 spriteTexels,
                          float surfaceSkyAmount, float windTime,
                          vec2 worldPosXZ, float rainAmount) {
    float exposure = smoothstep(0.08, 0.40, clamp(surfaceSkyAmount, 0.0, 1.0));
    float shift = 0.0;
    if (exposure > 0.0) {
        vec2 localTexel = baseUV * texSize - spriteTexels.xy;
        float row = floor(localTexel.y / max(float(FOLIAGE_WIND_RES) * 0.125, 1.0));
        float spritePhase = dot(spriteTexels.xy, vec2(0.031, 0.073));
        float rainBlend = clamp(rainAmount, 0.0, 1.0);
        // Keep all time frequencies strictly constant so changing rainStrength
        // never multiplies accumulated windTime phase and causes violent shaking.
        float calmGust = dot(worldPosXZ, vec2(0.19, 0.13)) - windTime * 1.15;
        float stormGust = dot(worldPosXZ, vec2(0.24, 0.17)) - windTime * 1.85;
        float gustEnvelope = 0.65 + 0.35 * sin(dot(worldPosXZ, vec2(0.055, -0.042)) - windTime * 0.42);
        float baseWave = sin(row * 0.16 + windTime * 0.84 + spritePhase + 0.40 * sin(calmGust));
        float calmPush = 0.50 * sin(calmGust + row * 0.10) * gustEnvelope;
        float stormPush = 0.62 * sin(stormGust + row * 0.12) * gustEnvelope;
        float gustPush = mix(calmPush, stormPush, rainBlend);
        float motion = (baseWave * 0.72 + gustPush) * (1.0 + rainBlend * 0.40);
        shift = clamp(floor(motion * exposure * 1.8 + 0.5), -1.0, 1.0);
    }
    return shift;
}

#endif
