#version 330 compatibility
#define YS_GLSL_MODERN

#define OVERWORLD
#include "/shader.h"
#include "/common/reflection_setting.glsl"
uniform mat4 gbufferModelViewInverse, gbufferModelView;
uniform float far, timeAngle, frameTimeCounter, rainStrength, rainFactor, fogStart, fogEnd;
uniform vec3 skyColor, fogColor, cameraPosition;
uniform int fogShape, isEyeInWater;
uniform float darknessLightFactor, screenBrightness;
#include "/common/math.glsl"
#include "/common/blindness_fog.glsl"
#include "/common/pixel_style.glsl"
vec3 viewToPlayer(vec3 pos) { return (gbufferModelViewInverse * vec4(pos, 1.0)).xyz; }
#include "/common/surface_fog.glsl"
#include "/common/water_material.glsl"
#include "/common/receiver_sun.glsl"
#if defined(IS_IRIS) && defined(IRIS_FEATURE_BLOCK_EMISSION_ATTRIBUTE)
#include "/common/frame_palette_read.glsl"
#endif
#if CLOUD_STYLE == 2
uniform sampler2D cloudstex;
#include "/common/cloud_translucent.glsl"
#endif
flat in int material;
flat in vec3 normalWorld;
in vec3 waterViewPos;
uniform sampler2D depthtex1;
uniform mat4 gbufferProjectionInverse;
#include "/common/scene_depth.glsl"
in vec4 lodColor;
in float skyAccess, blockAccess, lodViewDepth;
layout(location=0) out vec4 scene;
#if REFLECTIONS > 0
/* RENDERTARGETS: 0,14 */
layout(location=1) out vec4 lodSurface;
#else
/* RENDERTARGETS: 0 */
#endif
void main() {
    vec3 player = viewToPlayer(waterViewPos);
    vec2 facetSpan = fwidth(player.xz) * 16.0;
    float span = max(facetSpan.x, facetSpan.y);
    // Compare native and DH in eye space; their clip depths are not comparable.
    ivec2 pixel = ivec2(gl_FragCoord.xy);
    float nativeDepth = texelFetch(depthtex1, pixel, 0).r;
    if (nativeDepth < 1.0) {
        if (linearizePerspectiveDepth(nativeDepth, gbufferProjectionInverse) <= lodViewDepth) discard;
    }
    if (lodColor.a <= 0.0) discard;
    scene = lodColor;
    // Use the native celestial transform, including its finite sprite distance.
    vec3 sunView, up;
    getSunAndUpVectors(timeAngle, sunView, up);
    #if defined(IS_IRIS) && defined(IRIS_FEATURE_BLOCK_EMISSION_ATTRIBUTE)
    AtmosphereState air = getFramePaletteAtmosphereState();
    #else
    AtmosphereState air = getAtmosphereSkyState(timeAngle, skyColor, fogColor, rainStrength, rainFactor);
    #endif
    bool sharedWater = material == DH_BLOCK_WATER && isEyeInWater == 0 && normalWorld.y > 0.5;
    if (material == DH_BLOCK_WATER && isEyeInWater == 0) {
        float fog = 0.0;
        #ifdef ENABLE_FOG
        fog = getFinalSurfaceFogAmount(waterViewPos);
        vec3 fogTarget = getFinalSurfaceFogColor(waterViewPos, air);
        #endif
        vec2 grainLuma = getWaterSurfaceGrainLuma(player, cameraPosition, span);
        // DH lodColor.rgb already carries the mean water_still texture * biome tint (~0.6945 * tint).
        // Modulate symmetrically around 1.0 so near/far DH converges to exact native 0.6945 * tint.
        vec3 waterBaseAlbedo = lodColor.rgb * clamp(grainLuma.x / WATER_MEAN_LUMA, 0.72, 1.38);
        float blockStrength = getBlockLightStrength(blockAccess);
        // Side water faces (!sharedWater) use the same water lighting, darkness
        // and opacity without top-face direct glint or deferred SSR.
        // Use WATER_MEAN_ALPHA (180/255) instead of DH's 4-bit-rounded lodColor.a (191/255).
        scene = getWaterMaterial(vec4(waterBaseAlbedo, WATER_MEAN_ALPHA), vec2(blockAccess, skyAccess), 1.0,
                                 blockStrength, blockStrength, player, normalWorld, span, grainLuma.x,
                                 vec2(0.0), 0.0, sunView, up, 1.0, fog, sharedWater, air);
        #ifdef ENABLE_FOG
        scene.rgb = mix(scene.rgb, fogTarget, fog);
        #endif
        #if CLOUD_STYLE == 2
        #if REFLECTIONS > 0
        if (!sharedWater)
        #endif
            scene.rgb = getCloudTranslucentColor(scene.rgb, player);
        #endif
    } else {
        if (material != DH_BLOCK_ILLUMINATED) {
            vec3 normalView = safeNormalize(mat3(gbufferModelView) * normalWorld, vec3(0.0, 1.0, 0.0));
            vec3 viewRay = waterViewPos * inversesqrt(max(dot(waterViewPos, waterViewPos), 1e-8));
            ReceiverInput receiver = getReceiverInput(dot(normalView, sunView), normalWorld.y,
                dot(sunView, up), dot(viewRay, sunView), skyAccess, 1.0,
                0.0, 0.0, 0.0, air.weatherAmount, screenBrightness,
                isEyeInWater == 0, FLAT_LIGHTING == 1);
            #if defined(IS_IRIS) && defined(IRIS_FEATURE_BLOCK_EMISSION_ATTRIBUTE)
            vec3 directCol = getFramePaletteDirectColor(1.0 - receiver.interiorWeight, air.weatherAmount);
            vec3 ambientCol = getFramePaletteAmbientColor();
            #else
            vec3 directCol = getAtmosphereDirectColor(air, 1.0 - receiver.interiorWeight);
            vec3 ambientCol = getAtmosphereAmbientColor(air);
            #endif
            vec3 unusedBacklight;
            vec3 surfaceIllum = applyNightVisionLift(getReceiverLighting(receiver, air, 1.0,
                directCol, ambientCol, unusedBacklight));
            vec3 blockLight = vec3(0.0);
            float blockStrength = getBlockLightStrength(blockAccess);
            if (blockStrength > 0.0) {
                float daylightExposure = getBlockLightDaylightExposure(
                    skyAccess, dot(sunView, up), air.weatherAmount);
                blockLight = getBlockLightColor(surfaceIllum, blockStrength,
                    normalWorld, daylightExposure, blockStrength);
            }
            scene.rgb *= (surfaceIllum + blockLight) * pow2(1.0 - darknessLightFactor);
        }
        #ifdef ENABLE_FOG
        float fog = getFinalSurfaceFogAmount(waterViewPos);
        float rain = isEyeInWater == 0 ? getRainAtmosphereAmount(rainStrength, rainFactor) : 0.0;
        scene.rgb = applyRainFogDesaturation(scene.rgb, rain, fog, 0.26, 0.84, 1.0);
        scene.rgb = mix(scene.rgb, getFinalSurfaceFogColor(waterViewPos, air), fog);
        #endif
        #if CLOUD_STYLE == 2
        scene.rgb = getCloudTranslucentColor(scene.rgb, player);
        #endif
    }
    scene.rgb = applyBlindnessFog(scene.rgb, length(waterViewPos));
    #if REFLECTIONS > 0
    lodSurface = vec4(0.0);
    if (sharedWater) {
        lodSurface = scene;
        // Defer both reflection and base opacity until native coverage is known.
        scene = vec4(0.0);
    }
    #endif
}
