#ifndef YS_SURFACE_AMBIENT_OCCLUSION_GLSL
#define YS_SURFACE_AMBIENT_OCCLUSION_GLSL

float getSurfaceAmbientOcclusion(float rawOcclusion, float foliageAmount,
                                float decodedMaterialId) {
    float occlusion = clamp(rawOcclusion, 0.0, 1.0);
    // Thin grass/flower cards retain their established noon-lighting lift.
    // Leaf cubes instead retain most of the mesh's existing contact shading;
    // the blade floor erased 72% of their AO contrast when direct light faded.
    // An unoccluded vertex remains exactly1. This creates no new screen-space
    // AO, changes no coverage and cannot infer contacts absent from the mesh.
    float foliageFloor = decodedMaterialId == 10061.0 ? 0.12 : 0.72;
    return mix(occlusion, mix(foliageFloor, 1.0, occlusion), foliageAmount);
}

#endif
