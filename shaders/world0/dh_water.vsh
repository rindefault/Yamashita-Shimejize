#version 330 compatibility
#define YS_GLSL_MODERN
out vec4 lodColor;
out float skyAccess;
out float blockAccess;
flat out vec3 normalWorld;
flat out int material;
out vec3 waterViewPos;
out float lodViewDepth;
void main() {
    vec4 view = gl_ModelViewMatrix * gl_Vertex;
    gl_Position = gl_ProjectionMatrix * view;
    lodViewDepth = -view.z;
    skyAccess = (gl_TextureMatrix[1] * gl_MultiTexCoord1).y;
    blockAccess = (gl_TextureMatrix[1] * gl_MultiTexCoord1).x;
    float normalLen2 = dot(gl_Normal, gl_Normal);
    normalWorld = normalLen2 > 1e-20 ? gl_Normal * inversesqrt(normalLen2) : vec3(0.0, 1.0, 0.0);
    lodColor = gl_Color;
    material = dhMaterialId;
    waterViewPos = view.xyz;
}
