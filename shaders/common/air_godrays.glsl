#ifndef YS_AIR_GODRAYS_GLSL
#define YS_AIR_GODRAYS_GLSL

#include "/common/volume_depth.glsl"
#include "/common/volume_scene.glsl"
#include "/common/volume_dh_depth.glsl"
#include "/common/pixel_style.glsl"
#include "/common/noon_lighting.glsl"

float getAirVolumeVisibilityPhase(vec2 coord) {
    // Use the actual quarter render grid, also at odd viewport sizes. This
    // phase chooses a position inside a march interval; it does not quantize
    // radiance or introduce another display-dither grid. The rank permutation
    // is static, centred on 0.5 and independent of final palette selection.
    vec2 cacheSize = max(floor(vec2(viewWidth, viewHeight) * 0.25), vec2(1.0));
    vec2 cell = floor(coord * cacheSize);
    return getPixelOrderedThreshold(cell.yx + vec2(1.0, 2.0));
}

float getAirVolumePhase(float viewLight, float clearDayWeight) {
    // Keep the broad moist twilight/overcast response. In clear daylight,
    // concentrate scattering towards the source instead of whitening the
    // whole authored sky and the shaded cloud body with a uniform pedestal.
    float forwardHemisphere = clamp(viewLight * 0.5 + 0.5, 0.0, 1.0);
    float broadPhase = 0.32 + 0.68 * forwardHemisphere * forwardHemisphere;
    float forward = max(viewLight, 0.0);
    forward *= forward;
    forward *= forward;
    forward *= forward;
    return mix(broadPhase, 0.06 + 0.54 * forward, clearDayWeight);
}

float getAirCloudRadianceTransmission(float displayTransmission, float visibilityAmount) {
    // Surface/cloud lighting is still display-referred. Convert its direct
    // light attenuation together with the source colour to the linear domain
    // of this cache. Geometric PCF visibility is coverage, not encoded colour,
    // and deliberately does NOT receive this power conversion.
    float transmission = mix(1.0, clamp(displayTransmission, 0.0, 1.0), visibilityAmount);
    return pow(transmission, 2.2);
}

