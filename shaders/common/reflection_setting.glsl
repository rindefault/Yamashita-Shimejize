#ifndef YS_REFLECTION_SETTING_GLSL
#define YS_REFLECTION_SETTING_GLSL

// Macro-only: shared by shader stages and the preprocessed Voxy JSON layout.
#define REFLECTIONS 10      //[0 1 2 3 4 5 6 7 8 9 10]
#define ENABLE_BLOOM 1 // [0 1]

#if (defined(THE_END) || defined(END)) && ENABLE_BLOOM > 0 && (defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11605)
#define YS_END_BLOOM_FOREGROUND
#if REFLECTIONS == 0
#define YS_END_BLOOM_FOREGROUND_ONLY
#endif
#endif

#endif
