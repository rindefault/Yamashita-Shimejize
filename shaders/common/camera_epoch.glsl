#ifndef YS_CAMERA_EPOCH_GLSL
#define YS_CAMERA_EPOCH_GLSL

// Mirror the actual composite2 enabled predicate in shaders.properties.
// Requesting a camera filter alone does not cause that producer to run.
#if !defined(IS_IRIS) || ENABLE_GODRAYS > 0 || ENABLE_UNDERWATER_GODRAYS > 0 || ENABLE_HEAT_HAZE > 0 || ENABLE_COLORED_LIGHTING > 0 || ENABLE_RAINBOW > 0 || ENABLE_SHOOTING_STARS > 0 || ENABLE_RAIN_DROPS > 0 || ENABLE_SNOWFLAKES > 0 || ENABLE_LENS_FLARE > 0 || ENABLE_BLOOM > 0 || REFLECTIONS > 0 || ENABLE_PUDDLES > 0
    #define YS_CAMERA_C2_PRODUCER
#endif
// On Iris with DoF disabled (and no anaglyph+heat conflict, which requires
// heated RGB in colortex0 for R/B chroma taps), Overworld and Nether skip
// full-res composite4 and resolve bloom + climate heat inside final.fsh.
#if defined(IS_IRIS) && ENABLE_PIXEL_DOF == 0 && !(ENABLE_ANAGLYPH > 0 && ENABLE_BIOME_HEAT > 0) && !defined(THE_END) && !defined(END)
    #define YS_FINAL_OWNS_COMPOSITE4
#endif

#if (defined(OVERWORLD) || defined(THE_NETHER)) && ENABLE_BIOME_HEAT > 0 && !defined(YS_FINAL_OWNS_COMPOSITE4)
    #define YS_CAMERA_C4_PRODUCER
#endif

#if defined(YS_CAMERA_C2_PRODUCER) && (ENABLE_PIXEL_DOF > 0 || ENABLE_MOTIONBLUR > 0 || ENABLE_HEAT_HAZE > 0 || ENABLE_BIOME_HEAT > 0)
    #define YS_CAMERA_PACKET_INPUT
#elif defined(YS_CAMERA_AFTER_CLIMATE) && defined(YS_CAMERA_C4_PRODUCER)
    #define YS_CAMERA_PACKET_INPUT
#endif

#endif
