#include "/shader.h"
#define YS_LENS_FLARE_VERTEX_STAGE
#include "/common/lens_flare_context.glsl"

varying vec2 texcoord;
varying vec4 color;

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).st;
    gl_Position = ftransform();
    color = vec4(1.0);
    #ifdef YS_LENS_FLARE_VERTEX_CONTEXT
        lensFlareContext = getLensFlareContext();
    #endif
}
