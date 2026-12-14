#define gbuffers_basic

varying vec2 lightUV;
varying vec4 vertexColor;
varying float viewDistance;

#ifdef THE_NETHER
uniform mat4 gbufferModelViewInverse;
uniform int fogShape;
#endif

void main() {
    vec4 viewPosition = gl_ModelViewMatrix * gl_Vertex;

    // OptiFine's basic/outline compatibility path historically expects the
    // fixed-function transform even when the equivalent matrix product is
    // available explicitly.
    gl_Position = ftransform();
    lightUV = (gl_TextureMatrix[1] * gl_MultiTexCoord1).st;
    vertexColor = gl_Color;
    #ifdef THE_NETHER
        vec3 playerPosition = (gbufferModelViewInverse * viewPosition).xyz;
        viewDistance = fogShape == 1 ? max(length(playerPosition.xz), abs(playerPosition.y)) : length(playerPosition);
    #else
        viewDistance = length(viewPosition.xyz);
    #endif
}
