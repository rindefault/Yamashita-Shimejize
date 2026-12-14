#version 330 compatibility
#define YS_GLSL_MODERN
out vec4 lodColor;
out vec3 lodViewPos;
out vec2 lodLightUV;
flat out vec3 lodNormalView;
flat out int lodMaterial;
void main() {
    vec4 view = gl_ModelViewMatrix * gl_Vertex;
    gl_Position = gl_ProjectionMatrix * view;
    lodViewPos = view.xyz;
    lodColor = gl_Color;
    lodLightUV = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    vec3 rawNormalView = gl_NormalMatrix * gl_Normal;
    float normalLen2 = dot(rawNormalView, rawNormalView);
    lodNormalView = normalLen2 > 1e-20 ? rawNormalView * inversesqrt(normalLen2) : vec3(0.0, 1.0, 0.0);
    lodMaterial = dhMaterialId;
}
