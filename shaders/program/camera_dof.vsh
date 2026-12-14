#include "/shader.h"

varying vec2 texcoord;

#if defined(IS_IRIS) && defined(YS_DOF_FOCUS_FLAT_EXT) && ENABLE_PIXEL_DOF > 0
#define YS_DOF_FOCUS_VERTEX
uniform sampler2D colortex2;
uniform sampler2D colortex3;
uniform sampler2D colortex7;
#if REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)
uniform sampler2D colortex8;
uniform sampler2D colortex9;
#endif
uniform sampler2D depthtex0;
uniform sampler2D depthtex1;
uniform mat4 gbufferProjection;
uniform mat4 gbufferProjectionInverse;
uniform float viewWidth;
uniform float viewHeight;
uniform float near;
uniform float far;
uniform float centerDepthSmooth;
uniform int isEyeInWater;

// These shared queries use non-mipmapped metadata/depth at one fixed raster
// centre. Vertex texture access must explicitly select the same base level.
#ifdef YS_GLSL_MODERN
#define texture2D(s, uv) textureLod(s, uv, 0.0)
#else
#define texture2D(s, uv) texture2DLod(s, uv, 0.0)
#endif
#include "/common/depth_utils.glsl"
#include "/common/effect_metadata.glsl"
#include "/common/view_reconstruction.glsl"
#include "/common/camera_scene.glsl"
#include "/common/dof_focus.glsl"
#undef texture2D
#endif

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).st;
    gl_Position = ftransform();
    #ifdef YS_DOF_FOCUS_ACTIVE
        // Every fullscreen vertex reads the same completed, read-side packet.
        // Flat transport neither interpolates focus nor changes the colour pass.
        ysDofFocusDepth = getDofFocusDepth();
    #endif
}
