#version 330 compatibility
#define YS_GLSL_MODERN
#ifdef DISTANT_HORIZONS
/* RENDERTARGETS: 0,15 */
#define OVERWORLD
#include "/shader.h"
uniform sampler2D colortex0, colortex3, colortex15, depthtex0, dhDepthTex0;
#if defined(IS_IRIS) && defined(IRIS_FEATURE_BLOCK_EMISSION_ATTRIBUTE) && defined(IRIS_FEATURE_COMPUTE_SHADERS)
uniform sampler2D colortex10, colortex11;
#endif
uniform mat4 dhProjection, dhProjectionInverse;
uniform mat4 gbufferModelView, gbufferModelViewInverse;
uniform float timeAngle, rainStrength, rainFactor, screenBrightness;
uniform vec3 skyColor, fogColor;
uniform int isEyeInWater;
#define YS_DH_DEPTH_UNIFORMS
#include "/common/math.glsl"
#include "/common/night_vision.glsl"
#include "/common/scene_depth.glsl"
#include "/common/dh_bank_metadata.glsl"
#include "/common/receiver_sun.glsl"
#include "/common/atmosphere_state.glsl"
#include "/common/daylight_balance.glsl"
#include "/common/interior_lighting.glsl"
#include "/common/surface_receiver.glsl"
layout(location=0) out vec4 scene;
layout(location=1) out vec4 bank;
#ifdef ENABLE_FOG
uniform float far, fogStart, fogEnd;
uniform int fogShape;
#include "/common/pixel_style.glsl"
vec3 viewToPlayer(vec3 pos) { return (gbufferModelViewInverse * vec4(pos, 1.0)).xyz; }
#include "/common/surface_fog.glsl"
#endif
#include "/common/dh_deferred_shading.glsl"

