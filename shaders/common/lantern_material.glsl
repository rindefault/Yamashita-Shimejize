#ifndef YS_LANTERN_MATERIAL_GLSL
#define YS_LANTERN_MATERIAL_GLSL

#include "/common/material_ids.glsl"
#include "/common/source_radiance.glsl"

// x = explicit lantern material, y = luminous insert. Never infer emission
// from the brightness of an arbitrary block. The same support drives the
// source surface and bloom, including the insert's neutral white-hot texels.
vec2 getLanternSurfaceResponse(float materialId, vec3 rawColor, float alpha) {
    materialId = getDecodedMaterialId(materialId);
    bool warm = materialId == MATERIAL_LANTERN_WARM;
    bool cool = materialId == MATERIAL_LANTERN_COOL;
    bool green = materialId == MATERIAL_LANTERN_GREEN;
    if (!(warm || cool || green) || alpha < 0.1) return vec2(0.0);

    vec3 source = clamp(rawColor, vec3(0.0), vec3(1.0));
    float core = smoothstep(0.65, 0.85, min(source.r, min(source.g, source.b)));
    if (warm) {
        core = max(core, smoothstep(0.06, 0.20, source.r - source.b)
                      * smoothstep(0.60, 0.90, source.r));
    }
    if (cool) {
        float cyan = max(source.g, source.b);
        core = max(core, smoothstep(0.16, 0.38, cyan - source.r)
                      * smoothstep(0.20, 0.60, cyan));
    }
    if (green) {
        // Oxidised/weathered copper itself is green. Its strongest authored
        // green dominance is 43/255, below the dim insert's 53/255.
        core = max(core, smoothstep(0.17, 0.205, source.g - max(source.r, source.b)));
    }
    return vec2(1.0, core);
}

vec3 getLanternSourceRadiance(vec3 litColor, vec3 rawColor, float core) {
    // Existing scene units are display-encoded RGB. This is an intrinsic
    // 1.75x source floor, not additive local light or a second colour tint.
    // At white it is 3.43 relative linear units and about .982 after the
    // default neutral shoulder, before bloom. Brighter incident light is
    // retained; the authored RGB hue supplies every emitted channel.
    return getSourceRadianceFloor(litColor, rawColor, core, 1.75);
}

vec2 getLanternMaterialEffects(vec2 originalEffects, vec2 surfaceResponse,
                               float heatStrength, float emissionStrength) {
    if (surfaceResponse.x <= 0.0) return originalEffects;
    return clamp(vec2(heatStrength, emissionStrength) * surfaceResponse.y, vec2(0.0), vec2(1.0));
}

#endif
