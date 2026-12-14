#include "/shader.h"

uniform sampler2D colortex0;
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
uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform float viewWidth, viewHeight;
uniform float near, far;
uniform float centerDepthSmooth;
uniform int isEyeInWater;
varying vec2 texcoord;

#include "/common/math.glsl"
#include "/common/depth_utils.glsl"
#include "/common/effect_metadata.glsl"
#include "/common/transformations.fsh"
#define YS_CAMERA_AFTER_CLIMATE
#include "/common/camera_scene.glsl"
#include "/common/pixel_dof.glsl"

void main() {
    vec4 color = sampleFinalTexture(colortex0, texcoord);
    #if ENABLE_PIXEL_DOF > 0
        CameraSceneSample scene = getCameraSceneSample(texcoord);
        float blocked = isCameraSceneProtected(scene) ? 1.0 : 0.0;
        float water = isCameraSceneWater(scene) ? 1.0 : 0.0;
        vec4 info = sampleFinalScreenNearest(colortex7, texcoord);
        float reflection = water * (1.0 - getRecordedSurfaceFog(info))
                         * min(float(REFLECTIONS) * 0.01, 0.10);
        color.rgb = applyPixelDof(color.rgb, texcoord, scene.depth, blocked, water, reflection);
    #endif
    // Input and output are opposite colortex0 ping-pong images. The camera
    // packet remains the centre-surface proxy after this optical integration.
    // No metadata write or new physical attachment is needed in this pass.
    /* DRAWBUFFERS:0 */
    gl_FragData[0] = color;
}
