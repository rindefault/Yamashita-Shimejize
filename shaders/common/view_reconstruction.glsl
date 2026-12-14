#ifndef YS_VIEW_RECONSTRUCTION_GLSL
#define YS_VIEW_RECONSTRUCTION_GLSL

// Stage-independent depth reconstruction, shared by the surface helpers and
// the fullscreen vertex focus query. Keep the original arithmetic order.
vec3 reconstructViewPositionFast(vec3 pos) {
   vec4 iProjDiag = vec4(gbufferProjectionInverse[0].x,
                         gbufferProjectionInverse[1].y,
                         gbufferProjectionInverse[2].zw);
   vec3 p3 = pos * 2.0 - 1.0;
   vec4 viewPos = iProjDiag * p3.xyzz + gbufferProjectionInverse[3];
   return viewPos.xyz / viewPos.w;
}

#endif
