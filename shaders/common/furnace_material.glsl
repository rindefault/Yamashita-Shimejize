#ifndef YS_FURNACE_MATERIAL_GLSL
#define YS_FURNACE_MATERIAL_GLSL

#include "/common/material_ids.glsl"

// The lightmap combines nearby block sources; only the casing's response is
// reduced here. Flame radiance and the subsequent held-light maximum are separate.
float getFurnaceBlockStrength(float materialId, float sourceStrength, float emissiveSupport) {
    if (getDecodedMaterialId(materialId) != MATERIAL_HOT_WINDOW || sourceStrength <= 0.0)
        return sourceStrength;
    return sourceStrength * mix(0.94, 1.0, clamp(emissiveSupport, 0.0, 1.0));
}

#endif
