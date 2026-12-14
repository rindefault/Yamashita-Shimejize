#version 430 compatibility
#define YS_GLSL_MODERN
#if defined(IS_IRIS) && defined(IRIS_FEATURE_BLOCK_EMISSION_ATTRIBUTE) && defined(IRIS_FEATURE_COMPUTE_SHADERS)
#define OVERWORLD
#define YS_COMPUTE_SHADER
#define YS_REFLECTION_CAPTURE_WORLD0
#define YS_DEFERRED_CLOUD_LOD
#define YS_DEFERRED_CLOUD_TILE_FETCH
#include "/shader.h"
#if CLOUD_STYLE == 2
#include "/common/custom_textures.glsl"
#include "/common/math.glsl"
#include "/common/atmosphere_time.glsl"
#include "/common/atmosphere_fog.glsl"
#include "/common/cloud_tile_route.glsl"
#ifdef YS_CLOUD_TILE_AVAILABLE
    #define YS_CLOUD_TILE_MASK
    #include "/common/cloud_tile_grid.glsl"
    uniform sampler2D colortex13;
#endif

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const vec2 workGroupsRender = vec2(0.5, 0.5);

layout(rgba16f) writeonly uniform image2D colorimg10;
layout(rgba16f) writeonly uniform image2D colorimg11;

uniform sampler2D depthtex0;
#ifdef DISTANT_HORIZONS
uniform sampler2D dhDepthTex0;
uniform mat4 dhProjectionInverse;
#endif
uniform sampler2D cloudstex;
uniform float viewWidth;
uniform float viewHeight;
uniform float timeAngle;
uniform float frameTimeCounter;
uniform float rainFactor;
uniform float rainStrength;
uniform float fogEnd;
uniform float far;
uniform int isEyeInWater;
uniform vec3 cameraPosition;
uniform vec3 fogColor;
uniform vec3 skyColor;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;

#include "/common/cloud_field.glsl"
#include "/common/atmosphere_state.glsl"
#include "/common/pixel_style.glsl"
#include "/common/cloud_render.glsl"

