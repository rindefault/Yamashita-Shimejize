#version 330 compatibility
#define YS_GLSL_MODERN

#define OVERWORLD
#include "/shader.h"
#include "/common/cloud_tile_route.glsl"

#ifdef YS_CLOUD_TILE_AVAILABLE
/* RENDERTARGETS:13 */
/*
const int colortex13Format = RG8;
const bool colortex13Clear = true;
const vec4 colortex13ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
*/
uniform sampler2D cloudColumnIntegral;
uniform sampler2D cloudstex;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;
uniform float frameTimeCounter;
uniform float viewWidth;
uniform float viewHeight;

#include "/common/cloud_field.glsl"
#include "/common/cloud_tile_grid.glsl"

// Count occupied 2x2 blocks in eight height bands. X repeats in the
// table. A rectangle crossing the Y seam adds one full-period strip.
float getEmptyCloudBand(vec2 minSlope, vec2 maxSlope, float verticalSign,
                        vec2 bounds, float seed, int band) {
    vec2 heights = (bounds - cameraPosition.y) * verticalSign;
    if (max(heights.x, heights.y) < -0.001) return 1.0;
    heights = max(heights, vec2(0.0)) * verticalSign;
    vec2 bottomMin = minSlope * heights.x;
    vec2 bottomMax = maxSlope * heights.x;
    vec2 topMin = minSlope * heights.y;
    vec2 topMax = maxSlope * heights.y;
    vec2 minXZ = cameraPosition.xz + min(min(bottomMin, bottomMax), min(topMin, topMax));
    vec2 maxXZ = cameraPosition.xz + max(max(bottomMin, bottomMax), max(topMin, topMax));
    vec2 scroll = getCloudGridOffset(seed);
    vec2 atlasOffset = vec2(seed * 11.0, seed * 3.0);
    float cellSize = getCloudCellSize(seed);
    // Cover rounding of projected points and the scalar DDA's near/corner
    // decisions, including coarse world-space precision at the world border.
    ivec2 firstCell = ivec2(floor((minXZ + scroll) / cellSize + atlasOffset)) - ivec2(2);
    ivec2 lastCell = ivec2(floor((maxXZ + scroll) / cellSize + atlasOffset)) + ivec2(2);
    ivec2 span = lastCell - firstCell;
    if (any(greaterThanEqual(span, ivec2(255))) || any(lessThan(span, ivec2(0)))) return 0.0;

    ivec2 wrapped = ivec2(mod(vec2(firstCell), vec2(256.0)));
    ivec2 low = wrapped / 2;
    ivec2 high = (wrapped + span) / 2 + ivec2(1);
    bool wrapY = high.y > 128;
    if (wrapY) high.y -= 128;
    ivec2 offset = ivec2(band % 2, band / 2) * ivec2(256, 129);
    low += offset;
    high += offset;
    vec2 count = texelFetch(cloudColumnIntegral, high, 0).rg
               + texelFetch(cloudColumnIntegral, low, 0).rg
               - texelFetch(cloudColumnIntegral, ivec2(high.x, low.y), 0).rg
               - texelFetch(cloudColumnIntegral, ivec2(low.x, high.y), 0).rg;
    if (wrapY) {
        int border = offset.y + 128;
        count += texelFetch(cloudColumnIntegral, ivec2(high.x, border), 0).rg
               - texelFetch(cloudColumnIntegral, ivec2(low.x, border), 0).rg;
    }
    float selected = seed == 1500.0 ? count.g : count.r;
    return selected < 0.5 / 65535.0 ? 1.0 : 0.0;
}

// Each RG8 channel stores 1 + farBand + 8 * emptyNearBands (1..64).
// 255 excludes the whole deck. A cleared zero preserves the full interval.
float getCloudDeckFarBand(vec2 minSlope, vec2 maxSlope, float verticalSign,
                        vec2 bounds, float seed) {
    for (int stepIndex = 0; stepIndex < 8; stepIndex++) {
        int band = verticalSign > 0.0 ? 7 - stepIndex : stepIndex;
        vec2 fraction = vec2(float(band), float(band + 1)) / 8.0;
        vec2 heights = vec2(bounds.x) + (bounds.y - bounds.x) * fraction;
        if (getEmptyCloudBand(minSlope, maxSlope, verticalSign, heights, seed, band) < 0.5) {
            int nearBand = 0;
            if (verticalSign > 0.0 && cameraPosition.y + 36.0 < getCloudLayer1Bounds().x
                    && (ENABLE_CLOUD_LAYER2 == 0 || CLOUD_LAYER2_AMOUNT <= 0.0
                        || getCloudLayer2Bounds().x > getCloudLayer1Bounds().y)) {
                for (int candidate = 0; candidate < band; candidate++) {
                    vec2 nearHeights = bounds.x + (bounds.y - bounds.x)
                            * (vec2(float(candidate), float(candidate + 1)) * 0.125);
                    if (getEmptyCloudBand(minSlope, maxSlope, verticalSign, nearHeights, seed, candidate) < 0.5) break;
                    nearBand++;
                }
            }
            return float(nearBand * 8 + band + 1) / 255.0;
        }
    }
    return 1.0;
}

void main() {
    // Zero is the conservative value, including cleared and unused texels.
    gl_FragData[0] = vec4(0.0);
    if (any(notEqual(textureSize(cloudColumnIntegral, 0), ivec2(512, 516)))) return;
    if (any(greaterThan(abs(cameraPosition), vec3(30100000.0))) || abs(cameraPosition.y) > 4096.0) return;

    vec2 grid = vec2(getCloudTileGrid(vec2(viewWidth, viewHeight)));
    vec2 centre = gl_FragCoord.xy / grid;
    vec2 halfTile = vec2(0.51) / grid;
    vec2 minSlope = vec2(1e20);
    vec2 maxSlope = vec2(-1e20);
    float verticalSign = 0.0;
    // Each far-plane component is affine in screen coordinates, up to the
    // common homogeneous divisor. With one sign of y, x/y and z/y attain
    // their extrema at rectangle corners. Reject tiles crossing the horizon.
    for (int i = 0; i < 4; i++) {
        vec2 corner = vec2((i & 1) == 0 ? -1.0 : 1.0, (i & 2) == 0 ? -1.0 : 1.0);
        vec2 uv = centre + halfTile * corner;
        vec4 view = gbufferProjectionInverse * vec4(uv * 2.0 - 1.0, 1.0, 1.0);
        if (view.w <= 0.0) return;
        vec3 ray = (gbufferModelViewInverse * view).xyz;
        float signY = sign(ray.y);
        if (abs(ray.y) <= 0.04 * length(ray) || (i != 0 && signY != verticalSign)) return;
        verticalSign = signY;
        vec2 slope = ray.xz / ray.y;
        minSlope = min(minSlope, slope);
        maxSlope = max(maxSlope, slope);
    }
    float lower = getCloudDeckFarBand(minSlope, maxSlope, verticalSign, getCloudLayer1Bounds(), 0.0);
    float upper = 0.0;
    #if ENABLE_CLOUD_LAYER2 > 0
        upper = getCloudDeckFarBand(minSlope, maxSlope, verticalSign, getCloudLayer2Bounds(), 1500.0);
    #endif
    gl_FragData[0] = vec4(lower, upper, 0.0, 0.0);
}
#else
/* DRAWBUFFERS:0 */
void main() {
    discard;
}
#endif
