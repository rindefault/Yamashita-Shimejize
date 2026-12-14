#define gbuffers_spidereyes

uniform mat4 gbufferModelViewInverse;

varying vec2 texcoord;
varying vec4 glColor;
varying vec3 worldPos;

void main() {
  gl_Position = ftransform();

  texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).st;
  glColor = gl_Color;
  vec3 viewPos = (gl_ModelViewMatrix * gl_Vertex).xyz;
  worldPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
}
