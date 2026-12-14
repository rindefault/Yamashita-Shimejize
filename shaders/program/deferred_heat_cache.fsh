#include "/shader.h"
#include "/common/reflection_capture_route.glsl"
#include "/common/emissive_occupancy_route.glsl"
#include "/common/math.glsl"
#include "/common/depth_utils.glsl"
#include "/common/effect_metadata.glsl"
#include "/common/emissive_activity.glsl"

uniform sampler2D colortex0;
#if ENABLE_COLORED_LIGHTING > 0
uniform sampler2D colortex7;
#include "/common/scene_fog_metadata.glsl"
#endif
uniform sampler2D colortex2;
#ifdef YS_EMISSIVE_OCCUPANCY_ACTIVE
// Compute publishes zero/nonzero certificates in MAIN4; this draw writes ALT4.
uniform sampler2D colortex4;
#include "/common/emissive_occupancy.glsl"
#endif
uniform sampler2D depthtex0;
uniform sampler2D depthtex1;
uniform float viewWidth, viewHeight;
uniform float near, far;
#if ENABLE_HEAT_HAZE > 0
uniform int isEyeInWater;
uniform mat4 gbufferModelView;
uniform mat4 gbufferProjection;
#include "/common/heat_haze.glsl"
#endif

varying vec2 texcoord;

#if defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11605
#if REFLECTIONS == 0 || defined(YS_REFLECTION_CAPTURE_FUSED)
/* RENDERTARGETS: 4 */
#else
/* DRAWBUFFERS:45 */
#define reflectionSourceOut gl_FragData[1]
#endif
#else
/* DRAWBUFFERS:45 */
#define reflectionSourceOut gl_FragData[1]
#endif
#define emissiveCacheOut gl_FragData[0]

#if EFFECTS_QUALITY <= 1
const int HEAT_CACHE_DIRECTIONS = 4;
const int EMISSIVE_FIELD_TAPS = 12;
#elif EFFECTS_QUALITY == 2
const int HEAT_CACHE_DIRECTIONS = 6;
const int EMISSIVE_FIELD_TAPS = 20;
#else
const int HEAT_CACHE_DIRECTIONS = 8;
const int EMISSIVE_FIELD_TAPS = 32;
#endif

vec2 getHeatCacheDirection(int index) {
    #if EFFECTS_QUALITY == 2
        // Six evenly distributed directions. Taking the first six entries of
        // the 8-way table sampled both upper diagonals and neither lower one,
        // which pulled heat haze visibly upward.
        if (index == 0) return vec2(1.0, 0.0);
        if (index == 1) return vec2(-1.0, 0.0);
        if (index == 2) return vec2(0.5, 0.8660);
        if (index == 3) return vec2(-0.5, -0.8660);
        if (index == 4) return vec2(-0.5, 0.8660);
        return vec2(0.5, -0.8660);
    #else
    if (index == 0) return vec2(1.0, 0.0);
    if (index == 1) return vec2(-1.0, 0.0);
    if (index == 2) return vec2(0.0, 1.0);
    if (index == 3) return vec2(0.0, -1.0);
    if (index == 4) return vec2(0.7071, 0.7071);
    if (index == 5) return vec2(-0.7071, 0.7071);
    if (index == 6) return vec2(0.7071, -0.7071);
    return vec2(-0.7071, -0.7071);
    #endif
}

