#version 330 compatibility
#define YS_GLSL_MODERN
/* RENDERTARGETS: 0,15 */
#define OVERWORLD
#include "/shader.h"
#include "/common/dh_bank_metadata.glsl"
uniform mat4 gbufferModelViewInverse;
uniform float far, darknessLightFactor;
#include "/common/math.glsl"
#include "/common/blindness_fog.glsl"
#ifdef ENABLE_FOG
uniform float timeAngle, rainStrength, rainFactor, fogStart, fogEnd;
uniform vec3 skyColor, fogColor;
uniform int fogShape, isEyeInWater;
#include "/common/pixel_style.glsl"
vec3 viewToPlayer(vec3 pos) { return (gbufferModelViewInverse * vec4(pos, 1.0)).xyz; }
#include "/common/surface_fog.glsl"
#endif
in vec4 lodColor;
in vec3 lodViewPos;
layout(location=0) out vec4 scene;
layout(location=1) out vec4 bankSource;
void main() {
    vec3 rel = (gbufferModelViewInverse * vec4(lodViewPos, 1.0)).xyz;
    // Discard DH generic objects (including DH 1x1 beacon columns) inside the native
    // render distance so vanilla beacon beams never get wrapped in a thick DH pillar.
    if (length(rel.xz) < max(far * 0.9, 16.0)) discard;
    float darkFade = 1.0 - clamp(darknessLightFactor, 0.0, 1.0);
    vec3 color = min(lodColor.rgb, vec3(0.75)) * (darkFade * darkFade);
    #ifdef ENABLE_FOG
    float amount = getFinalSurfaceFogAmount(lodViewPos);
    // Fully fogged DH generic geometry (such as distant beacon pillars) is invisible
    // and must not leave opaque depth in dhDepthTex0 that punches holes in 3D clouds.
    if (amount >= 0.98) discard;
    float rain = isEyeInWater == 0 ? getRainAtmosphereAmount(rainStrength, rainFactor) : 0.0;
    color = applyRainFogDesaturation(color, rain, amount, 0.26, 0.84, 1.0);
    color = mix(color, getFinalSurfaceFogColor(lodViewPos), amount);
    #endif
    color = applyBlindnessFog(color, length(lodViewPos));
    scene = vec4(color, lodColor.a);
    // Keep colortex15 synchronized with dhDepthTex0: encode (skyLinear=1, isLeaf=0, isEmissive=1)
    // so deferred2 skips L1/HBAO/shadow and restores exact linear eye depth z for water SSR.
    bankSource = vec4(color, DH_BANK_META_GENERIC_EMISSIVE);
}
