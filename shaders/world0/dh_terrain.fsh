#version 330 compatibility
#define YS_GLSL_MODERN
/* RENDERTARGETS: 0,15 */
#define OVERWORLD
#include "/shader.h"
uniform mat4 gbufferModelViewInverse, gbufferModelView;
uniform vec3 cameraPosition;
uniform float timeAngle, rainStrength, rainFactor, screenBrightness, darknessLightFactor;
uniform vec3 skyColor, fogColor;
#include "/common/receiver_sun.glsl"
uniform int isEyeInWater;
#include "/common/math.glsl"
#include "/common/blindness_fog.glsl"
#include "/common/night_vision.glsl"
#include "/common/atmosphere_state.glsl"
#if defined(IS_IRIS) && defined(IRIS_FEATURE_BLOCK_EMISSION_ATTRIBUTE)
#include "/common/frame_palette_read.glsl"
#endif
#include "/common/daylight_balance.glsl"
#include "/common/interior_lighting.glsl"
#include "/common/leaf_shadow_exposure.glsl"
#include "/common/surface_receiver.glsl"
#include "/common/baked_receiver.glsl"
#include "/common/dh_bank_metadata.glsl"
#ifdef ENABLE_FOG
uniform float far, fogStart, fogEnd;
uniform int fogShape;
#include "/common/pixel_style.glsl"
vec3 viewToPlayer(vec3 pos) { return (gbufferModelViewInverse * vec4(pos, 1.0)).xyz; }
#include "/common/surface_fog.glsl"
#endif
in vec4 lodColor;
in vec3 lodViewPos;
in vec2 lodLightUV;
flat in vec3 lodNormalView;
flat in int lodMaterial;
layout(location=0) out vec4 scene;
layout(location=1) out vec4 bankSource;
// Periodic lattice; the camera wrap is an exact multiple of each octave.
float getGrainValue(ivec2 cell) {
    uvec2 p = uvec2(cell) & 255u;
    uint h = p.x * 0x9e3779b9u + p.y * 0x85ebca6bu;
    h = (h ^ (h >> 16u)) * 0x7feb352du;
    return float((h ^ (h >> 15u)) & 65535u) / 32767.5 - 1.0;
}
float getFilteredGrain(vec2 cellPos) {
    vec2 footprint = fwidth(cellPos);
    float band = 1.0 - smoothstep(0.25, 0.9, max(footprint.x, footprint.y));
    if (band <= 0.0) return 0.0;
    ivec2 c = ivec2(floor(cellPos));
    vec2 t = smoothstep(vec2(0.20), vec2(0.80), fract(cellPos));
    return band * mix(mix(getGrainValue(c), getGrainValue(c+ivec2(1,0)), t.x),
                      mix(getGrainValue(c+ivec2(0,1)), getGrainValue(c+ivec2(1)), t.x), t.y);
}
void main() {
    vec3 color = lodColor.rgb;
    vec3 up, sun;
    getSunAndUpVectors(timeAngle, sun, up);
    float normalUp = dot(lodNormalView, up);
    float grassWeight = lodMaterial == DH_BLOCK_GRASS ? clamp(normalUp, 0.0, 1.0) : 0.0;
    float leaves = float(lodMaterial == DH_BLOCK_LEAVES);
    bool isSelfLit = lodMaterial == DH_BLOCK_ILLUMINATED || lodMaterial == DH_BLOCK_LAVA;
    #ifdef DISTANT_HORIZONS_TEXTURES
        if (dh_hasTexture()) {
            vec4 material = dh_sampleTexture();
            color *= mix(vec3(1.0), 2.0 * material.rgb, material.a);
        } else
    #endif
    if (!isSelfLit) {
        vec3 rel = (gbufferModelViewInverse * vec4(lodViewPos, 1.0)).xyz;
        vec3 world = rel + mod(cameraPosition, 1024.0);
        vec2 plane = world.xz + vec2(world.y, -world.y);
        float grain = 0.085 * getFilteredGrain(plane * 2.0)
                    + 0.065 * getFilteredGrain(plane * 8.0 + vec2(37.0, 19.0));
        if (grassWeight > 0.0) {
            // Four-block patches remain resolved after the half-block band fades out.
            float broad = 0.09 * getFilteredGrain(plane * 0.25);
            // Rotate the grass lattice without stretching it. Cell area and wrap stay unchanged.
            vec2 grassCoord = vec2(plane.x * 0.5 + plane.y * 0.5, plane.y * 0.5 - plane.x * 0.5);
            float grassBand = 0.26 * getFilteredGrain(grassCoord);
            grain += grassWeight * (broad + grassBand);
        }
        if (leaves > 0.5) {
            grain += leaves * (0.18 * getFilteredGrain(plane * 0.5));
        }
        color *= 1.0 + grain;
    }
    // DH AUTO delegates to ClientLevel; Iris oldLighting=false disables face shade.
    // An integration forcing DH lodShading=ENABLED must identify that producer.
    #ifdef YS_DH_FORCED_FACE_SHADE
    const bool faceShadeBaked = true;
    #else
    const bool faceShadeBaked = false;
    #endif
    #if defined(IS_IRIS) && defined(IRIS_FEATURE_BLOCK_EMISSION_ATTRIBUTE)
    AtmosphereState atmosphere = getFramePaletteAtmosphereState();
    #else
    AtmosphereState atmosphere = getAtmosphereSkyState(timeAngle, skyColor, fogColor, rainStrength, rainFactor);
    #endif
    vec3 viewRay = lodViewPos * inversesqrt(max(dot(lodViewPos, lodViewPos), 1e-8));
    // Grass blocks are solid faces, not crossed blade cards. Share the same
    // interior-canopy leaf exposure gate as native gbuffers_terrain and apply
    // convex back-hemisphere self-shadowing strictly for normalSun < 0 inside
    // shadowDistance (matching native shadow_sampling.glsl 0.84..1.0 fade) so
    // distant hills beyond shadowDistance match native and sunlit crowns keep parity.
    float normalSun = dot(lodNormalView, sun);
    float shadowVisibility = 1.0;
    float leafSelfTransmission = 0.0;
    #if SHADOW_MODE == 1 || SHADOW_MODE == 2
    if (leaves > 0.5 && isEyeInWater == 0) {
        float leafExposure = getLeafShadowExposure(lodLightUV);
        float shadowDistFade = 1.0 - smoothstep(0.84, 1.0, length(lodViewPos) / max(shadowDistance, 1.0));
        float backHemisphereVis = mix(1.0, smoothstep(-0.65, 0.0, normalSun), shadowDistFade);
        shadowVisibility = leafExposure * backHemisphereVis;
        leafSelfTransmission = 0.20 * (1.0 - backHemisphereVis) * leafExposure;
    }
    #endif
    ReceiverInput receiver = getReceiverInput(normalSun, normalUp,
        dot(sun, up), dot(viewRay, sun), lodLightUV.y, shadowVisibility, leaves, leaves,
        leafSelfTransmission, atmosphere.weatherAmount, screenBrightness,
        isEyeInWater == 0, FLAT_LIGHTING == 1);
    receiver.bakedAmbientFace = faceShadeBaked && receiver.air;
    #if defined(IS_IRIS) && defined(IRIS_FEATURE_BLOCK_EMISSION_ATTRIBUTE)
    vec3 lightColor = getFramePaletteDirectColor(1.0 - receiver.interiorWeight, atmosphere.weatherAmount);
    vec3 ambientColor = getFramePaletteAmbientColor(), foliageBacklight;
    #else
    vec3 lightColor = getAtmosphereDirectColor(atmosphere, 1.0 - receiver.interiorWeight);
    vec3 ambientColor = getAtmosphereAmbientColor(atmosphere), foliageBacklight;
    #endif
    float cloudTransmission = 1.0; // No DH-local cloud/caster sample.
    vec3 diffuse = applyNightVisionLift(getReceiverLighting(receiver, atmosphere, cloudTransmission, lightColor, ambientColor, foliageBacklight));
    float block = clamp((lodLightUV.x - 0.03125) * (16.0 / 15.0), 0.0, 1.0);
    float skyShare = receiver.skyAccess / max(receiver.skyAccess + block, 1e-8);
    if (lodMaterial != DH_BLOCK_ILLUMINATED && lodMaterial != DH_BLOCK_LAVA) {
        vec3 pigment = color;
        color = applyBakedReceiver(pigment, diffuse, foliageBacklight, skyShare);
        // No atlas-local emitter colour. Keep the established projection for
        // its observed block-light share; sky and cave receive actual radiance.
        if (receiver.air) {
            vec3 lit = pigment * diffuse + getSurfaceFoliageTransmissionTint(pigment) * foliageBacklight;
            color = mix(lit, color, block);
        }
        color *= pow2(1.0 - darknessLightFactor);
    }
    #ifdef ENABLE_FOG
        float amount = getFinalSurfaceFogAmount(lodViewPos);

        float rain = isEyeInWater == 0 ? getRainAtmosphereAmount(rainStrength, rainFactor) : 0.0;
        color = applyRainFogDesaturation(color, rain, amount, 0.26, 0.84, 1.0);
        color = mix(color, getFinalSurfaceFogColor(lodViewPos, atmosphere), amount);
    #endif
    color = applyBlindnessFog(color, length(lodViewPos));
    float skyLinear = clamp((lodLightUV.y - 0.03125) * (16.0 / 15.0), 0.0, 1.0);
    bool isEmissive = lodMaterial == DH_BLOCK_ILLUMINATED || lodMaterial == DH_BLOCK_LAVA || block > 0.05;
    // Encode (skyLinear, isLeaf, isEmissive) in colortex15.a for deferred2;
    // deferred2 unconditionally restores linear eye depth (-start.z) for SSR.
    float dhBankMeta = encodeDhBankMeta(skyLinear, leaves > 0.5, isEmissive);
    scene = vec4(color, 1.0);
    bankSource = vec4(scene.rgb, dhBankMeta);
}