#if ENABLE_COLORED_LIGHTING > 0
vec2 getEmissiveFieldOffset(int index) {
    if (index == 0) return vec2(1.0, 0.0);
    if (index == 1) return vec2(-1.0, 0.0);
    if (index == 2) return vec2(0.0, 1.0);
    if (index == 3) return vec2(0.0, -1.0);
    if (index == 4) return vec2(1.0, 1.0);
    if (index == 5) return vec2(-1.0, 1.0);
    if (index == 6) return vec2(1.0, -1.0);
    if (index == 7) return vec2(-1.0, -1.0);
    if (index == 8) return vec2(2.0, 0.0);
    if (index == 9) return vec2(-2.0, 0.0);
    if (index == 10) return vec2(0.0, 2.0);
    #if EFFECTS_QUALITY <= 1
        return vec2(0.0, -2.0);
    #else
        if (index == 11) return vec2(0.0, -2.0);
        if (index == 12) return vec2(2.0, 1.0);
        if (index == 13) return vec2(2.0, -1.0);
        if (index == 14) return vec2(-2.0, 1.0);
        if (index == 15) return vec2(-2.0, -1.0);
        if (index == 16) return vec2(1.0, 2.0);
        if (index == 17) return vec2(1.0, -2.0);
        if (index == 18) return vec2(-1.0, 2.0);
        #if EFFECTS_QUALITY == 2
            return vec2(-1.0, -2.0);
        #else
            if (index == 19) return vec2(-1.0, -2.0);
            if (index == 20) return vec2(2.0, 2.0);
            if (index == 21) return vec2(-2.0, 2.0);
            if (index == 22) return vec2(2.0, -2.0);
            if (index == 23) return vec2(-2.0, -2.0);
            if (index == 24) return vec2(3.0, 0.0);
            if (index == 25) return vec2(-3.0, 0.0);
            if (index == 26) return vec2(0.0, 3.0);
            if (index == 27) return vec2(0.0, -3.0);
            // Keep the 32-tap HIGH footprint rotationally symmetric. The old
            // truncated outer ring contained only horizontal long offsets.
            if (index == 28) return vec2(3.0, 3.0);
            if (index == 29) return vec2(-3.0, 3.0);
            if (index == 30) return vec2(3.0, -3.0);
            return vec2(-3.0, -3.0);
        #endif
    #endif
}

float getEmissiveFieldWeight(int index) {
    if (index < 4) return 0.54;
    if (index < 8) return 0.38;
    #if EFFECTS_QUALITY <= 1
        return 0.20;
    #else
        if (index < 12) return 0.20;
        #if EFFECTS_QUALITY == 2
            return 0.15;
        #else
            if (index < 20) return 0.15;
            if (index < 24) return 0.10;
            if (index < 28) return 0.085;
            return 0.070;
        #endif
    #endif
}
#endif

#ifdef YS_EMISSIVE_CACHE_ACTIVE
struct EffectGeometrySample {
    vec2 mask;
    float depth;
    float linearDepth;
};

float getEmissiveDistanceFade(float linearDepth) {
    return 1.0 - smoothstep(30.0, 118.0, linearDepth);
}

#if defined(THE_NETHER) && ENABLE_COLORED_LIGHTING > 0
float getNetherSpillMask(vec2 sourceMask) {
    // Full lava is the only opaque material with unit heat. The original
    // positive glow still supplies its texel energy; no bloom input changes.
    float lava = smoothstep(0.92, 0.99, sourceMask.r);
    return min(sourceMask.g + min(sourceMask.g * 6.0, 0.30) * lava * NETHER_LAVA_GLOW, 1.0);
}
#endif

EffectGeometrySample sampleEffectGeometry(vec2 uv) {
    EffectGeometrySample sampleData;
    vec4 effectData = texture2D(colortex2, uv);
    #if defined(THE_NETHER) && ENABLE_COLORED_LIGHTING > 0
        effectData.g = getNetherSpillMask(effectData.rg);
    #endif
    sampleData.depth = texture2D(depthtex0, uv).r;
    sampleData.linearDepth = sampleData.depth < 0.9999
        ? linearizeDepthValue(sampleData.depth, near, far)
        : 0.0;
    float distanceFade = sampleData.depth < 0.9999
        ? getEmissiveDistanceFade(sampleData.linearDepth)
        : 0.0;
    sampleData.mask = effectData.rg * distanceFade;
    return sampleData;
}

EffectGeometrySample sampleBoundedEffectGeometry(
    vec2 uv, bool heatSample, float radialWeight, float contributionFloor
) {
    EffectGeometrySample sampleData;
    vec2 effectMask = texture2D(colortex2, uv).rg;
    #if defined(THE_NETHER) && ENABLE_COLORED_LIGHTING > 0
        effectMask.g = getNetherSpillMask(effectMask);
    #endif
    // YS_EMISSIVE_CONSUMER_BOUND
    // Fade and occlusion are in [0, 1]. This consumer's unattenuated
    // contribution bounds its final one without reading depth or RGB.
    // Keep receiver centres unconditional: an empty centre still occludes.
    float sourceMask = heatSample ? effectMask.r : effectMask.g;
    if (sourceMask * radialWeight <= contributionFloor) {
        sampleData.mask = vec2(0.0);
        sampleData.depth = 1.0;
        sampleData.linearDepth = 0.0;
        return sampleData;
    }

    sampleData.depth = texture2D(depthtex0, uv).r;
    sampleData.linearDepth = sampleData.depth < 0.9999
        ? linearizeDepthValue(sampleData.depth, near, far)
        : 0.0;
    float distanceFade = sampleData.depth < 0.9999
        ? getEmissiveDistanceFade(sampleData.linearDepth)
        : 0.0;
    sampleData.mask = effectMask * distanceFade;
    return sampleData;
}

