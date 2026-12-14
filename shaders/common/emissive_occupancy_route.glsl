#ifndef YS_EMISSIVE_OCCUPANCY_ROUTE_GLSL
#define YS_EMISSIVE_OCCUPANCY_ROUTE_GLSL
// MAIN4 is scratch only on the paired compact-capture route. Its consumer
// writes ALT4, and composite2 returns the dead scratch to MAIN each frame.
// One-effect and unsupported routes keep the ordinary gather implementation.
#if defined(YS_REFLECTION_CAPTURE_FUSED) && defined(IRIS_FEATURE_COMPUTE_SHADERS) && ENABLE_HEAT_HAZE > 0 && ENABLE_COLORED_LIGHTING > 0
#define YS_EMISSIVE_OCCUPANCY_ACTIVE
#endif
#endif
