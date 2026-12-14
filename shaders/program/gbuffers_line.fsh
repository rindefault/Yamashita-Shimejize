#define gbuffers_line

#include "/shader.h"
#include "/common/selection_cloud_route.glsl"
#ifdef YS_LATE_SELECTION_CLOUD
uniform int renderStage, isEyeInWater;
uniform vec3 cameraPosition, skyColor, fogColor;
uniform float far, fogEnd, timeAngle, rainStrength, rainFactor, frameTimeCounter;
uniform sampler2D cloudstex;
#include "/common/math.glsl"
#include "/common/atmosphere_fog.glsl"
#include "/common/cloud_translucent.glsl"
#endif

in vec4 glColor;

#include "/common/end_bloom_geometry.glsl"
#if defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11605
#ifndef YS_END_BLOOM_FOREGROUND
#if defined(OVERWORLD) && defined(DISTANT_HORIZONS) && REFLECTIONS > 0
/* RENDERTARGETS: 0,9,14 */
#define YS_DH_LINE_OVERLAY
#elif REFLECTIONS > 0
/* RENDERTARGETS: 0,9 */
#else
/* DRAWBUFFERS:0 */
#endif
#endif
#else
/* DRAWBUFFERS:0 */
#endif

void main() {
    // Minecraft's line format is POSITION_COLOR_NORMAL. It has no texture
    // coordinate, so sampling `texture` here is undefined and may turn lines
    // (and, on fallback routes, leashes) black.
    gl_FragData[0] = glColor;
    #ifdef YS_LATE_SELECTION_CLOUD
        if (renderStage == MC_RENDER_STAGE_OUTLINE)
            gl_FragData[0].rgb = getCloudTranslucentColor(glColor.rgb, linePlayerPosition);
    #endif
    #ifdef YS_END_BLOOM_FOREGROUND
        endGeometryColor = glColor;
    #endif
    #if REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)
        gl_FragData[1] = vec4(0.0);
    #endif
    #ifdef YS_DH_LINE_OVERLAY
        gl_FragData[2] = vec4(0.0, 0.0, 0.0, clamp(glColor.a, 0.0, 1.0));
    #endif
}
