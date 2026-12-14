#define gbuffers_line
#define YS_LINE_VERTEX_STAGE

#include "/shader.h"
#include "/common/selection_cloud_route.glsl"
#ifdef YS_LATE_SELECTION_CLOUD
uniform mat4 gbufferModelViewInverse;
#endif

uniform float viewWidth, viewHeight;

out vec4 glColor;

void main() {
    const float VIEW_SHRINK = 1.0 - (1.0 / 256.0);
    const float LINE_WIDTH  = 3.0;

    vec2 resolution = vec2(viewWidth, viewHeight);

    vec4 startView = gl_ModelViewMatrix * gl_Vertex;
    #ifdef YS_LATE_SELECTION_CLOUD
        // Before raster-only line widening and z-fighting bias.
        linePlayerPosition = (gbufferModelViewInverse * startView).xyz;
    #endif
    vec4 endView   = gl_ModelViewMatrix * vec4(gl_Vertex.xyz + gl_Normal.xyz, 1.0);

    vec4 startClip = gl_ProjectionMatrix * vec4(VIEW_SHRINK * startView.xyz, startView.w);
    vec4 endClip   = gl_ProjectionMatrix * vec4(VIEW_SHRINK * endView.xyz,   endView.w);

    float startW = (startClip.w < 0.0 ? -1.0 : 1.0) * max(abs(startClip.w), 1e-6);
    float endW   = (endClip.w   < 0.0 ? -1.0 : 1.0) * max(abs(endClip.w),   1e-6);
    vec2 clipDelta  = (endClip.xy / endW - startClip.xy / startW) * resolution;
    float deltaLen  = length(clipDelta);
    vec2 lineDir    = (deltaLen > 0.0) ? (clipDelta / deltaLen) : vec2(1.0, 0.0);
    vec2 lineOffset = vec2(-lineDir.y, lineDir.x) * LINE_WIDTH / resolution;

    if (lineOffset.x < 0.0) lineOffset *= -1.0;
    gl_Position = startClip;
    gl_Position.xy += ((gl_VertexID % 2 == 0) ? lineOffset : -lineOffset) * startClip.w;

    glColor = gl_Color;
}
