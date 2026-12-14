#ifndef YS_VOLUME_RESOLVE_GLSL
#define YS_VOLUME_RESOLVE_GLSL

#include "/common/pixel_style.glsl"
#include "/common/volume_depth.glsl"
#include "/common/volume_night.glsl"
#include "/common/volume_scene.glsl"
#include "/common/volume_dh_depth.glsl"
#include "/common/volume_composition.glsl"
#include "/common/texture_grad_capabilities.glsl"

#if defined(YS_GLSL_MODERN) || defined(YS_TEXTURE_GRAD_ARB)
vec4 sampleVolumeNeighbour(vec2 sampleCell, vec2 fullResolution) {
    // This repair is conditional per pixel. Explicit LOD avoids undefined
    // derivatives and stale higher mips from colortex1's later bloom role.
    vec2 uv = (sampleCell + 0.5) / fullResolution;
    #ifdef YS_GLSL_MODERN
        return textureLod(colortex1, uv, 0.0);
    #else
        return texture2DLod(colortex1, uv, 0.0);
    #endif
}
#endif

vec3 resolveVolumeLight(vec2 coord, bool directWater, float waterDepth) {
    if (isSolarVolumeDark(timeAngle)) return vec3(0.0);
    if (!isVolumeMediumActive(isEyeInWater)) return vec3(0.0);
    vec2 fullResolution = vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
    vec2 cacheResolution = max(floor(fullResolution * 0.25), vec2(1.0));
    vec2 styleCell = floor(coord * fullResolution / float(GODRAYS_PIXEL_SIZE));
    // The light's render grid remains independently adjustable; it never
    // controls the final Bayer phase. Test scene depth at the actual pixel.
    vec2 lightCoord = clamp((styleCell + 0.5) * float(GODRAYS_PIXEL_SIZE) / fullResolution,
                           0.5 / fullResolution, 1.0 - 0.5 / fullResolution);
    vec2 cachePosition = lightCoord * cacheResolution - 0.5;
    vec2 cacheCell = floor(cachePosition);
    vec2 fraction = fract(cachePosition);
    float sceneDepth = waterDepth;
    if (!directWater) sceneDepth = getVolumeSceneRay(coord).depth;
    float sceneDistance = length(reconstructViewPositionFast(vec3(coord, sceneDepth)));
    #ifdef YS_VOLUME_DH_DEPTH
    if (!directWater) sceneDistance = applyVolumeDhEndDistance(coord, sceneDepth, sceneDistance);
    #endif
    sceneDistance = getVolumeIntegrationLength(sceneDistance);
    float tolerance = max(0.65, sceneDistance * 0.06);
    vec3 matched = vec3(0.0);
    float matchedWeight = 0.0;
    vec3 partial = vec3(0.0);
    float invalidSpatialWeight = 0.0;
    float validSpatialWeight = 0.0;
    vec3 nearbyMatched = vec3(0.0);
    float nearbyMatchedWeight = 0.0;

    // Joint bilateral reconstruction. A nearest-depth winner followed by a
    // hard zero at unmatched silhouettes punched dark flecks into bright
    // mist. Four positive weights vary continuously with the camera instead.
    vec4 samples[4];
    float spatialWeights[4];
    bool allDepthsMatched = true;
    for (int i = 0; i < 4; i++) {
        vec2 offset = vec2(mod(float(i), 2.0), floor(float(i) * 0.5));
        vec2 sampleCell = clamp(cacheCell + offset, vec2(0.0), cacheResolution - 1.0);
        samples[i] = texture2D(colortex1, (sampleCell + 0.5) / fullResolution);
        vec2 weights = mix(vec2(1.0) - fraction, fraction, offset);
        spatialWeights[i] = weights.x * weights.y;
        float depth = samples[i].a;
        allDepthsMatched = allDepthsMatched && depth >= 0.0 && abs(depth - sceneDistance) <= tolerance;
    }
    // All four bilateral factors are one. Their spatial weights are kept in
    // the same order and normalized as in the full silhouette reconstruction.
    if (allDepthsMatched) {
        for (int i = 0; i < 4; i++) {
            matched += max(samples[i].rgb, vec3(0.0)) * spatialWeights[i];
            matchedWeight += spatialWeights[i];
        }
        return max(matched / max(matchedWeight, 0.0001), vec3(0.0));
    }
    for (int i = 0; i < 4; i++) {
        vec4 candidate = samples[i];
        float spatialWeight = spatialWeights[i];
        if (candidate.a < 0.0) {
            invalidSpatialWeight += spatialWeight;
            continue;
        }
        float depthWeight = 1.0 - smoothstep(tolerance, tolerance * 2.0,
                                             abs(candidate.a - sceneDistance));
        vec3 radiance = max(candidate.rgb, vec3(0.0));
        validSpatialWeight += spatialWeight;
        matched += radiance * (spatialWeight * depthWeight);
        matchedWeight += spatialWeight * depthWeight;
        // At the default 4px grid, three already-fetched taps have zero
        // bilinear weight. They can still represent a thin foreground or a
        // background gap that the dominant quarter texel did not contain.
        nearbyMatched += radiance * depthWeight;
        nearbyMatchedWeight += depthWeight;
        // Subpixel geometry may have no representative in the quarter buffer.
        // Conservatively truncate longer integrals instead of returning black;
        // shorter integrals remain partial (never extrapolated behind a leaf).
        partial += radiance * spatialWeight
                 * min(1.0, sceneDistance / max(candidate.a, 0.001));
    }
    vec3 result = mix(partial, matched / max(matchedWeight, 0.0001),
                      smoothstep(0.0, 0.25, matchedWeight));
    // Missing hand coverage and missing scene-depth support are independent.
    // A tiny sentinel weight must not keep an unrelated short ray as the
    // background. Test depth support relative to the remaining valid coverage
    // so that even a tiny compatible, zero-radiance shadow remains valid data.
    // An entirely invalid footprint keeps the existing hand-only ring repair.
    bool missingDepthSupport = validSpatialWeight > 0.0
                            && matchedWeight <= 0.0001 * validSpatialWeight;
    if (missingDepthSupport && nearbyMatchedWeight > 0.0001) {
        // These already-fetched rays replace the unsupported depth layer,
        // not just its sentinel coverage. Do not undo this selection below.
        return max(nearbyMatched / nearbyMatchedWeight, vec3(0.0));
    }
    #if defined(YS_GLSL_MODERN) || defined(YS_TEXTURE_GRAD_ARB)
        if (invalidSpatialWeight > 0.0 || missingDepthSupport) {
            // At the default 4px grid the normal four-tap footprint collapses
            // to one quarter texel. A hand at that texel must not cut a dark
            // 4x4 hole out of adjacent BACKGROUND pixels. A short world ray
            // (including a third-person body) can cause the same missing
            // support without a hand sentinel. Repair that case only when
            // none of the existing four taps represents the target depth.
            vec2 ringCenter = floor(cachePosition + 0.5);
            vec3 replacement = vec3(0.0);
            float replacementWeight = 0.0;
            for (int i = 0; i < 8; i++) {
                // Enumerate a 3x3 ring without its centre: 0,1,2,3,5,6,7,8.
                float index = float(i + (i >= 4 ? 1 : 0));
                vec2 offset = vec2(mod(index, 3.0), floor(index / 3.0)) - 1.0;
                vec2 sampleCell = clamp(ringCenter + offset, vec2(0.0), cacheResolution - 1.0);
                vec4 candidate = sampleVolumeNeighbour(sampleCell, fullResolution);
                if (candidate.a < 0.0) continue;
                float depthWeight = 1.0 - smoothstep(tolerance, tolerance * 2.0,
                                                     abs(candidate.a - sceneDistance));
                vec2 delta = sampleCell - cachePosition;
                float weight = depthWeight / (1.0 + dot(delta, delta));
                replacement += max(candidate.rgb, vec3(0.0)) * weight;
                replacementWeight += weight;
            }
            if (replacementWeight > 0.0001) {
                if (missingDepthSupport) {
                    // Replace an unrepresented layer with recorded rays of
                    // that layer, never with guessed sky or background light
                    // truncated across the player/terrain silhouette.
                    result = replacement / replacementWeight;
                } else {
                    // The old partial integral includes missing hand coverage
                    // as zero. Normalize only the remaining support before
                    // mixing it with its replacement; a constant field must
                    // stay constant even below 25 percent valid coverage.
                    float invalidCoverage = clamp(invalidSpatialWeight, 0.0, 1.0);
                    float validCoverage = 1.0 - invalidCoverage;
                    if (validCoverage > 0.0) {
                        float validDepthWeight = matchedWeight / validCoverage;
                        result = mix(partial / validCoverage,
                            (matched / validCoverage) / max(validDepthWeight, 0.0001),
                            smoothstep(0.0, 0.25, validDepthWeight));
                    }
                    // Replace missing coverage, never ADD another normalized
                    // field. Valid zero-radiance shadows participate normally.
                    result = mix(result, replacement / replacementWeight,
                                 invalidCoverage);
                }
            }
            // Without depth-compatible recorded rays, retain the old result:
            // no invented sky or extrapolated hidden background behind a hand.
        }
    #endif
    return max(result, vec3(0.0));
}

