#version 330 compatibility
#define YS_GLSL_MODERN
out vec4 lodColor;
out vec3 lodViewPos;
void main() {
    vec4 view = gl_ModelViewMatrix * gl_Vertex;
    gl_Position = gl_ProjectionMatrix * view;
    lodViewPos = view.xyz;
    lodColor = gl_Color;
}
