#ifndef YS_CLOUD_TILE_ROUTE_GLSL
#define YS_CLOUD_TILE_ROUTE_GLSL

// The integral and surface mask use gbufferProjectionInverse ray angles, which
// match dhProjectionInverse whenever FOV/aspect agree (checked in deferred1).
#if CLOUD_STYLE == 2 && defined(OVERWORLD) && defined(IS_IRIS) && defined(IRIS_FEATURE_BLOCK_EMISSION_ATTRIBUTE)
    #if (defined(MC_GL_EXT_gpu_shader4) || defined(GL_EXT_gpu_shader4)) && (defined(MC_GL_ARB_shader_texture_lod) || defined(GL_ARB_shader_texture_lod))
        #define YS_CLOUD_TILE_AVAILABLE
    #endif
#endif

#endif
