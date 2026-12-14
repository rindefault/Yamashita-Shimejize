#include "/shader.h"

uniform sampler2D texture;
uniform float fogStart;
uniform float fogEnd;
uniform float far, timeAngle, rainStrength;
uniform int fogShape, isEyeInWater;

varying vec2 texUV;
varying vec4 vertexColor;
varying vec3 worldPos;

#include "/common/math.glsl"
#include "/common/getFogMix.vsh"
#include "/common/blindness_fog.glsl"

#include "/common/end_bloom_geometry.glsl"
#ifndef YS_END_BLOOM_FOREGROUND
/* DRAWBUFFERS:0 */
#endif

void main() {
    // The crack sprite is a multiplier for the already shaded surface.
    // Terrain lighting or relief would light that same surface a second time.
    vec4 crack = texture2D(texture, texUV) * vertexColor;
    if (crack.a < 0.1) discard;
    // Under DST_COLOR SRC_COLOR (2 * dst * src), vec3(0.5) is the exact neutral identity.
    float fogFade = clamp(max(getFogMix(worldPos), getBlindnessFogFactor(length(worldPos))), 0.0, 1.0);
    crack.rgb = mix(crack.rgb, vec3(0.5), fogFade);
    gl_FragData[0] = crack;
    #ifdef YS_END_BLOOM_FOREGROUND
        endGeometryColor = crack;
    #endif
}
