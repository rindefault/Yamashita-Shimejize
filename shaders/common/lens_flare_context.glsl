#ifndef YS_LENS_FLARE_CONTEXT_GLSL
#define YS_LENS_FLARE_CONTEXT_GLSL

#if ENABLE_LENS_FLARE > 0 && defined(OVERWORLD)
// Iris and GL3+ contexts support vertex textures even for GLSL120 entry points.
// Only unknown/GL2 legacy hardware keeps the fragment path. The loader's GL
// capability is distinct from the selected GLSL syntax. texture2D in a vertex
// shader selects the base texture (GLSL1.20 section 8.7), without relying on
// the explicit-LOD spelling accepted inconsistently by old compiler routes.
#if defined(IS_IRIS) || defined(YS_GLSL_MODERN) || (MC_GL_VERSION >= 300 && (!defined(MC_VERSION) || MC_VERSION >= 11300))
    #define YS_LENS_FLARE_VERTEX_CONTEXT
    varying vec3 lensFlareContext;
#endif

#if defined(YS_LENS_FLARE_VERTEX_STAGE) && defined(YS_LENS_FLARE_VERTEX_CONTEXT)
uniform sampler2D depthtex0;
uniform sampler2D depthtex1;
uniform sampler2D colortex2;
uniform sampler2D colortex3;
uniform sampler2D colortex7;
uniform int isEyeInWater;
uniform vec3 shadowLightPosition;
uniform mat4 gbufferProjection;
uniform float timeBrightness, rainStrength, aspectRatio, viewWidth, viewHeight;
#define YS_OPAQUE_EFFECT_CACHE_VISIBILITY
#define YS_SKY_BACKGROUND_VISIBILITY
#define YS_VOLUME_SCENE_VISIBILITY_ONLY
#include "/common/effect_metadata.glsl"
#include "/common/volume_scene.glsl"
#endif

#if (defined(YS_LENS_FLARE_VERTEX_STAGE) && defined(YS_LENS_FLARE_VERTEX_CONTEXT)) || (!defined(YS_LENS_FLARE_VERTEX_STAGE) && !defined(YS_LENS_FLARE_VERTEX_CONTEXT))
vec4 sampleLensContextTexture(sampler2D tex, vec2 uv) {
    #ifdef YS_LENS_FLARE_VERTEX_STAGE
        #ifndef YS_GLSL_MODERN
            return texture2D(tex, uv);
        #else
            return textureLod(tex, uv, 0.0);
        #endif
    #else
        #ifndef YS_GLSL_MODERN
            return texture2D(tex, uv);
        #else
            return texture(tex, uv);
        #endif
    #endif
}

float getLensSourceTransmission(vec2 coord) {
    vec2 resolution = max(vec2(viewWidth, viewHeight), vec2(1.0));
    vec2 pixel = clamp(floor(coord * resolution), vec2(0.0), resolution - 1.0);
    vec2 sourceUV = (pixel + 0.5) / resolution;
    vec4 effectData = sampleLensContextTexture(colortex2, sourceUV);
    float originalCloudCoverage = sampleLensContextTexture(colortex3, sourceUV).a;
    return getSkyBackgroundTransmission(sourceUV, effectData, originalCloudCoverage);
}

vec2 getLensOcclusionOffset(int index) {
    if (index == 0) return vec2(1.0, 0.0);
    if (index == 1) return vec2(-1.0, 1.0);
    if (index == 2) return vec2(0.0, 1.0);
    return vec2(1.0, 1.0);
}

// All inputs are constant across the fullscreen primitive. Only this context
// moves to its vertices; pixel-grid ghosts and their composition stay in the
// fragment shader. No input texture has mips here: vertex base-level reads keep
// the same base-image filtering as the old uniform-UV fragment lookups.
// The source uses the shared sky visibility contract: glass and thin clouds
// attenuate it, while frames, hands, portals, water and opaque terrain block it.
// Ghosts remain camera overlays on the completed scene, including foreground.
vec3 getLensFlareContext() {
    float dayStrength = smoothstep(0.0, 0.15, timeBrightness);
    if (dayStrength < 0.01) return vec3(0.0);

    // The horizon has no finite screen projection. This also rejects a zero light vector.
    if (shadowLightPosition.z >= 0.0) return vec3(0.0);
    vec3 sunViewDir = normalize(shadowLightPosition);

    vec4 sunClip = (gbufferProjection * vec4(sunViewDir * 1000.0, 1.0));
    vec2 lightPos = sunClip.xy / sunClip.w * 0.5;
    vec2 sunUV = lightPos + 0.5;

    if (any(lessThan(sunUV, vec2(-0.3))) || any(greaterThan(sunUV, vec2(1.3)))) return vec3(0.0);

    float flareFactor = 1.0;
    vec2 cScale = 40.0 / vec2(viewWidth, viewHeight);
    for (int i = 0; i < 4; i++) {
        vec2 off = getLensOcclusionOffset(i) * cScale;
        vec2 uvP = clamp(sunUV + off, 0.0, 1.0);
        vec2 uvN = clamp(sunUV - off, 0.0, 1.0);
        flareFactor -= (1.0 - getLensSourceTransmission(uvP)) * 0.125;
        flareFactor -= (1.0 - getLensSourceTransmission(uvN)) * 0.125;
    }
    if (flareFactor < 0.01) return vec3(0.0);

    float sunDist = length(lightPos * vec2(aspectRatio, 1.0));
    float sunDistClamped = clamp(sunDist * 8.0, 0.0, 1.0);
    flareFactor *= (sunDistClamped * sunDistClamped) - clamp(sunDist * 3.0 - 1.5, 0.0, 1.0);
    flareFactor *= dayStrength * (1.0 - rainStrength * 0.96);
    return vec3(lightPos, flareFactor);
}
#endif
#endif
#endif
