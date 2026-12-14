#include "/shader.h"

#if defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11605
#if defined(YS_END_BLOOM_FOREGROUND) && REFLECTIONS > 0
// C2 finished reading the immutable reflection capture before publishing
// its full-size half-float bright pass. The atlas goes to the other side.
uniform sampler2D colortex5;
const bool colortex5MipmapEnabled = true;
#else
uniform sampler2D colortex1;
const bool colortex5MipmapEnabled = false;
#if ENABLE_BLOOM > 0
const bool colortex1MipmapEnabled = true;
#endif
#endif
#else
uniform sampler2D colortex1;
const bool colortex5MipmapEnabled = false;
#if ENABLE_BLOOM > 0
const bool colortex1MipmapEnabled = true;
#endif
#endif
uniform float viewWidth;
uniform float viewHeight;

vec3 sampleBloomBrightSource(vec2 uv) {
#if (defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11605) && defined(YS_END_BLOOM_FOREGROUND) && REFLECTIONS > 0
    return texture2D(colortex5, uv).rgb;
#else
    return texture2D(colortex1, uv).rgb;
#endif
}

// Build a packed bloom pyramid in a small portion of colortex5 using exact
// bilinear-collapsed binomial kernels (2x2=4 taps LOW, 3x3=9 taps NORMAL,
// 4x4=16 taps HIGH — analytically identical to 3x3, 5x5, 7x7 binomial blurs
// on linear-filtered mipmaps at ~2.8x fewer texture reads) with mutually
// exclusive tile routing. Buffer lifetime/format directives live in final.fsh.

#if EFFECTS_QUALITY <= 1
const int BLOOM_TAP_COUNT = 2;
float getBloomTapOffset(int i) { return i == 0 ? -0.5 : 0.5; }
float getBloomTapWeight(int i) { return 1.0; }
#elif EFFECTS_QUALITY == 2
const int BLOOM_TAP_COUNT = 3;
float getBloomTapOffset(int i) {
    if (i == 0) return -1.2;
    if (i == 1) return 0.0;
    return 1.2;
}
float getBloomTapWeight(int i) { return i == 1 ? 6.0 : 5.0; }
#else
const int BLOOM_TAP_COUNT = 4;
float getBloomTapOffset(int i) {
    if (i == 0) return -2.1428571;
    if (i == 1) return -0.6;
    if (i == 2) return 0.6;
    return 2.1428571;
}
float getBloomTapWeight(int i) { return (i == 1 || i == 2) ? 25.0 : 7.0; }
#endif

vec3 buildBloomTile(vec2 sourceUV, float scale, vec2 invResolution) {
    vec2 sourceTexel = scale * invResolution;
    vec3 blurred = vec3(0.0);
    float weightSum = 0.0;

    for (int y = 0; y < BLOOM_TAP_COUNT; y++) {
        float offsetY = getBloomTapOffset(y) * sourceTexel.y;
        float weightY = getBloomTapWeight(y);
        for (int x = 0; x < BLOOM_TAP_COUNT; x++) {
            float offsetX = getBloomTapOffset(x) * sourceTexel.x;
            float weight = weightY * getBloomTapWeight(x);
            vec2 sampleUV = clamp(sourceUV + vec2(offsetX, offsetY),
                                  vec2(0.0), vec2(1.0));
            blurred += max(sampleBloomBrightSource(sampleUV), vec3(0.0)) * weight;
            weightSum += weight;
        }
    }

    return max(blurred / max(weightSum, 1.0), vec3(0.0));
}

void main() {
    vec3 packedBloom = vec3(0.0);

    #if ENABLE_BLOOM > 0
        vec2 resolution = vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
        vec2 invResolution = 1.0 / resolution;
        vec2 atlasUV = gl_FragCoord.xy * invResolution;

        if (atlasUV.y < 0.25) {
            if (atlasUV.x < 0.25) {
                // LOD 2: [0.0000, 0.2500) x [0.0000, 0.2500)
                packedBloom = buildBloomTile(atlasUV * 4.0, 4.0, invResolution);
            }
        } else if (atlasUV.y >= 0.26 && atlasUV.y < 0.385) {
            if (atlasUV.x < 0.125) {
                // LOD 3: [0.0000, 0.1250) x [0.2600, 0.3850)
                packedBloom = buildBloomTile((atlasUV - vec2(0.0000, 0.2600)) * 8.0, 8.0, invResolution);
            } else if (atlasUV.x >= 0.135 && atlasUV.x < 0.1975 && atlasUV.y < 0.3225) {
                // LOD 4: [0.1350, 0.1975) x [0.2600, 0.3225)
                packedBloom = buildBloomTile((atlasUV - vec2(0.1350, 0.2600)) * 16.0, 16.0, invResolution);
            } else if (atlasUV.x >= 0.2075 && atlasUV.x < 0.23875 && atlasUV.y < 0.29125) {
                // LOD 5: [0.2075, 0.23875) x [0.2600, 0.29125)
                packedBloom = buildBloomTile((atlasUV - vec2(0.2075, 0.2600)) * 32.0, 32.0, invResolution);
            }
            #if EFFECTS_QUALITY >= 2
            else if (atlasUV.x >= 0.135 && atlasUV.x < 0.150625 && atlasUV.y >= 0.3325 && atlasUV.y < 0.348125) {
                // LOD 6: [0.1350, 0.150625) x [0.3325, 0.348125)
                packedBloom = buildBloomTile((atlasUV - vec2(0.1350, 0.3325)) * 64.0, 64.0, invResolution);
            }
            #endif
            #if EFFECTS_QUALITY >= 3
            else if (atlasUV.x >= 0.160625 && atlasUV.x < 0.1684375 && atlasUV.y >= 0.3325 && atlasUV.y < 0.3403125) {
                // LOD 7: [0.160625, 0.1684375) x [0.3325, 0.3403125)
                packedBloom = buildBloomTile((atlasUV - vec2(0.160625, 0.3325)) * 128.0, 128.0, invResolution);
            }
            #endif
        }
    #endif

    gl_FragColor = vec4(packedBloom, 1.0);
    /*DRAWBUFFERS:5*/
}
