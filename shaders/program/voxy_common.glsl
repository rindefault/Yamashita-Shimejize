#ifndef YS_VOXY_COMMON_GLSL
#define YS_VOXY_COMMON_GLSL
#define YS_VOXY_PATCH
#define YS_GLSL_MODERN

#include "/shader.h"

#include "/common/math.glsl"
#include "/common/material_ids.glsl"
#include "/common/emissive_surface.glsl"
#include "/common/furnace_material.glsl"
#include "/common/atmosphere_state.glsl"
#include "/common/atmosphere_fog.glsl"
#include "/common/nether_atmosphere.glsl"
#include "/common/interior_lighting.glsl"
#include "/common/daylight_balance.glsl"
#include "/common/surface_receiver.glsl"
#include "/common/block_lighting.glsl"
#include "/common/night_vision.glsl"
#include "/common/blindness_fog.glsl"
#ifdef THE_END
#include "/common/end_ambient.glsl"
#endif
#include "/common/pixel_style.glsl"

vec3 ysVoxyFaceNormal(uint face) {
    uint axis = face >> 1u;
    float direction = float(int(face & 1u) * 2 - 1);

    if (axis == 0u) return vec3(0.0, direction, 0.0);
    if (axis == 1u) return vec3(0.0, 0.0, direction);
    return vec3(direction, 0.0, 0.0);
}

float ysVoxyFaceLight(vec3 faceNormal) {
    #if FLAT_LIGHTING == 1
        return 1.0;
    #endif

    if (faceNormal.y > 0.5) return 1.0;
    if (faceNormal.y < -0.5) return 0.50;
    if (abs(faceNormal.z) > 0.5) return 0.80;
    return 0.60;
}

vec3 ysVoxyViewPosition() {
    vec2 viewportSize = max(vec2(viewWidth, viewHeight), vec2(1.0));
    vec3 ndc = vec3((gl_FragCoord.xy / viewportSize), gl_FragCoord.z) * 2.0 - 1.0;
    vec4 viewPosition = vxProjInv * vec4(ndc, 1.0);
    float safeW = abs(viewPosition.w) > 0.00001
        ? viewPosition.w
        : (viewPosition.w < 0.0 ? -0.00001 : 0.00001);
    return viewPosition.xyz / safeW;
}

float ysVoxyFogDistance(vec3 viewPosition) {
    if (fogShape == 1) {
        vec3 worldUp = upPosition / max(length(upPosition), 0.00001);
        float verticalDistance = dot(viewPosition, worldUp);
        float horizontalDistance = sqrt(max(dot(viewPosition, viewPosition)
                                         - verticalDistance * verticalDistance, 0.0));
        return max(horizontalDistance, abs(verticalDistance));
    }
    return length(viewPosition);
}

float ysVoxySmoothRange(float value, float rangeStart, float rangeEnd) {
    float safeEnd = max(rangeEnd, rangeStart + 0.001);
    return smoothstep(rangeStart, safeEnd, value);
}

float ysVoxyFogAmount(vec3 viewPosition) {
    #ifndef ENABLE_FOG
        return 0.0;
    #else
        float viewDistance = ysVoxyFogDistance(viewPosition);

        // Submerged visibility is controlled by the runtime medium. Extending
        // it to the LOD range produces clear distant terrain through water or
        // lava, unlike the vanilla and near-terrain paths.
        if (isEyeInWater != 0) {
            return ysVoxySmoothRange(viewDistance, max(fogStart, 0.0), max(fogEnd, 1.0));
        }

        #ifdef THE_NETHER
            return getNetherAirFogDistance(viewDistance, fogStart, fogEnd);
        #elif defined THE_END
            float endStart = max(max(fogStart, far * 0.20), 1.0);
            float endLimit = max(max(fogEnd, far * 3.0), endStart + 64.0);
            return ysVoxySmoothRange(viewDistance, endStart, endLimit);
        #elif defined OVERWORLD
            float relativeHeight = dot(viewPosition, normalize(upPosition));
            return 1.0 - getOverworldSurfaceVisibility(
                viewDistance, relativeHeight, far, timeAngle, rainStrength, rainFactor);
        #else
            return ysVoxySmoothRange(viewDistance, max(fogStart, 0.0), max(fogEnd, 1.0));
        #endif
    #endif
}

