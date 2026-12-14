#ifndef YS_SNOW_SURFACE_GLSL
#define YS_SNOW_SURFACE_GLSL

#include "/common/material_ids.glsl"

bool isSnowPuddleSurface(float encodedMaterialId, vec3 geometricWorldNormal) {
    float materialId = getDecodedMaterialId(encodedMaterialId);
    if (materialId == MATERIAL_SURFACE_SNOW) return true;
    // The snowy state does not turn the soil side/underside into snow. Use
    // the geometric face, never a relief normal or the texture's white pixels.
    return materialId == MATERIAL_SURFACE_SNOWY_GRASS_BLOCK
        && geometricWorldNormal.y > 0.5;
}

float getSnowSurfaceShadingMaterial(float decodedMaterialId) {
    // Preserve every existing grass lighting, relief and specular path. Only
    // the puddle eligibility query consumes the ORIGINAL state-specific ID.
    return decodedMaterialId == MATERIAL_SURFACE_SNOWY_GRASS_BLOCK
        ? MATERIAL_SURFACE_GRASS_BLOCK : decodedMaterialId;
}

#endif
