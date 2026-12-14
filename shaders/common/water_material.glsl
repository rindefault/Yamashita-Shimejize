#ifndef YS_WATER_MATERIAL_GLSL
#define YS_WATER_MATERIAL_GLSL
#include "/common/atmosphere_state.glsl"
#include "/common/daylight_balance.glsl"
#include "/common/interior_lighting.glsl"
#include "/common/block_lighting.glsl"
#include "/common/surface_receiver.glsl"
#include "/common/water_facet.glsl"
#include "/common/water_opacity.glsl"
#include "/common/night_vision.glsl"

#if ENABLE_SPECULAR > 0
#include "/common/pixel_specular.glsl"

float getWaterGlintStrength(float solarHeight, float skyUV, float shadowVisibility) {
    float day = smoothstep(-0.06, 0.10, solarHeight);
    float rain = getRainSurfaceTransmission(getAtmosphereWeatherAmount(rainStrength, rainFactor),
        1.0 - getInteriorLightingWeight(skyUV), 1.0 - rainStrength * 0.58);
    return day * shadowVisibility * smoothstep(0.45, 0.90, skyUV) * rain * WATER_SPECULAR_STRENGTH;
}

vec3 getWaterDirectGlint(float skyUV, float shadowVisibility,
                         vec3 player, vec3 normalWorld, float waterSpan,
                         float waterLuma, vec2 atlasSlope, float atlasWeight,
                         vec3 sunView, vec3 upView, vec3 emitter) {
    float solarHeight = dot(sunView, upView);
    float strength = getWaterGlintStrength(solarHeight, skyUV, shadowVisibility);
    if (strength <= 0.001) return vec3(0.0);

    float nearBlend = clamp(atlasWeight, 0.0, 1.0);
    // Energy-conserving roughness: unresolved texel/wave slopes become GGX variance.
    const float rBase = 0.26;
    #if WATER_GLINT_WAVES > 0
        float fineBand = 0.0;
        float midBand = 0.0;
        vec2 procSlope = getWaterAnimatedGlintSlope(player, cameraPosition, frameTimeCounter,
                                                    waterSpan, fineBand, midBand);
        vec2 slope = mix(procSlope, procSlope * 0.40 + atlasSlope, nearBlend);
        float unresolvedVar = (1.0 - fineBand) * 0.032 + (1.0 - midBand) * 0.028;
        float crestWeight = max(fineBand, nearBlend);
    #else
        vec2 slope = atlasSlope * nearBlend;
        float unresolvedVar = (1.0 - nearBlend) * 0.045;
        float crestWeight = max(1.0 - smoothstep(0.45, 1.35, waterSpan), nearBlend);
    #endif
    slope *= max(normalWorld.y, 0.0);
    float slopeLen = length(slope);
    if (slopeLen > 0.55) slope *= 0.55 / slopeLen;

    vec3 glintNormalWorld = safeNormalize(normalWorld - vec3(slope.x, 0.0, slope.y), vec3(0.0, 1.0, 0.0));
    vec3 normalView = safeNormalize(mat3(gbufferModelView) * glintNormalWorld, vec3(0.0, 1.0, 0.0));

    float rEff = clamp(sqrt(rBase * rBase + unresolvedVar), rBase, 0.42);

    float glint = getPixelWaterSpecularTerm(normalView, sunView,
                                            -(mat3(gbufferModelView) * player + gbufferModelView[3].xyz),
                                            rEff, 0.020);
    // Crest-weighted modulation normalized around vanilla water_still mean (0.6945).
    float lumaNorm = clamp(waterLuma / WATER_MEAN_LUMA, 0.72, 1.38);
    float crestBoost = mix(1.0, pow(lumaNorm, 3.2), crestWeight);
    glint *= crestBoost;
    // Soft peak shoulder eliminates the flat white blob while keeping crisp wave glints.
    glint = glint / (1.0 + 0.18 * glint);
    return emitter * (glint * strength);
}
#endif

// Unified open-air water material shared by native and DH meshes via getReceiverLighting.
// baseAlbedoOpacity.rgb carries the actual textured/mean-scaled albedo (0.6945 * biomeTint
// at distance on both meshes), preserving native deep-blue tone and underwater block light.
vec4 getWaterMaterial(vec4 baseAlbedoOpacity, vec2 lightUV, float shadowVisibility,
                      float blockLightStrength, float placedBlockStrength,
                      vec3 player, vec3 normalWorld, float waterSpan,
                      float waterLuma, vec2 atlasSlope, float atlasWeight,
                      vec3 sunView, vec3 upView, float cloudTransmission,
                      float fog, bool applyGlint, AtmosphereState air) {
    vec3 normalView = safeNormalize(mat3(gbufferModelView) * normalWorld, vec3(0.0, 1.0, 0.0));
    vec3 viewPosition = mat3(gbufferModelView) * player + gbufferModelView[3].xyz;
    vec3 viewRay = viewPosition * inversesqrt(max(dot(viewPosition, viewPosition), 1e-8));
    ReceiverInput receiver = getReceiverInput(dot(normalView, sunView), normalWorld.y,
        dot(sunView, upView), dot(viewRay, sunView), lightUV.y, shadowVisibility,
        0.0, 0.0, 0.0, air.weatherAmount, screenBrightness,
        isEyeInWater == 0, FLAT_LIGHTING == 1);
    vec3 directCol = getAtmosphereDirectColor(air, 1.0 - receiver.interiorWeight);
    vec3 ambientCol = getAtmosphereAmbientColor(air);
    vec3 unusedBacklight;
    vec3 surfaceIllum = applyNightVisionLift(getReceiverLighting(receiver, air, cloudTransmission,
        directCol, ambientCol, unusedBacklight));
    vec3 blockLight = vec3(0.0);
    if (blockLightStrength > 0.0) {
        float daylightExposure = getBlockLightDaylightExposure(
            lightUV.y, dot(sunView, upView), air.weatherAmount);
        blockLight = getBlockLightColor(surfaceIllum, blockLightStrength,
            normalWorld, daylightExposure, placedBlockStrength);
    }
    vec3 rgb = baseAlbedoOpacity.rgb * (surfaceIllum + blockLight);
    #if ENABLE_SPECULAR > 0
    if (applyGlint) {
        rgb += getWaterDirectGlint(lightUV.y, shadowVisibility, player,
                                   normalWorld, waterSpan, waterLuma,
                                   atlasSlope, atlasWeight, sunView, upView,
                                   max(directCol, vec3(0.0)));
    }
    #endif
    return vec4(rgb * pow2(1.0 - darknessLightFactor), getWaterOpacity(baseAlbedoOpacity.a, fog));
}

vec4 getWaterMaterial(vec4 baseAlbedoOpacity, vec2 lightUV, float shadowVisibility,
                      float blockLightStrength, float placedBlockStrength,
                      vec3 player, vec3 normalWorld, float waterSpan,
                      float waterLuma, vec2 atlasSlope, float atlasWeight,
                      vec3 sunView, vec3 upView, float cloudTransmission,
                      float fog, bool applyGlint) {
    AtmosphereState air = getAtmosphereSkyState(timeAngle, skyColor, fogColor, rainStrength, rainFactor);
    return getWaterMaterial(baseAlbedoOpacity, lightUV, shadowVisibility,
                            blockLightStrength, placedBlockStrength, player, normalWorld,
                            waterSpan, waterLuma, atlasSlope, atlasWeight, sunView, upView,
                            cloudTransmission, fog, applyGlint, air);
}
#endif