#include "/common/emissive_depth.glsl"

float getEmissiveOcclusionWeight(
    float centerDepth,
    float centerLinearDepth,
    float depthTolerance,
    EffectGeometrySample sampleData
) {
    if (centerDepth >= 0.9999) return 1.0;
    if (sampleData.depth >= 0.9999) return 0.0;
    float behindDelta = sampleData.linearDepth - centerLinearDepth;
    return 1.0 - smoothstep(depthTolerance, depthTolerance * 2.6, behindDelta);
}

#if ENABLE_COLORED_LIGHTING > 0
vec3 getEmissiveSourceHue(vec3 sourceColor) {
    float peak = max(max(sourceColor.r, sourceColor.g), sourceColor.b);
    if (peak <= 0.004) return vec3(1.0, 0.72, 0.42);
    // Normalise intensity only. Channel ratios survive cache filtering, so a
    // soul/copper/custom emitter cannot drift toward the generic torch tint.
    return clamp(sourceColor / peak, vec3(0.0), vec3(1.0));
}

void accumulateEmissiveField(
    inout vec3 weightedHue,
    inout float hueWeight,
    inout float fieldStrength,
    EffectGeometrySample sampleData,
    vec2 sampleUV,
    float centerDepth,
    float centerLinearDepth,
    float depthTolerance,
    float radialWeight
) {
    float strength = sampleData.mask.g
                   * getEmissiveOcclusionWeight(centerDepth, centerLinearDepth, depthTolerance, sampleData)
                   * radialWeight;
    if (strength > 0.001) {
        // The color buffer is the expensive read; only fetch it for a visible emitter.
        vec4 info = texture2D(colortex7, sampleUV);
        vec3 sourceColor = hasEndPortalHue(info)
            ? vec3(info.yz, max(0.0, 1.0 - info.y - info.z))
            : texture2D(colortex0, sampleUV).rgb;
        weightedHue += getEmissiveSourceHue(sourceColor) * strength;
        hueWeight += strength;
        fieldStrength = max(fieldStrength, strength);
    }
}
#endif

vec2 getEffectSourceUV(vec2 uv) {
    vec2 resolution = vec2(viewWidth, viewHeight);
    vec2 pixel = clamp(floor(uv * resolution), vec2(0.0), resolution - 1.0);
    return (pixel + 0.5) / resolution;
}

#if ENABLE_HEAT_HAZE > 0
vec2 getHeatSourceUV(vec2 uv) { return getEffectSourceUV(uv); }