void main() {
    ivec2 p = ivec2(gl_FragCoord.xy);
    scene = texelFetch(colortex0, p, 0);
    // Fast early exit for native-covered pixels and clear sky: zero the DH
    // reflection bank so SSR always reads shaded native (colortex5) and skip
    // all remaining DH/cloud fetches.
    if (texelFetch(depthtex0, p, 0).r < 1.0) {
        bank = vec4(0.0);
        return;
    }
    float dC = texelFetch(dhDepthTex0, p, 0).r;
    if (dC >= 1.0) {
        bank = vec4(0.0);
        return;
    }
    bank = texelFetch(colortex15, p, 0);
    float metaEncoded = bank.a;
    if (metaEncoded < 0.5) {
        bank.a = 0.0;
        return;
    }

    ivec2 size = textureSize(colortex0, 0);
    vec2 invSize = 1.0 / vec2(size);
    float z = max(dhLinearZ(dC), 0.0);
    // Unconditionally restore linear eye depth in colortex15.a for unified_water SSR
    // before any early exit (SHADOW_MODE==0/3, underwater, borders, night, NoL, emissive).
    bank.a = z;

    float cloudCoverage = clamp(texelFetch(colortex3, p, 0).g, 0.0, 1.0);
    // When no cloud overlays this DH pixel (including CLOUD_STYLE != 2 where deferred1
    // may be skipped), copy bank.rgb directly so a SkyDisc overwrite in colortex0 can
    // never survive even on early returns or zero-delta pixels.
    if (cloudCoverage <= 0.0) {
        scene.rgb = bank.rgb;
    }

    if (isEyeInWater != 0 || z <= 0.0) return;
    if (any(lessThan(p, ivec2(1))) || any(greaterThanEqual(p, size - 1))) return;

    float skyLocal;
    bool isLeaf, isEmissive;
    decodeDhBankMeta(metaEncoded, skyLocal, isLeaf, isEmissive);
    if (isEmissive) return;

    bool usedHalfRes = false;
    #if defined(IS_IRIS) && defined(IRIS_FEATURE_BLOCK_EMISSION_ATTRIBUTE) && defined(IRIS_FEATURE_COMPUTE_SHADERS)
        // Consume 0.5x multiplicative shading produced by world0/deferred2_a.csh
        // via 4-tap depth + skyLight + emissive bilateral upsample so L1 lift
        // (shadeMul >> 1.0) under overhangs never bleeds onto open-sky pixels.
        ivec2 halfSize = textureSize(colortex10, 0);
        vec2 hCoord = (vec2(p) + 0.5) * 0.5 - 0.5;
        ivec2 h0 = ivec2(floor(hCoord));
        vec2 hf = clamp(hCoord - vec2(h0), vec2(0.0), vec2(1.0));
        float tol = max(1.2, 0.08 * z);
        vec3 mulAccum = vec3(0.0);
        float wSum = 0.0;
        for (int dy = 0; dy <= 1; ++dy) {
            float wy = dy == 0 ? (1.0 - hf.y) : hf.y;
            for (int dx = 0; dx <= 1; ++dx) {
                float wx = dx == 0 ? (1.0 - hf.x) : hf.x;
                ivec2 hq = clamp(h0 + ivec2(dx, dy), ivec2(0), halfSize - 1);
                vec4 s = texelFetch(colortex10, hq, 0);
                if (s.a > 0.5) {
                    vec3 tapMeta = texelFetch(colortex11, hq, 0).rgb;
                    float wZ = 1.0 - smoothstep(tol, tol * 2.5, abs(tapMeta.x - z));
                    float wSky = 1.0 - smoothstep(0.06, 0.20, abs(tapMeta.y - skyLocal));
                    float wEm = (isEmissive == (tapMeta.z > 0.5)) ? 1.0 : 0.0;
                    float w = (wx * wy) * wZ * wSky * wEm;
                    mulAccum += s.rgb * w;
                    wSum += w;
                }
            }
        }
        if (wSum > 0.001) {
            vec3 shadeMul = isEmissive ? vec3(1.0) : (mulAccum / wSum);
            if (skyLocal >= 0.99) shadeMul = min(shadeMul, vec3(1.0));
            usedHalfRes = true;
            if (!all(lessThan(abs(shadeMul - vec3(1.0)), vec3(0.002)))) {
                vec3 air = vec3(0.0);
                #ifdef ENABLE_FOG
                vec3 start = dhViewPosFromZ(p, z, invSize);
                AtmosphereState atmosphere = getAtmosphereSkyState(timeAngle, skyColor, fogColor, rainStrength, rainFactor);
                float fogAmount = getFinalSurfaceFogAmount(start);
                air = getFinalSurfaceFogColor(start, atmosphere) * fogAmount;
                #endif
                vec3 surfBefore = max(bank.rgb - air, vec3(0.0));
                vec3 delta = surfBefore * (shadeMul - vec3(1.0));
                bank.rgb = max(bank.rgb + delta, vec3(0.0));
                scene.rgb = max(scene.rgb + delta * (1.0 - cloudCoverage), vec3(0.0));
            }
        }
    #endif
    if (!usedHalfRes) {
        vec3 start = dhViewPosFromZ(p, z, invSize);
        vec3 geoN;
        if (!reconstructDhNormal(p, start, z, invSize, geoN)) return;

        vec3 sun, up;
        getSunAndUpVectors(timeAngle, sun, up);
        float NoL = dot(geoN, sun);
        float normalUp = dot(geoN, up);
        float sunUp = dot(up, sun);
        AtmosphereState atmosphere = getAtmosphereSkyState(timeAngle, skyColor, fogColor, rainStrength, rainFactor);
        float weather = atmosphere.weatherAmount;
        float sunVisibility = smoothstep(-0.06, 0.10, sunUp);
        float solarEnergy = sunVisibility * getRainSurfaceTransmission(weather, 1.0, 1.0 - weather * 0.86);

        vec3 air = vec3(0.0);
        float fogAmount = 0.0;
        #ifdef ENABLE_FOG
        fogAmount = getFinalSurfaceFogAmount(start);
        air = getFinalSurfaceFogColor(start, atmosphere) * fogAmount;
        #endif
        vec3 surfBefore = max(bank.rgb - air, vec3(0.0));
        float pxPerBlock = dhProjection[1][1] * 0.5 * float(size.y) / max(z, 1.0);
        vec3 surf = applyDhSurfaceShading(surfBefore, p, start, geoN, z, skyLocal, isLeaf, isEmissive,
            sun, NoL, normalUp, sunUp, atmosphere, sunVisibility, solarEnergy,
            pxPerBlock, fogAmount, size, invSize);

        vec3 delta = surf - surfBefore;
        bank.rgb = max(bank.rgb + delta, vec3(0.0));
        scene.rgb = max(scene.rgb + delta * (1.0 - cloudCoverage), vec3(0.0));
    }
}
#else
void main(){discard;}
#endif
