#define gbuffers_basic

#include "/shader.h"

uniform sampler2D lightmap;
uniform vec3 fogColor;
uniform int isEyeInWater;
#ifdef YS_RUNTIME_FOG_UNIFORMS
uniform float fogStart;
uniform float fogEnd;
#endif
#include "/common/getSubmergedFogColor.glsl"
#include "/common/blindness_fog.glsl"
#ifdef THE_NETHER
#include "/common/nether_atmosphere.glsl"
#endif

varying vec2 lightUV;
varying vec4 vertexColor;
varying float viewDistance;

#include "/common/end_bloom_geometry.glsl"
#if defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11605
#ifndef YS_END_BLOOM_FOREGROUND
#if REFLECTIONS > 0
/* RENDERTARGETS: 0,2,7,9 */
#else
/* DRAWBUFFERS:027 */
#endif
#endif
#else
/* DRAWBUFFERS:027 */
#endif

void main() {
    #if REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)
        gl_FragData[3] = vec4(0.0);
    #endif
    // Legacy Minecraft (< 1.17) draws the block selection box via gbuffers_basic
    // with vertexColor = (0, 0, 0, 0.4). Skip lightmap and fog so it stays black.
    bool isSelectionOutline = abs(vertexColor.a - 0.4) + dot(vertexColor.rgb, vertexColor.rgb) < 0.01;
    vec4 shadedColor = vertexColor;
    if (!isSelectionOutline) {
        shadedColor.rgb *= texture2D(lightmap, clamp(lightUV, 0.0, 1.0)).rgb;

        #ifdef ENABLE_FOG
            #ifdef YS_RUNTIME_FOG_UNIFORMS
                float activeFogStart = fogStart;
                float activeFogEnd = fogEnd;
            #else
                float activeFogStart = gl_Fog.start;
                float activeFogEnd = gl_Fog.end;
            #endif
            float fogMix = 0.0;
            #if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300
                if (isEyeInWater != 0) {
                    fogMix = smoothstep(0.0, isEyeInWater == 2 ? 2.5 : 32.0, viewDistance);
                } else
            #endif
            if (activeFogEnd > activeFogStart) {
                float fogRange = max(activeFogEnd - activeFogStart, 0.0001);
                fogMix = clamp((viewDistance - activeFogStart) / fogRange, 0.0, 1.0);
                #ifdef THE_NETHER
                    if (isEyeInWater == 0) fogMix = getNetherAirFogDistance(viewDistance, activeFogStart, activeFogEnd);
                #endif
            }
            vec3 finalFogColor = fogColor;
            if (isEyeInWater != 0) {
                finalFogColor = getSubmergedFogColor(isEyeInWater, fogColor);
            }
            #ifdef THE_NETHER
            else {
                finalFogColor = getNetherAirFogColor(fogColor);
            }
            #endif
            shadedColor.rgb = mix(shadedColor.rgb, finalFogColor, fogMix);
        #endif
        shadedColor.rgb = applyBlindnessFog(shadedColor.rgb, viewDistance);
    }

    // Keep auxiliary buffers neutral: basic contains untextured utility
    // geometry (not terrain material, water, bloom, or heat metadata).
    gl_FragData[0] = shadedColor;
    #ifdef YS_END_BLOOM_FOREGROUND
        endGeometryColor = shadedColor;
    #endif
    gl_FragData[1] = vec4(0.0);
    gl_FragData[2] = vec4(0.0);
}