float getHeatField(vec2 coord) {
    vec2 pixel = 1.0 / vec2(viewWidth, viewHeight);
    // Colour attachments may be linear while depth is nearest. A filtered
    // hot mask beside a foreground edge must not borrow that foreground's
    // depth. Heat alone uses paired exact texels, including this cache centre;
    // keep the coloured-light gather and its original sampling unchanged.
    EffectGeometrySample heatCenter = sampleEffectGeometry(getHeatSourceUV(coord));
    float centerDepth = heatCenter.depth;
    float centerLinearDepth = heatCenter.linearDepth;
    float centerHeat = heatCenter.mask.r;
    float depthTolerance = getEmissiveDepthTolerance(centerLinearDepth);
    float heat = centerHeat * 0.45;
    vec2 screenUp = getHeatScreenUp(coord, vec2(viewWidth, viewHeight),
        gbufferModelView[1].xyz, vec2(gbufferProjection[0][0], gbufferProjection[1][1]));

    // A bounded screen-space air lens: the background depth is NOT the hot
    // source distance. Scaling these rings by it shrank the same nearby fire
    // against distant terrain/sky. Source-distance fade is already in mask.r;
    // keep background depth only for foreground-occlusion rejection below.
    for (int i = 0; i < HEAT_CACHE_DIRECTIONS; i++) {
        vec2 direction = getHeatPlumeOffset(getHeatCacheDirection(i), screenUp) * pixel;
        EffectGeometrySample sampleNear = sampleBoundedEffectGeometry(
            getHeatSourceUV(coord + direction * 5.0), true, 0.65, heat);
        heat = max(heat, sampleNear.mask.r * getEmissiveOcclusionWeight(centerDepth, centerLinearDepth, depthTolerance, sampleNear) * 0.65);
        // Keep the original near/mid/far max order. A later tap whose raw
        // contribution cannot beat that maximum needs no depth lookup.
        EffectGeometrySample sampleMid = sampleBoundedEffectGeometry(
            getHeatSourceUV(coord + direction * 12.0), true, 0.50, heat);
        heat = max(heat, sampleMid.mask.r * getEmissiveOcclusionWeight(centerDepth, centerLinearDepth, depthTolerance, sampleMid) * 0.50);
        EffectGeometrySample sampleFar = sampleBoundedEffectGeometry(
            getHeatSourceUV(coord + direction * 24.0), true, 0.32, heat);
        heat = max(heat, sampleFar.mask.r * getEmissiveOcclusionWeight(centerDepth, centerLinearDepth, depthTolerance, sampleFar) * 0.32);
        // Masks/occlusion are bounded by one. The remaining directions cannot
        // exceed the largest radial weight; this is an exact field early-out,
        // not the old >.9 source shortcut tied to a removed consumer knee.
        if (heat >= 0.65) return 0.65;
    }

    // Transport weighted heat linearly. Applying smoothstep here AND again in
    // composite2 erased small-source mid/far rings (the former .34 source's
    // far .0612 became .0058, below the second knee before any displacement).
    return clamp(heat, 0.0, 1.0);
}
#endif

#if ENABLE_COLORED_LIGHTING > 0
vec3 getEmissiveField(vec2 coord, EffectGeometrySample centerSample) {
    vec2 pixel = 1.0 / vec2(viewWidth, viewHeight);
    float centerDepth = centerSample.depth;
    float centerLinearDepth = centerSample.linearDepth;
    float depthTolerance = getEmissiveDepthTolerance(centerLinearDepth);
    float radiusScale = float(COLORED_LIGHTING_RADIUS) / 16.0;
    vec3 weightedHue = vec3(0.0);
    float hueWeight = 0.0;
    float fieldStrength = 0.0;

    // The source cell is the maximum of the monotonic kernel. Composite2
    // protects the actual emissive texel, while neighbouring receivers still
    // see a field that can only decrease with distance.
    accumulateEmissiveField(
        weightedHue, hueWeight, fieldStrength,
        centerSample, coord,
        centerDepth, centerLinearDepth, depthTolerance, 0.72);

    // A dense lattice disk is deliberately used instead of a few rotated
    // spokes. At the quarter-resolution cache scale four source pixels equal
    // one receiver cell, so each quality tier grows by one connected ring.
    #if EFFECTS_QUALITY <= 1
        float fieldSpacing = 5.0;
    #elif EFFECTS_QUALITY == 2
        float fieldSpacing = 5.4;
    #else
        float fieldSpacing = 5.0;
    #endif
    vec2 fieldStep = pixel * (fieldSpacing * radiusScale);
    for (int i = 0; i < EMISSIVE_FIELD_TAPS; i++) {
        vec2 sampleUV = getEffectSourceUV(coord + getEmissiveFieldOffset(i) * fieldStep);
        float radialWeight = getEmissiveFieldWeight(i);
        EffectGeometrySample sampleData = sampleBoundedEffectGeometry(
            sampleUV, false, radialWeight, 0.001);
        accumulateEmissiveField(
            weightedHue, hueWeight, fieldStrength,
            sampleData, sampleUV,
            centerDepth, centerLinearDepth, depthTolerance, radialWeight);
    }

    if (hueWeight <= 0.001 || fieldStrength <= 0.001) return vec3(0.0);
    vec3 fieldHue = weightedHue / hueWeight;
    float huePeak = max(max(fieldHue.r, fieldHue.g), max(fieldHue.b, 0.001));
    fieldHue = clamp(fieldHue / huePeak, vec3(0.0), vec3(1.0));
    return fieldHue * clamp(fieldStrength, 0.0, 1.0);
}
#endif
#endif

