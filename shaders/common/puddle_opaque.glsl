#ifndef YS_PUDDLE_OPAQUE_GLSL
#define YS_PUDDLE_OPAQUE_GLSL

// With SSR disabled, a puddle is an opaque surface material. Finish it in
// that draw, before clouds, glass, entities and the hand are composited.
// No foreground-colour attachment, extra pass or second shadow lookup.
#if defined(OVERWORLD) && defined(IS_GBUFFERS_TERRAIN) && ENABLE_PUDDLES > 0 && REFLECTIONS == 0
#include "/common/puddle_tint.glsl"
#include "/common/receiver_sun.glsl"
vec3 applyUnreflectedPuddleColor(
    vec3 color, float puddleMask, float rimMask, float puddleFogFade,
    vec3 directPuddleSpecular
) {
    float bodyMask = smoothstep(0.10, 0.34, puddleMask);
    float flatViewMask = 1.0 - rimMask;
    float wetDarken = (bodyMask * 0.034 + puddleMask * mix(0.010, 0.026, rimMask)) * puddleFogFade;
    float waterOpacity = clamp(WATER_A, 0.0, 1.0);
    vec3 tint = getPuddleBaseTint();
    vec3 puddleTint = mix(color, tint, waterOpacity * 0.42);
    float tintAmount = puddleMask *
        (0.08 + 0.16 * bodyMask + 0.14 * flatViewMask) * waterOpacity * puddleFogFade;
    color *= 1.0 - wetDarken;
    color = mix(color, puddleTint, clamp(tintAmount, 0.0, 0.44));
    color += directPuddleSpecular;
    return color;
}

vec3 applyOpaquePuddleMaterial(
    vec3 color, float materialPuddleMask, vec3 playerPosition,
    float appliedFog, float surfaceShadowVisibility
) {
    float puddleWetness = smoothstep(0.05, 0.24, max(rainStrength, wetness));
    // Preserve the former RGBA8 material-mask precision without reading the
    // current attachment. Alpha stores the same value for other consumers.
    float puddleMask = floor(clamp(materialPuddleMask, 0.0, 1.0)
        * EFFECT_METADATA_PUDDLE_SCALE * 255.0 + 0.5)
        / (255.0 * EFFECT_METADATA_PUDDLE_SCALE) * puddleWetness;
    if (puddleMask <= 0.12) return color;
    float puddleFogFade = 1.0 - clamp(appliedFog, 0.0, 1.0);
    if (puddleFogFade <= 0.0) return color;
    vec3 fragPos = playerToView(playerPosition);
    vec3 puddleNormal = normalize(rotateWorldToView(vec3(0.0, 1.0, 0.0)));
    vec3 viewDirection = -fragPos * inversesqrt(max(dot(fragPos, fragPos), 1e-8));
    float puddleNoV = clamp(abs(dot(puddleNormal, viewDirection)), 0.0, 1.0);
    float rimMask = smoothstep(0.04, 0.95, 1.0 - puddleNoV);
    vec3 directPuddleSpecular = vec3(0.0);
    #if ENABLE_SPECULAR > 0
        AtmosphereState puddleAtmosphere = getAtmosphereSkyState(
            timeAngle, skyColor, fogColor, rainStrength, rainFactor);
        float directSkyVisibility = puddleAtmosphere.daylightAmount
            * (1.0 - puddleAtmosphere.weatherAmount * 0.82);
        if (directSkyVisibility > 0.0 && WET_SPECULAR_STRENGTH > 0.0) {
            vec3 specularPosition =
                (floor((playerPosition + cameraPosition) * 16.0) + 0.5) / 16.0
                - cameraPosition;
            specularPosition.y = playerPosition.y;
            vec3 puddleSunVec, puddleUpVec;
            getSunAndUpVectors(timeAngle, puddleSunVec, puddleUpVec);
            float specularTerm = getPixelWaterSpecularTerm(
                puddleNormal, puddleSunVec, -playerToView(specularPosition),
                0.32, 0.025);
            float bodyMask = smoothstep(0.10, 0.34, puddleMask);
            directPuddleSpecular = getAtmosphereDirectColor(puddleAtmosphere) * specularTerm
                * surfaceShadowVisibility * directSkyVisibility
                * (WET_SPECULAR_STRENGTH * 0.60) * bodyMask * puddleMask * puddleFogFade;
        }
    #endif
    return applyUnreflectedPuddleColor(color, puddleMask, rimMask, puddleFogFade,
        directPuddleSpecular);
}
#endif

#endif