vec3 ysVoxyFogColor(vec3 viewPosition) {
    if (isEyeInWater == 1) return fogColor;
    if (isEyeInWater == 2) {
        float baseLuma = clamp(dot(fogColor, vec3(0.299, 0.587, 0.114)), 0.0, 1.0);
        float warmMask = smoothstep(0.14, 0.92, fogColor.r - fogColor.b)
                       * smoothstep(0.04, 0.70, fogColor.g)
                       * smoothstep(0.02, 0.85, baseLuma);
        vec3 lavaFog = mix(vec3(0.82, 0.20, 0.02), vec3(1.00, 0.42, 0.08), 0.52 + 0.24 * baseLuma);
        return mix(lavaFog, fogColor, warmMask);
    }
    if (isEyeInWater == 3) {
        return mix(fogColor, vec3(0.90, 0.94, 0.98), 0.08);
    }
    #ifdef OVERWORLD
        vec3 viewRay = normalize(viewPosition);
        vec3 voxyUp = normalize(upPosition);
        vec3 voxySun = normalize(sunPosition);
        float viewUpDot = clamp(dot(viewRay, voxyUp), 0.0, 1.0);
        float viewLightDot = clamp(dot(viewRay, voxySun), 0.0, 1.0);
        AtmosphereState atmosphere = getAtmosphereSkyState(
            timeAngle, skyColor, fogColor, rainStrength, rainFactor);
        return getStyledAtmosphereColor(evaluateAtmosphereFog(
            atmosphere, viewUpDot, viewLightDot), gl_FragCoord.xy);
    #elif defined(THE_NETHER)
        return getNetherAirFogColor(fogColor);
    #else
        return fogColor;
    #endif
}

vec2 ysVoxyNormalizedLight(vec2 lightmapUV) {
    // VoxyFragmentParameters.lightMap is already an inset vanilla-lightmap UV
    // (8/256 .. 248/256), not an integer or zero-to-one light level.
    return clamp((lightmapUV - 0.03125) * (16.0 / 15.0), 0.0, 1.0);
}

vec3 ysVoxyLightmap(vec2 lightmapUV) {
    // Voxy invokes the patch after helper invocations may have been removed,
    // so implicit-derivative texture() calls are not valid in API version 1.
    return textureLod(lightmap, clamp(lightmapUV, vec2(0.03125), vec2(0.96875)), 0.0).rgb;
}