vec3 getResolvedVolumeLight(vec2 coord) {
    return resolveVolumeLight(coord, false, 0.0);
}

// An uncovered water surface owns depthtex0 at this exact receiver UV.
vec3 getWaterReceiverVolumeLight(vec2 coord, float waterDepth) {
    return resolveVolumeLight(coord, true, waterDepth);
}

// Fast 1-tap quarter-cache lookup for reflected water hits (avoids repeating
// full 4..12-tap bilateral depth reconstruction inside SSR). Explicit LOD 0
// prevents divergent SSR branches from sampling stale bloom mips on colortex1.
vec3 sampleFastAirVolumeLight(vec2 coord) {
    if (isSolarVolumeDark(timeAngle)) return vec3(0.0);
    if (!isVolumeMediumActive(isEyeInWater)) return vec3(0.0);
    vec2 fullRes = vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
    vec2 cacheRes = max(floor(fullRes * 0.25), vec2(1.0));
    vec2 cacheUV = clamp(coord * cacheRes, vec2(0.5), cacheRes - vec2(0.5)) / fullRes;
    #ifdef YS_GLSL_MODERN
        vec4 s = textureLod(colortex1, cacheUV, 0.0);
    #elif defined(YS_TEXTURE_GRAD_ARB)
        vec4 s = texture2DLod(colortex1, cacheUV, 0.0);
    #else
        vec4 s = texture2D(colortex1, cacheUV);
    #endif
    return s.a >= 0.0 ? max(s.rgb, vec3(0.0)) : vec3(0.0);
}

#endif
