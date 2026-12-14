#ifndef YS_TORCH_MATERIAL_GLSL
#define YS_TORCH_MATERIAL_GLSL

#include "/common/material_ids.glsl"
#include "/common/block_lighting.glsl"
#include "/common/source_radiance.glsl"

// x = non-emissive shaft, y = fire. This is an explicit torch material, not
// automatic emission for bright wood/stone, lantern metal or coloured candles.
vec2 getTorchSurfaceResponse(float materialId, vec3 rawColor, float alpha) {
    materialId = getDecodedMaterialId(materialId);
    bool warm = materialId == MATERIAL_TORCH_WARM;
    bool cool = materialId == MATERIAL_TORCH_COOL;
    bool green = materialId == MATERIAL_TORCH_GREEN;
    bool red = materialId == MATERIAL_HOT_RED_SMALL;
    if (!(warm || cool || green || red) || alpha < 0.1) return vec2(0.0);

    vec3 source = clamp(rawColor, vec3(0.0), vec3(1.0));
    // White-hot centres have no chroma. A warm-ratio-only mask incorrectly
    // removed those while admitting the much darker brown wooden shaft.
    float core = smoothstep(0.82, 0.96, min(source.r, min(source.g, source.b)));
    if (warm) core = max(core, smoothstep(0.72, 0.95, source.r));
    if (cool) {
        float cyan = max(source.g, source.b);
        core = max(core, smoothstep(0.08, 0.28, cyan - source.r)
                      * smoothstep(0.30, 0.60, cyan));
    }
    if (green) {
        core = max(core, smoothstep(0.06, 0.18, source.g - max(source.r, source.b))
                      * smoothstep(0.30, 0.50, source.g));
    }
    if (red) core = max(core, smoothstep(0.64, 0.68, source.r));
    return vec2(1.0 - core, core);
}

// x = received block-light level, y = the torch's own surface light. The
// lightmap reports one self-lit value over the whole model; replace that
// value on wood with a face-local ramp towards the flame. Atlas-relative UV
// follows wall-torch rotations and resource resolutions, unlike world height.
// This is reflected surface light, never a second heat/bloom emitter.
vec2 getTorchMaterialLight(float blockStrength, vec2 surfaceResponse,
                           float localY, float faceHalfHeight, vec3 worldGeometricNormal) {
    if (surfaceResponse.x <= 0.0 || faceHalfHeight <= 0.000001)
        return vec2(blockStrength, 0.0);
    float faceV = clamp(0.5 + 0.5 * localY / faceHalfHeight, 0.0, 1.0);
    // Vanilla wall torches rotate by 22.5 degrees: sides stay below |Ny|=.5,
    // caps stay above it. A bottom face's UV runs across wood, not up a shaft.
    float sideMask = 1.0 - step(0.5, abs(worldGeometricNormal.y));
    // Keep weaker torch variants dimmer, and preserve zero source strength.
    // The standard torch supplies level 14; nearby stronger light may raise
    // this surface up to, but never above, the standard self-light ramp.
    float selfLightScale = clamp(blockStrength * (15.0 / 14.0), 0.0, 1.0);
    float shaftStrength = mix(0.70, 1.0,
        smoothstep(0.30, 0.85, 1.0 - faceV) * sideMask) * selfLightScale;
    return vec2(mix(blockStrength, shaftStrength, surfaceResponse.x),
                shaftStrength * surfaceResponse.x);
}

vec3 getTorchShaftLighting(float selfStrength) {
    // The flame illuminates its own shaft in daylight too. Keep this local
    // material response out of the outdoor adaptation applied to surroundings.
    // A second held source can still illuminate the model more strongly.
    if (selfStrength <= 0.0) return vec3(0.0);
    return mix(TORCH_OUTER_COLOR, TORCH_COLOR, selfStrength)
         * getBlockLightIntensity(selfStrength);
}

vec3 getTorchSourceRadiance(vec3 litColor, vec3 rawColor, float fireMask, float skyLightUV) {
    // Fire emits outdoors as well as in a cave, independently of the daylight
    // adaptation applied to light received by surrounding surfaces.
    // Scene colours are the existing display-encoded RGB, not linear watts.
    // Match the lantern insert's 1.75 source floor: a white texel reaches
    // about .982 after the default shoulder, before its small-area bloom.
    // This is not an extra additive lamp. Preserve greater incoming luminance,
    // but derive all channels from the authored texture, not TORCH_COLOR.
    return getSourceRadianceFloor(litColor, rawColor, fireMask, 1.75);
}

vec2 getTorchMaterialEffects(vec2 originalEffects, vec2 surfaceResponse,
                             float heatStrength, float emissionStrength, float skyLightUV) {
    float torchMask = surfaceResponse.x + surfaceResponse.y;
    float weight = torchMask;
    if (weight <= 0.0) return originalEffects;
    // Use the SAME fire support as the source radiance. The shaft is not a
    // second bloom/coloured-light emitter; the white/yellow core must be one.
    vec2 fireEffects = vec2(heatStrength, emissionStrength) * surfaceResponse.y;
    return mix(originalEffects, clamp(fireEffects, vec2(0.0), vec2(1.0)), weight);
}

#endif