vec3 ysVoxyShadeSurface(
    vec3 baseColor,
    vec3 faceNormal,
    vec2 lightmapUV,
    float emissionMask,
    float materialId,
    float emissiveSupport
) {
    vec2 normalizedLight = ysVoxyNormalizedLight(lightmapUV);
    vec3 litColor;
    #ifdef OVERWORLD
        AtmosphereState atmosphere = getAtmosphereSkyState(
            timeAngle, skyColor, fogColor, rainStrength, rainFactor);
        float exteriorWeight = 1.0 - getInteriorLightingWeight(lightmapUV.y);
        vec3 ambient = getAtmosphereAmbientColor(atmosphere);
        vec3 direct = getAtmosphereDirectColor(atmosphere, exteriorWeight);
        // Match near-surface daylight before adding the runtime sky response.
        float daylightBalance = isEyeInWater == 0
            ? getClearDaylightWeight(atmosphere.solarHeight, atmosphere.weatherAmount)
              * exteriorWeight : 0.0;
        direct *= mix(1.0, 0.78, daylightBalance);
        ambient *= mix(1.0, 1.18, daylightBalance);

        // Keep distant receivers on the same high-sun direct/sky balance as
        // near geometry; source controls and runtime sky response stay separate.
        float highSunBalance = isEyeInWater == 0
            ? getClearHighSunWeight(atmosphere.solarHeight, atmosphere.weatherAmount)
              * exteriorWeight : 0.0;
        direct *= mix(1.0, 0.74, highSunBalance);
        ambient *= mix(1.0, 1.16, highSunBalance);
        float skyAccess = normalizedLight.y;
        skyAccess = skyAccess * skyAccess * (3.0 - 2.0 * skyAccess);
        float hemisphere = mix(0.70, 1.10, clamp(faceNormal.y * 0.5 + 0.5, 0.0, 1.0));
        float diffuse = max(dot(faceNormal, getAtmosphereSunDirection(timeAngle)), 0.0);
        float grazingLight = 1.0 - smoothstep(0.15, 0.65, max(atmosphere.solarHeight, 0.0));
        diffuse += 0.24 * grazingLight * max(faceNormal.y, 0.0) * (1.0 - diffuse);
        #if FLAT_LIGHTING == 1
            hemisphere = 1.0;
            diffuse = 1.0;
        #endif
        float daylight = smoothstep(-0.06, 0.10, atmosphere.solarHeight);
        float solarEnergy = daylight * getRainSurfaceTransmission(atmosphere.weatherAmount,
            exteriorWeight, 1.0 - atmosphere.weatherAmount * 0.86);
        ambient += getAtmosphereRuntimeSkyResponse(atmosphere, ambient);
        ambient *= getRainSurfaceAmbientScale(atmosphere.weatherAmount, daylight, exteriorWeight);
        // Voxy's far geometry has no local shadow-map receiver. Use the same
        // exposed-surface irradiance as terrain without inventing LOD shadows.
        vec3 skyLighting = ambient * hemisphere * skyAccess
                         + direct * skyAccess * solarEnergy * diffuse * 0.80
                         + getReceiverCaveAmbient(clamp(screenBrightness, 0.0, 1.0),
                               skyAccess, 1.0 - exteriorWeight);
        skyLighting = applyNightVisionLift(skyLighting);
        float daylightExposure = getBlockLightDaylightExposure(lightmapUV.y,
            atmosphere.solarHeight, atmosphere.weatherAmount);
        float blockStrength = getFurnaceBlockStrength(materialId, normalizedLight.x, emissiveSupport);
        float placedStrength = blockStrength;
        if (emissionMask > 0.0 || blockStrength != normalizedLight.x) placedStrength = 0.0;
        vec3 torchLighting = getBlockLightColor(skyLighting, blockStrength,
            faceNormal, daylightExposure, placedStrength);
        litColor = baseColor * (skyLighting + torchLighting) * pow2(1.0 - darknessLightFactor);
    #else
        float flattenFaces = clamp(normalizedLight.x * 0.42 + emissionMask * 0.82, 0.0, 1.0);
        float faceLight = mix(ysVoxyFaceLight(faceNormal), 1.0, flattenFaces);
        vec3 runtimeLight = ysVoxyLightmap(lightmapUV);
        #ifdef THE_NETHER
            // Native terrain and translucent surfaces share cavern ambient and nightVision floor.
            float ambientScale = mix(0.38, 1.0, max(lightmapUV.x, lightmapUV.y));
            runtimeLight = getNetherCavernAmbient(runtimeLight, lightmapUV.x, ambientScale, isEyeInWater);
            runtimeLight = max(runtimeLight, vec3(0.72, 0.66, 0.62) * clamp(nightVision, 0.0, 1.0));
        #elif defined(THE_END)
            runtimeLight = getEndAmbient(runtimeLight);
        #endif
        litColor = baseColor * runtimeLight * faceLight;
    #endif

    // Emissive materials retain their texel hue instead of becoming white or
    // being darkened by the approximate far-geometry face lighting.
    vec3 emissiveFloor = baseColor * mix(0.72, 0.94, emissionMask);
    return mix(litColor, max(litColor, emissiveFloor), emissionMask * 0.66);
}

vec3 ysVoxyApplyFog(vec3 sceneColor, vec3 viewPosition, float fogAmount) {
    #if defined(OVERWORLD) && defined(ENABLE_FOG)
        if (isEyeInWater == 0) {
            sceneColor = applyRainFogDesaturation(sceneColor,
                getRainAtmosphereAmount(rainStrength, rainFactor),
                fogAmount, 0.26, 0.84, 1.0);
        }
    #endif
    return applyBlindnessFog(mix(sceneColor, ysVoxyFogColor(viewPosition), fogAmount),
        length(viewPosition));
}

vec3 ysVoxyApplyFog(vec3 sceneColor, vec3 viewPosition) {
    float fogAmount = getStyledFogAmount(ysVoxyFogAmount(viewPosition), gl_FragCoord.xy);
    return ysVoxyApplyFog(sceneColor, viewPosition, fogAmount);
}

#endif
