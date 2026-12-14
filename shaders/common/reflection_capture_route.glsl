#ifndef YS_REFLECTION_CAPTURE_ROUTE_GLSL
#define YS_REFLECTION_CAPTURE_ROUTE_GLSL
// Only explicitly paired world0 entries may move capture into the cloud draw.
// Other dimensions, legacy loading and clouds OFF
// retain the original two-stage capture and all its viewport/flip rules.
#if defined(IS_IRIS) && defined(YS_REFLECTION_CAPTURE_WORLD0) && REFLECTIONS > 0 && CLOUD_STYLE == 2
#define YS_REFLECTION_CAPTURE_FUSED
#endif
#endif