void main() {
#if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300
    vec2 captureCoord = clamp(gl_FragCoord.xy / vec2(max(viewWidth, 1.0), max(viewHeight, 1.0)), vec2(0.0), vec2(1.0));
#else
    vec2 captureCoord = texcoord;
#endif
#if REFLECTIONS > 0 && !defined(YS_REFLECTION_CAPTURE_FUSED)
    // Capture the opaque image BEFORE water/glass/weather can blend over it.
    // Match the opaque depth snapshot used by the reflection marcher. The
    // guarded puddle trace still sees zero coverage for sky and hand. Covered
    // water can also sample real clear-depth RGB, without foreground glass.
    reflectionSourceOut = vec4(0.0);
    float opaqueDepth = texture2D(depthtex1, captureCoord).r;
    if (opaqueDepth < 1.0) {
        // depthtex1 still contains the first-person hand with its compressed
        // projection. Exclude its exact draw marker, not a screen-depth range
        // that would also remove nearby world geometry.
        float handMask = decodeEffectHandMask(texture2D(colortex2, captureCoord).a);
        float opaqueCoverage = 1.0 - handMask;
        if (opaqueCoverage > 0.0) {
            // Zero-coverage hand RGB was multiplied by zero. Do not read
            // it; covered texels retain the same coordinate and expression.
            vec3 opaqueColor = texture2D(colortex0, captureCoord).rgb;
            // Active readers only distinguish coverage: no current tracer or
            // RGB filter consumes the retired axis/two-sided source tag. Keep
            // the exact RGB expression and skip its unused full-resolution
            // metadata fetch. Terrain metadata itself remains unchanged.
            reflectionSourceOut = vec4(max(opaqueColor, vec3(0.0)) * opaqueCoverage, 1.0);
        }
    } else {
        // Depth remains clear and the coverage tag remains zero. Deferred1
        // may refresh only this sky RGB after enhanced clouds; positive opaque
        // geometry and compressed-depth hand pixels are never refreshed.
        reflectionSourceOut = vec4(max(texture2D(colortex0, captureCoord).rgb, vec3(0.0)), 0.0);
    }
#elif !defined(YS_EXTENDED_MRT)
    reflectionSourceOut = vec4(0.0);
#endif

    vec2 cacheCoord = texcoord;
    // Match shaders.properties on both loaders. Legacy OptiFine keeps the
    // full viewport even with reflections disabled; Iris LOW can retain the
    // original quarter viewport or skip this pass entirely.
#if REFLECTIONS > 0 || !defined(IS_IRIS)
    vec2 cacheResolution = max(floor(vec2(viewWidth, viewHeight) * 0.25), vec2(1.0));
    if (any(greaterThanEqual(gl_FragCoord.xy, cacheResolution))) {
        emissiveCacheOut = vec4(0.0);
        return;
    }
    cacheCoord = gl_FragCoord.xy / cacheResolution;
#endif
#ifdef YS_EMISSIVE_CACHE_ACTIVE
    vec2 emissiveSourcePresence = vec2(1.0);
    #ifdef YS_EMISSIVE_OCCUPANCY_ACTIVE
        // No certificate queries when both effects are inactive at runtime.
        // The route requires both feature definitions, so both helpers exist.
        if (isColoredLightingActive() || isLocalHeatActive(isEyeInWater)) {
            emissiveSourcePresence = getEmissiveSourcePresence(
                cacheCoord, vec2(viewWidth, viewHeight));
        }
    #endif
    vec3 emissiveField = vec3(0.0);
    #if ENABLE_COLORED_LIGHTING > 0
        if (isColoredLightingActive() && emissiveSourcePresence.g > 0.0) {
            vec2 centerUV = getEffectSourceUV(cacheCoord);
            EffectGeometrySample centerSample = sampleEffectGeometry(centerUV);
            emissiveField = getEmissiveField(centerUV, centerSample);
        }
    #endif
    float heatField = 0.0;
    #if ENABLE_HEAT_HAZE > 0
        if (isLocalHeatActive(isEyeInWater) && emissiveSourcePresence.r > 0.0) {
            heatField = getHeatField(cacheCoord);
        }
    #endif
    // RGB is hue-preserving emissive spill; A is the independent heat field.
    emissiveCacheOut = vec4(emissiveField, heatField);
#else
    emissiveCacheOut = vec4(0.0);
#endif
}