vec3 getAirVolumeLight(vec2 coord, VolumeSceneRay volumeScene) {
#if !defined(YS_SHADOW_DATA_ACTIVE) || ENABLE_GODRAYS == 0
    return vec3(0.0);
#else
    if (GODRAYS_STRENGTH <= 0.0) return vec3(0.0);
    AtmosphereState atmosphere = getAtmosphereSkyState(
        timeAngle, skyColor, fogColor, rainStrength, rainFactor);
    float horizonShadowFade = smoothstep(0.005, 0.06, atmosphere.solarHeight);
    float daylight = atmosphere.daylightAmount * horizonShadowFade;
    float weatherTransmission = getRainSolarTransmission(atmosphere.weatherAmount);
    if (daylight * weatherTransmission < 0.002) return vec3(0.0);

    float depth = volumeScene.depth;
    vec4 viewPosition = gbufferProjectionInverse * vec4((coord) * 2.0 - 1.0,
                                                       depth * 2.0 - 1.0, 1.0);
    vec3 viewEnd = viewPosition.xyz / max(viewPosition.w, 0.00001);
    vec3 playerRay = mat3(gbufferModelViewInverse) * viewEnd;
    vec3 playerOrigin = viewToPlayer(vec3(0.0));
    float rayLength = length(playerRay);
    if (rayLength < 0.05) return vec3(0.0);
    vec3 rayDirection = playerRay / rayLength;
    float endDistance = applyVolumeDhEndDistance(coord, depth, rayLength);
    if (endDistance < 0.05) return vec3(0.0);
    float volumeDistance = getVolumeIntegrationLength(endDistance);
    vec3 worldLightDirection = normalize(mat3(gbufferModelViewInverse)
                                       * shadowLightPosition);
    float viewLight = clamp(dot(rayDirection, worldLightDirection), -1.0, 1.0);
    float lowSun = getAtmosphereLowSunWeight(atmosphere.solarHeight);
    // Dry dawn air keeps its scattering directed towards the sun. Waiting
    // until high elevation left a broad warm floor over the finished sky and
    // clouds. Full storm and noon retain the same phase; transport is unchanged.
    float clearDayWeight = smoothstep(-0.08, 0.16, atmosphere.solarHeight)
        * (1.0 - atmosphere.weatherAmount);
    float phase = getAirVolumePhase(viewLight, clearDayWeight);
    float mistDensity = getAtmosphereLowMistDensity(
        atmosphere.solarHeight, atmosphere.weatherAmount);
    // Keep shafts and their source colour, but reduce the broad clear-noon
    // veil. Use this same density for optical weights and glass intervals.
    float clearAirDensity = mix(0.0050, 0.0035,
        getClearHighSunWeight(atmosphere.solarHeight, atmosphere.weatherAmount));
    #if GODRAYS_QUALITY <= 1
        const int MAX_SAMPLES = 12;
    #elif GODRAYS_QUALITY == 2
        const int MAX_SAMPLES = 14;
    #else
        const int MAX_SAMPLES = 24;
    #endif
    // Heavy rain/snow heavily attenuates volumetric shafts: cap active steps
    // cleanly at 6 while keeping a constant GLSL 120 loop bound and 0.28 transmission.
    int activeSamples = (rainStrength > 0.75 && MAX_SAMPLES > 6) ? 6 : MAX_SAMPLES;
    float invActiveSamples = 1.0 / float(activeSamples);
    float accumulatedLight = 0.0;
    float transmittance = 1.0;
    float previousDistance = 0.0;
    float visibilityPhase = getAirVolumeVisibilityPhase(coord);
    #if CLOUD_STYLE == 2 && CLOUD_SHADOWS > 0
        float cloudVisibilityAmount = smoothstep(0.015, 0.10,
                                                 max(atmosphere.solarHeight, 0.0));
        float cloudPreviousDistance = 0.0;
        float cloudNextDistance = 0.0;
        float cloudNextTransmission = 1.0;
        if (cloudVisibilityAmount > 0.0) {
            cloudNextTransmission = getAirCloudRadianceTransmission(
                getCloudSunTransmission(playerOrigin + cameraPosition, worldLightDirection),
                cloudVisibilityAmount);
        }
        float cloudPreviousTransmission = cloudNextTransmission;
        int cloudNextStep = 0;
    #endif
    for (int i = 0; i < MAX_SAMPLES; i++) {
        if (i >= activeSamples) break;
        float intervalEnd = float(i + 1) * invActiveSamples;
        intervalEnd = intervalEnd * intervalEnd * volumeDistance;
        float stepLength = intervalEnd - previousDistance;
        float sampleDistance = previousDistance + stepLength * 0.5;
        // All rays sampling exactly at 0.5 made each shadow crossing change
        // in a coherent screen-wide layer. Stratify the geometry query inside
        // the SAME interval instead. Density, optical weights, cloud queries
        // and front/back glass integration retain their midpoint contract.
        float visibilityDistance = previousDistance + stepLength * visibilityPhase;
        vec3 samplePosition = playerOrigin + rayDirection * visibilityDistance;
        float visibility = getVolumetricShadowVisibilityAt(samplePosition);
        #if CLOUD_STYLE == 2 && CLOUD_SHADOWS > 0
            // Clouds are a broad, softened field, unlike the thin geometry
            // in the shadow map. Reuse four integration steps per cloud
            // interval; all terrain visibility samples remain unchanged.
            // Including both endpoints keeps interpolation continuous at
            // cache boundaries, with no random or frame-dependent offsets.
            if (i == cloudNextStep) {
                cloudPreviousDistance = cloudNextDistance;
                cloudPreviousTransmission = cloudNextTransmission;
                cloudNextStep = i + 4 < activeSamples ? i + 4 : activeSamples;
                float cloudEnd = float(cloudNextStep) * invActiveSamples;
                cloudNextDistance = cloudEnd * cloudEnd * volumeDistance;
                if (cloudVisibilityAmount > 0.0) {
                    cloudNextTransmission = getAirCloudRadianceTransmission(
                        getCloudSunTransmission(
                            playerOrigin + rayDirection * cloudNextDistance + cameraPosition,
                            worldLightDirection), cloudVisibilityAmount);
                }
            }
            float cloudWeight = (sampleDistance - cloudPreviousDistance)
                              / max(cloudNextDistance - cloudPreviousDistance, 0.0001);
            float cloudTransmission = mix(cloudPreviousTransmission,
                cloudNextTransmission, clamp(cloudWeight, 0.0, 1.0));
            visibility *= cloudTransmission;
        #endif
        float lowerAir = getAtmosphereMistHeightWeight(rayDirection.y * sampleDistance);
        float nearParticipation = sampleDistance / (sampleDistance + 6.0);
        // Clear-air scattering remains present at noon. Low-sun moisture is
        // counted once here, not boosted by 1.8 on top of its aerial-fog veil.
        float density = clearAirDensity + mistDensity * lowerAir * nearParticipation;
        // At low sun, dense-looking light belongs between trees, not on the
        // first few foreground texels. Apply the smooth near-camera onset to
        // clear air as well as moisture: damping only the latter left a large
        // additive pedestal even on a surface four blocks from the camera.
        // Beyond sixteen blocks the local density and all visibility queries
        // are unchanged by this low-sun onset.
        density *= mix(1.0, smoothstep(0.0, 16.0, sampleDistance), lowSun);
        float stepTransmission = exp(-density * stepLength);
        visibility *= getVolumeIntervalTransmission(volumeScene, previousDistance,
            stepLength, density, stepTransmission);
        accumulatedLight += transmittance * (1.0 - stepTransmission) * visibility;
        transmittance *= stepTransmission;
        previousDistance = intervalEnd;
    }
    // AIR ONLY: the cache now contains linear radiance. Composite2 decodes
    // scene RGB before adding it and re-encodes afterward; water retains its
    // separate existing contract. This lights dark gaps without adding the
    // same display-RGB pedestal to an already bright dawn sky.
    vec3 directRadiance = pow(max(getAtmosphereDirectColor(atmosphere, 1.0), vec3(0.0)), vec3(2.2));
    return directRadiance * accumulatedLight * phase
         * daylight * weatherTransmission * GODRAYS_STRENGTH * mix(1.20, 1.05, lowSun);
#endif
}

vec3 getAirVolumeLight(vec2 coord) {
    return getAirVolumeLight(coord, getVolumeSceneRay(coord));
}

#endif
