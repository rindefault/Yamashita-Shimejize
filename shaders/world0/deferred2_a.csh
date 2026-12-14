#version 430 compatibility
#define YS_GLSL_MODERN
#if defined(IS_IRIS) && defined(IRIS_FEATURE_BLOCK_EMISSION_ATTRIBUTE) && defined(IRIS_FEATURE_COMPUTE_SHADERS) && defined(DISTANT_HORIZONS)
#define OVERWORLD
#define YS_COMPUTE_SHADER
#include "/shader.h"

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const vec2 workGroupsRender = vec2(0.5, 0.5);

layout(rgba16f) writeonly uniform image2D colorimg10;
layout(rgba16f) writeonly uniform image2D colorimg11;

uniform sampler2D colortex15, depthtex0, dhDepthTex0;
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
#ifdef ENABLE_FOG
uniform float far, fogStart, fogEnd;
uniform int fogShape;
#include "/common/pixel_style.glsl"
vec3 viewToPlayer(vec3 pos) { return (gbufferModelViewInverse * vec4(pos, 1.0)).xyz; }
#include "/common/surface_fog.glsl"
#endif
#include "/common/dh_deferred_shading.glsl"

void main() {
    ivec2 hp = ivec2(gl_GlobalInvocationID.xy);
    ivec2 halfSize = imageSize(colorimg10);
    if (any(greaterThanEqual(hp, halfSize))) return;

    if (isEyeInWater != 0) {
        imageStore(colorimg10, hp, vec4(1.0, 1.0, 1.0, 0.0));
        imageStore(colorimg11, hp, vec4(0.0));
        return;
    }

    ivec2 size = textureSize(colortex15, 0);
    ivec2 base = hp * 2;
    ivec2 p = ivec2(-1);
    float dC = 1.0;
    vec4 bank = vec4(0.0);

    // Pick a representative uncovered DH pixel inside the 2x2 block so thin
    // native-adjacent DH strips retain valid half-res shading without halos.
    const ivec2 offs[4] = ivec2[4](ivec2(0, 0), ivec2(1, 0), ivec2(0, 1), ivec2(1, 1));
    for (int k = 0; k < 4; ++k) {
        ivec2 cand = base + offs[k];
        if (any(lessThan(cand, ivec2(1))) || any(greaterThanEqual(cand, size - 1))) continue;
        if (texelFetch(depthtex0, cand, 0).r < 1.0) continue;
        float d = texelFetch(dhDepthTex0, cand, 0).r;
        if (d >= 1.0) continue;
        vec4 b = texelFetch(colortex15, cand, 0);
        if (b.a < 0.5) continue;
        p = cand;
        dC = d;
        bank = b;
        break;
    }

    if (p.x < 0) {
        imageStore(colorimg10, hp, vec4(1.0, 1.0, 1.0, 0.0));
        imageStore(colorimg11, hp, vec4(0.0));
        return;
    }

    vec2 invSize = 1.0 / vec2(size);
    float z = max(dhLinearZ(dC), 0.0);
    if (z <= 0.0) {
        imageStore(colorimg10, hp, vec4(1.0, 1.0, 1.0, 0.0));
        imageStore(colorimg11, hp, vec4(0.0));
        return;
    }

    float skyLocal;
    bool isLeaf, isEmissive;
    decodeDhBankMeta(bank.a, skyLocal, isLeaf, isEmissive);
    if (isEmissive) {
        imageStore(colorimg10, hp, vec4(1.0, 1.0, 1.0, 1.0));
        imageStore(colorimg11, hp, vec4(z, skyLocal, 1.0, 1.0));
        return;
    }
    float emFlag = 0.0;

    vec3 start = dhViewPosFromZ(p, z, invSize);
    vec3 geoN;
    if (!reconstructDhNormal(p, start, z, invSize, geoN)) {
        imageStore(colorimg10, hp, vec4(1.0, 1.0, 1.0, 1.0));
        imageStore(colorimg11, hp, vec4(z, skyLocal, emFlag, 1.0));
        return;
    }

    vec3 sun, up;
    getSunAndUpVectors(timeAngle, sun, up);
    float NoL = dot(geoN, sun);
    float normalUp = dot(geoN, up);
    float sunUp = dot(up, sun);
    AtmosphereState atmosphere = getAtmosphereSkyState(timeAngle, skyColor, fogColor, rainStrength, rainFactor);
    float weather = atmosphere.weatherAmount;
    float sunVisibility = smoothstep(-0.06, 0.10, sunUp);
    float solarEnergy = sunVisibility * getRainSurfaceTransmission(weather, 1.0, 1.0 - weather * 0.86);

    float fogAmount = 0.0;
    #ifdef ENABLE_FOG
    fogAmount = getFinalSurfaceFogAmount(start);
    #endif
    float pxPerBlock = dhProjection[1][1] * 0.5 * float(size.y) / max(z, 1.0);
    // applyDhSurfaceShading is purely multiplicative; evaluate directly on
    // vec3(1.0) so dark/foggy representatives never divide 0/1e-4 into black.
    vec3 shadeMul = clamp(applyDhSurfaceShading(vec3(1.0), p, start, geoN, z, skyLocal, isLeaf, isEmissive,
        sun, NoL, normalUp, sunUp, atmosphere, sunVisibility, solarEnergy,
        pxPerBlock, fogAmount, size, invSize), vec3(0.0), vec3(24.0));
    imageStore(colorimg10, hp, vec4(shadeMul, 1.0));
    imageStore(colorimg11, hp, vec4(z, skyLocal, emFlag, 1.0));
}
#else
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
void main() {}
#endif
