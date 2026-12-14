#ifndef YS_SELECTION_CLOUD_ROUTE_GLSL
#define YS_SELECTION_CLOUD_ROUTE_GLSL
// Both selection queues in MC 26.2+ execute after Iris beginTranslucents.
// Older loaders also use OUTLINE for draws before deferred (double fog).
#if defined(IS_IRIS) && MC_VERSION >= 260200 && defined(MC_RENDER_STAGE_OUTLINE) && defined(OVERWORLD) && CLOUD_STYLE == 2
#define YS_LATE_SELECTION_CLOUD
#ifdef YS_LINE_VERTEX_STAGE
out vec3 linePlayerPosition;
#else
in vec3 linePlayerPosition;
#endif
#endif
#endif
