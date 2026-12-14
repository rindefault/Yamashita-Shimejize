#include "/shader.h"

uniform sampler2D colortex0;
uniform sampler2D colortex2;
uniform sampler2D colortex3;
uniform sampler2D colortex5;
uniform sampler2D depthtex1;
uniform float viewWidth;
uniform float viewHeight;

#if (defined(OVERWORLD) || defined(THE_NETHER)) && ENABLE_BIOME_HEAT > 0
uniform sampler2D depthtex0;
uniform sampler2D colortex7;
#if REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)
uniform sampler2D colortex8;
uniform sampler2D colortex9;
#endif
uniform mat4 gbufferModelView;
uniform mat4 gbufferProjection;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform float frameTimeCounter;
#ifdef OVERWORLD
uniform float biomeHeatAmount;
uniform float biomeHeatEyeExposure;
#endif
uniform float near;
uniform float far;
uniform int isEyeInWater;
#endif

varying vec2 texcoord;

#include "/common/math.glsl"
#include "/common/pixel_style.glsl"
#include "/common/effect_pixel_grid.glsl"
#include "/common/depth_utils.glsl"
#include "/common/effect_metadata.glsl"
#if (defined(OVERWORLD) || defined(THE_NETHER)) && ENABLE_BIOME_HEAT > 0
#include "/common/transformations.fsh"
#include "/common/heat_haze.glsl"
#define YS_CLIMATE_HEAT_PASS
#include "/common/climate_lens.glsl"
#endif
#include "/common/bloom_resolve.glsl"

void main() {
    vec3 color = texture2D(colortex0, texcoord).rgb;
    vec4 styleData = texture2D(colortex3, texcoord);

    #if ENABLE_BLOOM > 0 || ((defined(OVERWORLD) || defined(THE_NETHER)) && ENABLE_BIOME_HEAT > 0)
        float handMask = max(getDepthHandMask(depthtex1, texcoord),
                             sampleEffectHandMask(colortex2, texcoord));
    #endif

    #if (defined(OVERWORLD) || defined(THE_NETHER)) && ENABLE_BIOME_HEAT > 0
        #ifndef YS_CAMERA_C2_PRODUCER
            // C2 can be disabled in a heat-only custom profile. Initialize
            // every output packet, including pixels whose heat returns early.
            styleData.ra = encodeCameraSceneSample(buildCameraSceneSample(texcoord));
        #endif
        // Resolve into the existing scene buffer before final's motion/DoF
        // taps. They must sample the refracted image, not overwrite it with
        // the old unwarped input. Bloom itself is added afterwards unchanged.
        float depth = texture2D(depthtex0, texcoord).r;
        float climateHeatStyle = 0.0;
        color = applyClimateHeat(color, texcoord, depth, handMask, climateHeatStyle, styleData);
        styleData.b = max(styleData.b, climateHeatStyle);
    #endif

    #if ENABLE_BLOOM > 0
        if (handMask < 0.5) {
            vec3 bloom = resolvePixelBloom(texcoord);
            styleData.b = max(styleData.b,
                getEffectDitherWeight(bloom * BLOOM_STRENGTH, BLOOM_DITHER_STRENGTH));
            color += bloom * BLOOM_STRENGTH;
        }
    #endif

    gl_FragData[0] = vec4(color, 1.0);
    gl_FragData[1] = styleData;
    /*DRAWBUFFERS:03*/
}
