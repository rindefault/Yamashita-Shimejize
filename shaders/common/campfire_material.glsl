#ifndef YS_CAMPFIRE_MATERIAL_GLSL
#define YS_CAMPFIRE_MATERIAL_GLSL

#include "/common/material_ids.glsl"

// The lightmap assigns self-light to the whole lit model. Shape only the
// reflected light on its logs. Reuse the source-radiance support so fire and
// embers retain their illumination regardless of the model's face normals.
float getCampfireBlockStrength(float materialId, float sourceStrength,
                               vec3 absolutePosition, float emissiveSupport) {
    float blockId = getDecodedMaterialId(materialId);
    if ((blockId != MATERIAL_CAMPFIRE_WARM && blockId != MATERIAL_CAMPFIRE_COOL)
        || sourceStrength <= 0.0 || emissiveSupport > 0.0) return sourceStrength;

    vec2 fromCenter = fract(absolutePosition.xz) - 0.5;
    float edgeWeight = smoothstep(0.0, 0.5, dot(fromCenter, fromCenter));
    return sourceStrength * mix(1.0, 0.65, edgeWeight);
}

#endif
