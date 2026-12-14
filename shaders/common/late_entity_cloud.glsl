#ifndef YS_LATE_ENTITY_CLOUD_GLSL
#define YS_LATE_ENTITY_CLOUD_GLSL

// MC 26.2 Iris draws translucent entity features after deferred clouds.
// Earlier loaders and solid entities retain their existing deferred closure.
#if defined(IS_GBUFFERS_ENTITIES_TRANSLUCENT) && !defined(IS_GBUFFERS_HAND) && defined(OVERWORLD) && defined(IS_IRIS) && MC_VERSION >= 260200 && CLOUD_STYLE == 2
    #define YS_LATE_ENTITY_CLOUD_ACTIVE
    uniform float fogEnd;
    // Surface lighting already declares this sampler when cloud shadows run.
    #if CLOUD_SHADOWS <= 0
        uniform sampler2D cloudstex;
    #endif
    #include "/common/cloud_translucent.glsl"
#endif

vec3 getLateEntityCloudColor(vec3 fragmentColor, vec3 playerPosition) {
    #ifdef YS_LATE_ENTITY_CLOUD_ACTIVE
        return getCloudTranslucentColor(fragmentColor, playerPosition);
    #else
        return fragmentColor;
    #endif
}

#endif
