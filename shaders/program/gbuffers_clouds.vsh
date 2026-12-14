#define gbuffers_clouds

#include "/shader.h"

uniform mat4 gbufferModelViewInverse;
varying vec4 color;
varying vec3 worldPos;

void main() {
   gl_Position = ftransform();
   color = gl_Color;
   worldPos = mat3(gbufferModelViewInverse)
            * (gl_ModelViewMatrix * gl_Vertex).xyz
            + gbufferModelViewInverse[3].xyz;
}
