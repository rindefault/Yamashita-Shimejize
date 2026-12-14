#ifndef YS_WATER_SCREEN_SUPPORT_GLSL
#define YS_WATER_SCREEN_SUPPORT_GLSL
float getMiniatureWaterReflectionVignette(vec2 uv) {
   uv.y = min(uv.y, 1.0 - uv.y);
   uv.x *= 1.0 - uv.x;
   uv.y *= uv.y;
   return 1.0 - pow(1.0 - uv.x, 50.0*uv.y);
}
#endif
