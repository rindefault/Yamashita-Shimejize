#ifndef YS_CUSTOM_TEXTURES_GLSL
#define YS_CUSTOM_TEXTURES_GLSL

// Include before sampler declarations. Iris supplies independent named
// textures. OptiFine only supports replacing an existing sampler per stage;
// these aliases match shaders.properties and never replace scene attachments
// in composite/deferred, where all eight colortex buffers carry live data.
// Declarations at each use site spell the canonical OF sampler literally.
// The loader must discover those names before the GPU expands logical aliases.
// Screen snow is intentionally different: snowflakestex keeps its logical name
// on both loaders. OptiFine's uniform.int.snowflakestex assigns the free unit 12
// loaded by texture.composite.depthtex2. Do not alias/declare depthtex2: doing
// so reserves an unused full-resolution depth target and a per-frame copy.
#ifdef IS_IRIS
    #define YS_CLOUD_TEX() cloudstex
#elif defined(YS_CUSTOM_TEXTURES_GBUFFERS)
    // These attachments are write-only in our geometry passes. Replacing
    // their input bindings does not change the MRT output destinations.
    #define YS_CLOUD_TEX() gaux1
    #define endportaltex gaux2
    #define endskytex gaux3
#else
    // shadowcolor0 remains the real water-column marker; do not reuse it.
    #define YS_CLOUD_TEX() shadowcolor1
    #define waterdropstex noisetex
#endif

#endif
