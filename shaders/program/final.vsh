#include "/shader.h"
#define YS_FINAL_CONTEXT_VERTEX
#include "/common/final_context.glsl"

varying vec2 texUV;

void main() {
   #ifdef YS_FINAL_CONTEXT_ACTIVE
      writeFinalContext();
   #endif
   texUV = (gl_TextureMatrix[0] * gl_MultiTexCoord0).st;
   gl_Position = ftransform();
}
