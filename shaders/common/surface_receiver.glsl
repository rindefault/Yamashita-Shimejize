#ifndef YS_SURFACE_RECEIVER_GLSL
#define YS_SURFACE_RECEIVER_GLSL

vec3 getSurfaceFoliageTransmissionTint(vec3 albedoColor) {
    // Thin leaves transmit some emitter colour even in their darkest channel.
    vec3 pigment = max(albedoColor, vec3(0.0));
    return mix(pigment, vec3(luma(pigment)), 0.45);
}

// Geometry adapters supply cosines, not positions in competing coordinate systems.
// skyUV is the lightmap texel-centre coordinate on both routes. Visibility and
// self-transmission are independent observations, never inferred from pigment.
struct ReceiverInput {
    float normalSun, normalUp, sunUp, raySun;
    float skyAccess, interiorWeight, sunVisibility, visibleDirect, solarEnergy, sunlight;
    float shadowVisibility, foliageAmount, leafAmount, leafSelfTransmission, brightness;
    bool air, flatResponse, bakedAmbientFace;
};

ReceiverInput getReceiverInput(float normalSun, float normalUp, float sunUp, float raySun,
    float skyUV, float shadowVisibility, float foliageAmount, float leafAmount,
    float leafSelfTransmission, float weather, float brightness, bool air, bool flatResponse) {
    float sky = clamp((skyUV - 0.03125) * (16.0 / 15.0), 0.0, 1.0);
    float skyAccess = sky * sky * (3.0 - 2.0 * sky);
    float interiorWeight = getInteriorLightingWeight(skyUV);
    float sunVisibility = smoothstep(-0.06, 0.10, sunUp);
    float visibleDirect = mix(1.0, clamp(shadowVisibility, 0.0, 1.0), clamp(SHADOW_DARKNESS, 0.0, 1.0));
    float leafDirectVisibility = max(visibleDirect, clamp(leafSelfTransmission, 0.0, 1.0) * clamp(FOLIAGE_TRANSLUCENCY, 0.0, 1.0));
    float materialDirectVisibility = mix(visibleDirect, leafDirectVisibility, foliageAmount * leafAmount);
    float solarEnergy = sunVisibility * getRainSurfaceTransmission(weather, 1.0 - interiorWeight, 1.0 - weather * 0.86);
    return ReceiverInput(normalSun, normalUp, sunUp, raySun, skyAccess, interiorWeight,
        sunVisibility, visibleDirect, solarEnergy, skyAccess * solarEnergy * materialDirectVisibility,
        shadowVisibility, foliageAmount, leafAmount, leafSelfTransmission, clamp(brightness, 0.0, 1.0), air, flatResponse, false);
}

vec3 getReceiverBalancedAmbientColor(vec3 ambientColor, float daylightBalance, float highSunBalance) {
    ambientColor *= mix(1.0, 1.18, daylightBalance);
    ambientColor *= mix(1.0, 1.16, highSunBalance);
    return ambientColor;
}

float getReceiverHemisphere(float normalUp, float foliageAmount, float leafAmount,
    bool bakedAmbientFace, bool flatResponse) {
    if (flatResponse) return 1.0;
    float hemisphere = mix(0.70, 1.10, clamp(normalUp * 0.5 + 0.5, 0.0, 1.0));
    hemisphere = mix(hemisphere, mix(1.10, 1.04, leafAmount), foliageAmount);
    return bakedAmbientFace ? 1.0 : hemisphere;
}

float getReceiverSolidDiffuse(float normalSun, float normalUp, float grazingLight) {
    float solidDiffuse = max(normalSun, 0.0);
    return solidDiffuse + 0.24 * grazingLight * max(normalUp, 0.0) * (1.0 - solidDiffuse);
}

vec3 getReceiverSkyAmbient(AtmosphereState atmosphere, vec3 balancedAmbient, vec3 shadeTint,
    float hemisphere, float skyAccess, float sunVisibility, float exteriorWeight) {
    vec3 runtimeAmbient = balancedAmbient + getAtmosphereRuntimeSkyResponse(atmosphere, balancedAmbient);
    return runtimeAmbient * shadeTint * hemisphere * skyAccess
         * getRainSurfaceAmbientScale(atmosphere.weatherAmount, sunVisibility, exteriorWeight);
}

vec3 getReceiverCaveAmbient(float brightness, float skyAccess, float interiorWeight) {
    vec3 caveAmbient = vec3(0.018 + brightness * 0.032) * (1.0 - skyAccess);
    return caveAmbient * getInteriorMinimumLightTint(interiorWeight);
}

