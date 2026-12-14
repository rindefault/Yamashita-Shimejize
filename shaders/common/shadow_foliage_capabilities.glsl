#ifndef YS_SHADOW_FOLIAGE_CAPABILITIES_GLSL
#define YS_SHADOW_FOLIAGE_CAPABILITIES_GLSL

#include "/common/texture_grad_capabilities.glsl"

#if PIXEL_FOLIAGE_WIND > 0 && (defined(YS_GLSL_MODERN) || defined(YS_TEXTURE_GRAD_ARB)) && defined(OVERWORLD)
#define YS_SHADOW_FOLIAGE_WIND_ACTIVE
#endif

#endif
