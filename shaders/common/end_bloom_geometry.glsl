// Append one native-blended output to the active geometry layout. The copy
// receives the exact scene RGBA so alpha-tested, additive and multiplicative
// draws composite over black as they do over the visible End sky in target 0.
#if defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11605
#ifdef YS_END_BLOOM_FOREGROUND
    // J1 remaps legacy outputs before GLSL macro expansion. Keep the
    // subscript literal so it rewrites this output along with its siblings.
    #ifdef IS_GBUFFERS_DAMAGEDBLOCK
        #if REFLECTIONS > 0
            /* RENDERTARGETS: 0,1 */
        #else
            /* RENDERTARGETS: 0,8 */
        #endif
        #define endGeometryColor gl_FragData[1]
    #elif defined(gbuffers_line) || defined(gbuffers_spidereyes) || defined(gbuffers_armor_glint)
        #if REFLECTIONS > 0
            /* RENDERTARGETS: 0,9,1 */
            #define endGeometryColor gl_FragData[2]
        #else
            /* RENDERTARGETS: 0,8 */
            #define endGeometryColor gl_FragData[1]
        #endif
    #else
        #if REFLECTIONS > 0
            /* RENDERTARGETS: 0,2,7,9,1 */
            #define endGeometryColor gl_FragData[4]
        #else
            /* RENDERTARGETS: 0,2,7,8 */
            #define endGeometryColor gl_FragData[3]
        #endif
    #endif
#endif
#endif