// Evaluates air-space ambient (sky + cave) and direct sunlight for a given linear
// skylight factor (0..1), reusing the exact balance/diffuse/cave helpers above.
void getReceiverDiffuseComponents(AtmosphereState atmosphere, float skyLinear,
    float normalSun, float normalUp, float sunUp, float sunVisibility, float solarEnergy,
    float brightness, bool isLeaf, bool flatResponse, float directScale,
    out vec3 ambientTerm, out vec3 directTerm) {
    float skyAccess = skyLinear * skyLinear * (3.0 - 2.0 * skyLinear);
    float interiorWeight = 1.0 - smoothstep(0.10, 0.40, skyLinear);
    float exteriorWeight = 1.0 - interiorWeight;
    float weather = atmosphere.weatherAmount;
    float daylightBalance = getClearDaylightWeight(atmosphere.solarHeight, weather) * exteriorWeight;
    float highSunBalance = getClearHighSunWeight(atmosphere.solarHeight, weather) * exteriorWeight;
    float foliage = isLeaf ? 1.0 : 0.0;
    float hemisphere = getReceiverHemisphere(normalUp, foliage, foliage, false, flatResponse);
    vec3 balancedAmbient = getReceiverBalancedAmbientColor(
        getAtmosphereAmbientColor(atmosphere), daylightBalance, highSunBalance);
    vec3 skyAmbient = getReceiverSkyAmbient(
        atmosphere, balancedAmbient, vec3(1.0), hemisphere, skyAccess, sunVisibility, exteriorWeight);
    vec3 caveAmbient = getReceiverCaveAmbient(clamp(brightness, 0.0, 1.0), skyAccess, interiorWeight);
    ambientTerm = skyAmbient + caveAmbient;
    directTerm = vec3(0.0);
    if (skyAccess > 0.0 && solarEnergy > 0.0 && !isLeaf && directScale > 0.0) {
        float upperLight = clamp(sunUp, 0.0, 1.0);
        float grazingLight = 1.0 - smoothstep(0.15, 0.65, upperLight);
        float diffuseResponse = flatResponse ? 1.0 : getReceiverSolidDiffuse(normalSun, normalUp, grazingLight);
        if (diffuseResponse > 0.0) {
            vec3 lightCol = getBalancedDirectColor(
                getAtmosphereDirectColor(atmosphere, exteriorWeight), daylightBalance, highSunBalance);
            directTerm = (skyAccess * solarEnergy * 0.80 * diffuseResponse * directScale) * lightCol;
        }
    }
}

// The adapter selects the palette and optionally samples cloud transmission.
// Native consumers also use the balanced direct/ambient colours after this call.
vec3 getReceiverLighting(ReceiverInput r, AtmosphereState atmosphere, float cloudTransmission,
    inout vec3 lightColor, inout vec3 ambientColor, out vec3 foliageBacklight) {
    float exteriorWeight = 1.0 - r.interiorWeight;
    float weather = atmosphere.weatherAmount;
    float daylightBalance = r.air ? getClearDaylightWeight(atmosphere.solarHeight, weather) * exteriorWeight : 0.0;
    float highSunBalance = r.air ? getClearHighSunWeight(atmosphere.solarHeight, weather) * exteriorWeight : 0.0;

    ambientColor = getReceiverBalancedAmbientColor(ambientColor, daylightBalance, highSunBalance);
    lightColor = getBalancedDirectColor(lightColor, daylightBalance, highSunBalance);
    lightColor *= cloudTransmission;

    float hemisphere = getReceiverHemisphere(
        r.normalUp, r.foliageAmount, r.leafAmount, r.bakedAmbientFace, r.flatResponse);
    float baseDiffuse = max(r.normalSun, 0.0);
    float leafDiffuse = mix(0.40 + 0.60 * baseDiffuse, 1.0, clamp(FOLIAGE_TRANSLUCENCY, 0.0, 1.0));
    float upperLight = clamp(r.sunUp, 0.0, 1.0);
    float upperLightBlend = smoothstep(0.15, 0.65, upperLight);
    float grazingLight = 1.0 - upperLightBlend;
    float solidDiffuse = getReceiverSolidDiffuse(r.normalSun, r.normalUp, grazingLight);
    float bladeWrap = 0.64 + 0.22 * abs(r.normalSun);
    float bladeDiffuse = mix(bladeWrap, max(upperLight, bladeWrap), upperLightBlend);
    float diffuseResponse = mix(solidDiffuse, mix(bladeDiffuse, leafDiffuse, r.leafAmount), r.foliageAmount);
    if (r.flatResponse) diffuseResponse = 1.0;

    float forwardScatter = max(r.raySun, 0.0);
    forwardScatter *= forwardScatter;
    forwardScatter *= forwardScatter;
    float bladeTransmission = mix(0.40, 0.64, grazingLight);
    float leafTransmission = mix(0.22, 0.34, grazingLight);
    float transmission = r.foliageAmount * mix(bladeTransmission, leafTransmission, r.leafAmount)
                       * forwardScatter * FOLIAGE_TRANSLUCENCY;
    vec3 shadeTint = mix(vec3(1.0), vec3(0.92, 0.99, 1.08),
        clamp(SHADOW_BLUENESS, 0.0, 1.0) * (1.0 - r.visibleDirect) * r.sunVisibility);
    vec3 skyAmbient = getReceiverSkyAmbient(
        atmosphere, ambientColor, shadeTint, hemisphere, r.skyAccess, r.sunVisibility, exteriorWeight);
    vec3 caveAmbient = getReceiverCaveAmbient(r.brightness, r.skyAccess, r.interiorWeight);
    vec3 transmissionColor = lightColor * mix(vec3(1.0), vec3(1.08, 1.0, 0.78), grazingLight);
    foliageBacklight = vec3(0.0);
    if (r.foliageAmount > 0.0) {
        float transmissionCore = forwardScatter * forwardScatter;
        float shadow = clamp(r.shadowVisibility, 0.0, 1.0);
        float leafVisibility = max(shadow, clamp(r.leafSelfTransmission, 0.0, 1.0));
        float transmissionVisibility = r.skyAccess * r.sunVisibility
            * getRainSurfaceTransmission(weather, exteriorWeight, pow2(1.0 - weather))
            * mix(shadow, leafVisibility, r.leafAmount);
        float leafCore = (0.20 + 0.80 * forwardScatter) * (1.0 - 0.75 * max(r.normalSun, 0.0));
        float materialCore = mix(0.24 * transmissionCore, 0.44 * leafCore, r.leafAmount);
        foliageBacklight = transmissionColor * 0.80 * transmissionVisibility * r.foliageAmount
                        * materialCore * clamp(FOLIAGE_TRANSLUCENCY, 0.0, 1.5);
    }
    vec3 direct = r.sunlight * 0.80 * (lightColor * diffuseResponse + transmissionColor * transmission);
    return max(skyAmbient + caveAmbient + direct, vec3(0.0));
}
#endif
