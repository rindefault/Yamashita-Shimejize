#define gbuffers_armor_glint

uniform mat4 gbufferModelViewInverse;

varying vec2 texUV;
varying vec4 glintColor;
varying vec3 worldPos;

void main() {
   gl_Position = ftransform();
   texUV = (gl_TextureMatrix[0] * gl_MultiTexCoord0).st;
   glintColor = gl_Color;
   vec3 viewPos = (gl_ModelViewMatrix * gl_Vertex).xyz;
   worldPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
}
