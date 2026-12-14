#include "/shader.h"
#include "/common/custom_textures.glsl"
#include "/common/math.glsl"
#include "/common/depth_utils.glsl"
#include "/common/effect_metadata.glsl"

uniform sampler2D depthtex0;
uniform sampler2D depthtex1;
uniform sampler2D colortex2;
uniform sampler2D colortex7;
#if REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)
uniform sampler2D colortex9;
#endif
#if defined(DISTANT_HORIZONS) && defined(OVERWORLD)
uniform sampler2D dhDepthTex0;
uniform mat4 dhProjectionInverse;
#define YS_DH_DEPTH_UNIFORMS
#define YS_VOLUME_DH_DEPTH
#endif
uniform vec3 cameraPosition;
uniform vec3 shadowLightPosition;
uniform vec3 fogColor;
uniform vec3 skyColor;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjection;
uniform mat4 gbufferModelView;
uniform float viewWidth, viewHeight;
uniform float far;
uniform float timeAngle;
uniform float frameTimeCounter;
uniform float rainStrength, rainFactor;
uniform int isEyeInWater;
varying vec2 texcoord;

#include "/common/transformations.fsh"
#include "/common/volume_depth.glsl"
#include "/common/volume_scene.glsl"
#include "/common/volume_dh_depth.glsl"
#include "/common/atmosphere_state.glsl"
#include "/common/atmosphere_fog.glsl"

#if ENABLE_GODRAYS > 0 && CLOUD_STYLE == 2 && CLOUD_SHADOWS > 0 && defined(OVERWORLD)
#ifdef IS_IRIS
uniform sampler2D cloudstex;
#else
uniform sampler2D shadowcolor1;
#endif
#include "/common/cloud_field.glsl"
#endif

#ifdef YS_SHADOW_DATA_ACTIVE
uniform sampler2D shadowtex0;
uniform sampler2D shadowtex1;
uniform sampler2D shadowcolor0;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;
#include "/common/shadow_sampling.glsl"
#endif

vec4 sampleComposite2Texture(sampler2D tex, vec2 uv) {
    return texture2D(tex, uv);
}

#if ENABLE_UNDERWATER_GODRAYS > 0 && defined(OVERWORLD)
#include "/common/underwater_godrays.glsl"
#endif
#if ENABLE_GODRAYS > 0 && defined(OVERWORLD)
#include "/common/air_godrays.glsl"
#endif

void main() {
    /* DRAWBUFFERS:1 */
    vec2 volumeCoord = texcoord;
#ifndef IS_IRIS
    vec2 resolution = max(vec2(viewWidth, viewHeight), vec2(1.0));
    vec2 pixel = floor(gl_FragCoord.xy);
    vec2 volumeSize = max(floor(resolution * 0.25), vec2(1.0));
    if (any(greaterThanEqual(pixel, volumeSize))) {
        // Preserve the quarter-volume border on the full-viewport legacy path.
        gl_FragData[0] = vec4(0.0);
        return;
    }
    volumeCoord = gl_FragCoord.xy / volumeSize;
#endif
    VolumeSceneRay volumeScene = getVolumeSceneRay(volumeCoord);
    float sceneDistance = getVolumeIntegrationLength(applyVolumeDhEndDistance(
        volumeCoord, volumeScene.depth,
        length(reconstructViewPositionFast(vec3(volumeCoord, volumeScene.depth)))));
    vec3 volumeLight = vec3(0.0);
    #ifdef OVERWORLD
        // Quarter pixels can land BETWEEN full-resolution texels. Classify
        // depth and the discrete hand tag at the same physical texel centre;
        // keep the original world-ray coordinate for every valid volume.
        vec2 foregroundResolution = max(vec2(viewWidth, viewHeight), vec2(1.0));
        vec2 foregroundPixel = clamp(floor(volumeCoord * foregroundResolution),
                                     vec2(0.0), foregroundResolution - 1.0);
        vec2 foregroundUV = (foregroundPixel + 0.5) / foregroundResolution;
        float foreground = max(getDepthHandMask(depthtex1, foregroundUV),
            decodeEffectHandMask(texture2D(colortex2, foregroundUV).a));
        if (foreground >= 0.5) {
            // Not a dark but valid shadow ray: this sample has no world
            // integral at all. Resolve may repair its background neighbours;
            // the full-resolution hand itself remains excluded in composite2.
            gl_FragData[0] = vec4(0.0, 0.0, 0.0, -1.0);
            return;
        }
        if (foreground < 0.5) {
            #if ENABLE_GODRAYS > 0
                if (isEyeInWater == 0) volumeLight = getAirVolumeLight(volumeCoord, volumeScene);
            #endif
            #if ENABLE_UNDERWATER_GODRAYS > 0
                if (isEyeInWater == 1) volumeLight = getUnderwaterVolumeLight(volumeCoord);
            #endif
        }
    #endif
    // The volume always occupies the original lower-left quarter rectangle.
    // Composite2 reads it before reusing colortex1 for bloom. Reflections no
    // longer share this target or force a full-viewport volume pass on Iris.
    // colortex6 must stay untouched: it contains the water normals.
    gl_FragData[0] = vec4(volumeLight, sceneDistance);
}
