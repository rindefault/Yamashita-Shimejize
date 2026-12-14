#include "/shader.h"
#include "/common/reflection_capture_route.glsl"

#ifdef YS_REFLECTION_CAPTURE_FUSED
uniform float viewWidth, viewHeight;
#endif

varying vec2 texcoord;

void main() {
  #if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300
    texcoord = gl_MultiTexCoord0.xy;
  #else
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).st;
  #endif
  gl_Position = ftransform();
#ifdef YS_REFLECTION_CAPTURE_FUSED
  // Preserve original cache coordinates/tiny windows. The additional top/right
  // zero border is written by the old fragment early exit and covers the last
  // cache texel's linear footprint without clearing the full-sized attachment.
  vec2 fullResolution = max(vec2(viewWidth, viewHeight), vec2(1.0));
  vec2 writtenResolution = min(max(floor(fullResolution * 0.25), vec2(1.0)) + 1.0,
                               fullResolution);
  vec2 writtenScale = writtenResolution / fullResolution;
  gl_Position.xy = (gl_Position.xy + vec2(gl_Position.w)) * writtenScale
                - vec2(gl_Position.w);
#endif
}
