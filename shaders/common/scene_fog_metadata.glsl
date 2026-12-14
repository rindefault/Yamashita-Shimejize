#ifndef YS_SCENE_FOG_METADATA_GLSL
#define YS_SCENE_FOG_METADATA_GLSL

// colortex7 is unblended nearest scene metadata. x=.5 marks terrain with
// texel-snapped fog; x=1 is water, whose alpha already stores applied fog.
// x=.25 is an ordinary translucent surface: y stores its transmission and
// alpha still stores the fog of that surface, not the background behind it.
// Other writers clear x to zero rather than inheriting a hidden surface.
// Opaque End portal/gateway: the colour cache needs intrinsic chromaticity,
// not the already scattered scene RGB. Keep alpha (surface fog fallback) zero.
vec4 encodeEndPortalHue(vec3 source) {
    if (max(source.r, max(source.g, source.b)) <= 0.004)
        source = vec3(1.0, 0.72, 0.42); // established near-black cache fallback
    return vec4(0.125, source.rg / dot(source, vec3(1.0)), 0.0);
}

bool hasEndPortalHue(vec4 info) {
    return info.x > 0.12 && info.x < 0.13;
}

bool hasTranslucentFogMetadata(vec4 info) {
    return info.x > 0.24 && info.x < 0.26;
}

#ifdef YS_PER_BUFFER_BLEND
vec4 encodeTranslucentSurfaceInfo(
    float waterMask, float portalMask, float outputAlpha, float skyLight, float appliedFog
) {
    if (waterMask < 0.5 && portalMask < 0.5)
        return vec4(0.25, 1.0 - clamp(outputAlpha, 0.0, 1.0), skyLight, appliedFog);
    return vec4(waterMask, waterMask, skyLight, appliedFog);
}
#else
// Without per-buffer blend.gbuffers_water.colortex7=off (legacy OptiFine),
// vanilla SRC_ALPHA/ONE_MINUS_SRC_ALPHA uses output.a as blend weight.
// Force alpha = 1.0 across all translucent classes (water, glass, portal)
// so foreground draws cleanly overwrite colortex7 without bleeding water
// flags behind glass/portals or mixing class tags.
vec4 encodeTranslucentSurfaceInfo(
    float waterMask, float portalMask, float outputAlpha, float skyLight, float appliedFog
) {
    if (waterMask < 0.5 && portalMask < 0.5)
        return vec4(0.25, 1.0 - clamp(outputAlpha, 0.0, 1.0), skyLight, 1.0);
    if (waterMask > 0.5)
        return vec4(1.0, clamp(appliedFog, 0.0, 1.0), skyLight, 1.0);
    return vec4(0.0, 0.0, skyLight, 1.0);
}
#endif

#if defined(THE_NETHER) && defined(ENABLE_FOG)
// Premultiplied source-over moments when YS_PER_BUFFER_BLEND is active.
// Legacy OptiFine without per-buffer blend applies SRC_ALPHA ONE_MINUS_SRC_ALPHA,
// so emit unpremultiplied moments there to accumulate the exact same result.
#ifdef YS_PER_BUFFER_BLEND
vec4 encodeNetherTranslucentFog(float outputAlpha, float appliedFog) {
    float alpha = clamp(outputAlpha, 0.0, 1.0);
    return vec4(alpha * (1.0 - appliedFog), alpha, 0.0, alpha);
}
#else
vec4 encodeNetherTranslucentFog(float outputAlpha, float appliedFog) {
    float alpha = clamp(outputAlpha, 0.0, 1.0);
    return vec4(1.0 - appliedFog, 1.0, 0.0, alpha);
}
#endif
#endif

bool hasTerrainFogMetadata(vec4 info) {
    return info.x > 0.49 && info.x < 0.51;
}

bool hasSurfaceFogMetadata(vec4 info) {
    return hasTerrainFogMetadata(info) || info.x > 0.99;
}

#ifdef YS_PER_BUFFER_BLEND
float getRecordedSurfaceFog(vec4 info) {
    return clamp(info.a, 0.0, 1.0);
}
#else
float getRecordedSurfaceFog(vec4 info) {
    if (info.x > 0.99) return clamp(info.y, 0.0, 1.0);
    if (hasTranslucentFogMetadata(info) || !hasTerrainFogMetadata(info)) return 0.0;
    return clamp(info.a, 0.0, 1.0);
}
#endif

#endif