void main() {
    ivec2 hp = ivec2(gl_GlobalInvocationID.xy);
    ivec2 halfSize = imageSize(colorimg10);
    if (any(greaterThanEqual(hp, halfSize))) return;

    if (isEyeInWater != 0) {
        imageStore(colorimg10, hp, vec4(0.0));
        imageStore(colorimg11, hp, vec4(0.0));
        return;
    }

    ivec2 fullSize = ivec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
    vec2 centerPx = vec2(hp * 2) + vec2(1.0);
    vec2 uv = clamp(centerPx / vec2(fullSize), vec2(0.0), vec2(1.0));

    #ifdef YS_CLOUD_TILE_MASK
        vec2 tileScreenSize = vec2(fullSize);
        ivec2 grid = getCloudTileGrid(tileScreenSize);
        ivec2 tile = clamp(ivec2(centerPx / tileScreenSize * vec2(grid)), ivec2(0), grid - ivec2(1));
        vec2 tileHint = texelFetch(colortex13, tile, 0).rg;
        #if ENABLE_CLOUD_LAYER2 == 0
            tileHint.g = 1.0;
        #endif
        #ifdef DISTANT_HORIZONS
            bool dhTileProjMatch = all(equal(dhProjectionInverse[2].xy, vec2(0.0)))
                && all(equal(dhProjectionInverse[3].xy, vec2(0.0)))
                && all(lessThan(abs(vec2(dhProjectionInverse[0][0], dhProjectionInverse[1][1])
                                  - vec2(gbufferProjectionInverse[0][0], gbufferProjectionInverse[1][1])), vec2(1e-4)));
            if (!dhTileProjMatch) tileHint = vec2(0.0);
        #endif
        if (all(greaterThan(tileHint, vec2(0.5))) &&
            all(equal(gbufferModelViewInverse[3].xyz, vec3(0.0))) &&
            all(equal(gbufferProjectionInverse[2].xyz, vec3(0.0)))) {
            imageStore(colorimg10, hp, vec4(0.0));
            imageStore(colorimg11, hp, vec4(0.0, 0.0, 0.0, 1.0));
            return;
        }
    #endif

    // Keep exact 1.0x tracing whenever the camera is inside/near a cloud deck
    // (clouds_inside) or any pixel of the 2x2 block contains native/DH geometry
    // (clouds_blocks, mountain silhouettes, first-person hand).
    vec2 layer1Bounds = getCloudLayer1Bounds();
    if (cameraPosition.y >= layer1Bounds.x - 2.0 && cameraPosition.y <= layer1Bounds.y + 2.0) {
        imageStore(colorimg10, hp, vec4(0.0));
        imageStore(colorimg11, hp, vec4(0.0));
        return;
    }
    #if ENABLE_CLOUD_LAYER2 > 0
        vec2 layer2Bounds = getCloudLayer2Bounds();
        if (cameraPosition.y >= layer2Bounds.x - 2.0 && cameraPosition.y <= layer2Bounds.y + 2.0) {
            imageStore(colorimg10, hp, vec4(0.0));
            imageStore(colorimg11, hp, vec4(0.0));
            return;
        }
    #endif

    ivec2 base = hp * 2;
    ivec2 maxPx = fullSize - ivec2(1);
    ivec2 p00 = min(base + ivec2(0, 0), maxPx);
    ivec2 p10 = min(base + ivec2(1, 0), maxPx);
    ivec2 p01 = min(base + ivec2(0, 1), maxPx);
    ivec2 p11 = min(base + ivec2(1, 1), maxPx);
    bool allSky = texelFetch(depthtex0, p00, 0).r >= 1.0
               && texelFetch(depthtex0, p10, 0).r >= 1.0
               && texelFetch(depthtex0, p01, 0).r >= 1.0
               && texelFetch(depthtex0, p11, 0).r >= 1.0;
    #ifdef DISTANT_HORIZONS
        if (allSky) {
            allSky = texelFetch(dhDepthTex0, p00, 0).r >= 1.0
                  && texelFetch(dhDepthTex0, p10, 0).r >= 1.0
                  && texelFetch(dhDepthTex0, p01, 0).r >= 1.0
                  && texelFetch(dhDepthTex0, p11, 0).r >= 1.0;
        }
    #endif
    if (!allSky) {
        imageStore(colorimg10, hp, vec4(0.0));
        imageStore(colorimg11, hp, vec4(0.0));
        return;
    }

    vec4 clipPos = vec4(uv * 2.0 - 1.0, 1.0, 1.0);
    vec4 eyePos = gbufferProjectionInverse * clipPos;
    vec3 sceneViewPos = (gbufferModelViewInverse * vec4(eyePos.xyz / max(eyePos.w, 1e-6), 1.0)).xyz;
    vec3 rayDir = normalize(sceneViewPos);

    float tL1Start = 0.0, tL1End = 0.0;
    bool hitL1 = getCloudLayerSegment(layer1Bounds.x, layer1Bounds.y, cameraPosition, rayDir, tL1Start, tL1End);
    bool hitL2 = false;
    #if ENABLE_CLOUD_LAYER2 > 0
        float tL2Start = 0.0, tL2End = 0.0;
        hitL2 = getCloudLayerSegment(layer2Bounds.x, layer2Bounds.y, cameraPosition, rayDir, tL2Start, tL2End);
    #endif

    vec4 finalClouds = vec4(0.0);
    if (hitL1 || hitL2) {
        vec4 frontCloud = vec4(0.0);
        vec4 backCloud = vec4(0.0);
        getCloudRayLayers(cameraPosition, rayDir, 1e20, 1e20,
            #ifdef YS_CLOUD_TILE_MASK
            tileHint,
            #endif
            frontCloud, backCloud);
        finalClouds = compositeCloudLayers(frontCloud, backCloud);
    }
    imageStore(colorimg10, hp, finalClouds);
    imageStore(colorimg11, hp, vec4(0.0, 0.0, 0.0, 1.0));
}
#else
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
void main() {}
#endif
#else
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
void main() {}
#endif
