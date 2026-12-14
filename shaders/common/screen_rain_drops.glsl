#ifndef YS_SCREEN_RAIN_DROPS_GLSL
#define YS_SCREEN_RAIN_DROPS_GLSL

#if ENABLE_RAIN_DROPS > 0 && defined(OVERWORLD) && !(defined(MC_OS_MAC) && defined(DISTANT_HORIZONS))
float getRainScreenAmount() {
    #ifdef OVERWORLD
        // The loader smooths the combined rain/exposure/precipitation target.
        // Remove only its sub-per-mille exponential tail, continuously, so a
        // dry screen reaches exact zero and stops evaluating drop layers.
        return clamp((rainScreenWetness - 0.001) / 0.999, 0.0, 1.0);
    #else
        return 0.0;
    #endif
}

struct RainDropLayerSample {
    vec2 offset;
    float offsetWeight;
    float lensMask;
    float bodyMask;
    float trailMask;
    float specMask;
    float causticMask;
    float edgeMask;
};

RainDropLayerSample makeRainDropLayerSample() {
    RainDropLayerSample dropSample;
    dropSample.offset = vec2(0.0);
    dropSample.offsetWeight = 0.0;
    dropSample.lensMask = 0.0;
    dropSample.bodyMask = 0.0;
    dropSample.trailMask = 0.0;
    dropSample.specMask = 0.0;
    dropSample.causticMask = 0.0;
    dropSample.edgeMask = 0.0;
    return dropSample;
}

// Fast trigonometry-free 2D hash (avoids 2x sin() per raindrop cell).
vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

const float RAIN_DROP_BLOCK = 6.0;
const vec2 RAIN_DROP_ATLAS_SIZE = vec2(54.0, 18.0);
const vec2 RAIN_DROP_TILE_SIZE = vec2(18.0, 18.0);

vec2 getRainDropSubpixel(int index) {
    if (index == 0) return vec2(-0.28, -0.28);
    if (index == 1) return vec2(0.28, -0.28);
    if (index == 2) return vec2(-0.28, 0.28);
    return vec2(0.28, 0.28);
}

vec2 snapRainDropUV(vec2 uv, vec2 viewRes) {
    return (floor(clamp(uv, vec2(0.0), vec2(1.0)) * viewRes / RAIN_DROP_BLOCK) + 0.5) * RAIN_DROP_BLOCK / viewRes;
}

float quantizeRainCoverage(float v) {
    return floor(clamp(v, 0.0, 1.0) * 4.0 + 0.5) * 0.25;
}

vec2 getRainDropSpriteAnchor() {
    return vec2(RAIN_DROP_TILE_SIZE.x * 0.5, RAIN_DROP_TILE_SIZE.y * 0.58);
}

ivec2 getRainDropSpriteTexelCoord(vec2 localBlocks, vec2 offset) {
    vec2 anchor = getRainDropSpriteAnchor();
    return ivec2(floor(localBlocks + offset + anchor + 0.5));
}

vec4 sampleRainDropSpriteTexel(int spriteIndex, ivec2 spriteTexel) {
    if (any(lessThan(spriteTexel, ivec2(0))) || any(greaterThanEqual(spriteTexel, ivec2(RAIN_DROP_TILE_SIZE)))) {
        return vec4(0.0);
    }

    ivec2 atlasTexel = ivec2(int(float(spriteIndex) * RAIN_DROP_TILE_SIZE.x) + spriteTexel.x, spriteTexel.y);
    return sampleComposite2AtlasTexel(waterdropstex, atlasTexel, RAIN_DROP_ATLAS_SIZE);
}

float sampleRainDropSpriteRawCoverage(int spriteIndex, vec2 localBlocks, vec2 offset) {
    ivec2 spriteTexel = getRainDropSpriteTexelCoord(localBlocks, offset);
    return sampleRainDropSpriteTexel(spriteIndex, spriteTexel).a;
}

float getRainDropSpriteRadius(int spriteIndex) {
    if (spriteIndex == 0) return 0.90;
    if (spriteIndex == 1) return 1.15;
    return 1.42;
}

float sampleRainTrailCoverage(vec2 localBlocks, float radius, float stretch, float trailLenBlocks, float trailLife, float rnd) {
    float trailY = -localBlocks.y;
    float trailStart = radius * stretch * 0.65;
    float trailEnd = trailStart + trailLenBlocks;
    float padding = radius * 0.11 + 0.5;
    if (trailLife <= 0.0 || abs(localBlocks.x) > radius * 0.12 + padding
            || trailY < trailStart - padding || trailY > trailEnd + padding) return 0.0;
    float trailT = clamp((trailY - trailStart) / max(trailEnd - trailStart, 0.001), 0.0, 1.0);
    float drift = sin((trailY - trailStart) * 0.040 + rnd * 6.28318) * radius * mix(0.12, 0.04, trailT);
    float coverage = 0.0;
    vec2 trailA = vec2(drift * 0.80, -trailEnd);
    vec2 trailB = vec2(drift * 0.28, -trailStart);
    vec2 segment = trailB - trailA;
    float segmentLengthSquared = dot(segment, segment);

    for (int i = 0; i < 4; i++) {
        vec2 sp = localBlocks + getRainDropSubpixel(i);
        vec2 closest = trailA;
        if (segmentLengthSquared > 0.0001) {
            float h = clamp(dot(sp - trailA, segment) / segmentLengthSquared, 0.0, 1.0);
            closest = trailA + segment * h;
        }

        float localTrailY = -sp.y;
        float localT = clamp((localTrailY - trailStart) / max(trailEnd - trailStart, 0.001), 0.0, 1.0);
        float width = mix(radius * 0.11, radius * 0.018, localT);
        float core = 1.0 - smoothstep(width, width + 0.08, length(sp - closest));
        coverage += core * mix(1.0, 0.18, localT);
    }

    return quantizeRainCoverage(coverage * 0.25) * trailLife;
}

RainDropLayerSample sampleRainDropLayer(vec2 coord, vec2 viewRes, vec2 cellSizePx, float speed, float densityCut, float seedBias, vec2 trailRangePx, float layerStrength) {
    RainDropLayerSample layerSample = makeRainDropLayerSample();
    vec2 snappedCoord = snapRainDropUV(coord, viewRes);
    vec2 fragPx = vec2(snappedCoord.x * viewRes.x, (1.0 - snappedCoord.y) * viewRes.y);
    vec2 baseCell = floor(fragPx / cellSizePx);
    vec2 seedOffsetA = vec2(seedBias, seedBias * 0.37);
    vec2 seedOffsetB = vec2(seedBias + 19.3, seedBias + 47.1);
    float baseTime = frameTimeCounter * speed;
    float invBlock = 1.0 / RAIN_DROP_BLOCK;
    vec2 blockUV = vec2(RAIN_DROP_BLOCK / viewRes.x, RAIN_DROP_BLOCK / viewRes.y);
    // Droplets fall downward and only reach ~18% above their cell top: skip
    // the oy=+1 neighbor row on the upper 55% of every cell.
    float localCellY = fragPx.y - baseCell.y * cellSizePx.y;
    int maxOy = (localCellY > cellSizePx.y * 0.55) ? 1 : 0;

    for (int oy = -1; oy <= 1; oy++) {
        if (oy > maxOy) break;
        for (int ox = -1; ox <= 1; ox++) {
            vec2 cell = baseCell + vec2(float(ox), float(oy));
            vec2 rndA = hash22(cell + seedOffsetA);
            if (rndA.x < densityCut) continue;

            vec2 rndB = hash22(cell + seedOffsetB);
            vec2 cellOrigin = cell * cellSizePx;
            float baseX = cellOrigin.x + mix(cellSizePx.x * 0.22, cellSizePx.x * 0.78, rndB.x);
            // Coarse X-AABB reject BEFORE life/pow/sin math (~70% of cells exit here).
            if (abs(fragPx.x - baseX) > 64.0) continue;

            float speedScale = mix(0.94, 1.60, rndA.y);
            float t = fract(baseTime * speedScale + rndA.y * 11.37 + rndB.x * 5.13);
            float appear = smoothstep(0.02, 0.08, t);
            float bodyLife = appear * (1.0 - smoothstep(0.74, 0.92, t));
            float trailLife = smoothstep(0.10, 0.18, t) * (1.0 - smoothstep(0.84, 1.0, t));
            if (max(bodyLife, trailLife) <= 0.001) continue;

            float flow = smoothstep(0.05, 0.90, t);
            float mergePulse = step(0.74, rndB.y) * smoothstep(0.34, 0.56, flow) * (1.0 - smoothstep(0.62, 0.86, flow));
            // Fast sqrt-based powers replace pow(flow, 1.7) and pow(flow, 1.25).
            float sqrtFlow = sqrt(max(flow, 0.0));
            float fall = flow * sqrtFlow * mix(1.0, flow, 0.4) * (1.0 + 0.28 * mergePulse);
            float velocity = flow * sqrt(sqrtFlow);

            int spriteIndex = int(min(
                floor(fract(rndA.x * 13.17 + rndB.y * 7.31) * 3.0), 2.0));
            float radiusBlocks = getRainDropSpriteRadius(spriteIndex);
            float stretchAmount = velocity * velocity * (0.12 + 0.10 * mergePulse) * mix(0.92, 1.12, rndA.y);
            float stretch = 1.0 + stretchAmount;
            float trailLenPx = mix(trailRangePx.x, trailRangePx.y, rndB.x) * mix(0.30, 1.0, flow) * (1.0 + 0.16 * mergePulse) * mix(0.92, 1.12, float(spriteIndex) * 0.5);
            float driftPhase = flow * 4.71239 * (1.0 + rndB.y * 0.6) + rndA.y * 6.28318;
            float driftAmount = sin(driftPhase) * mix(0.6, 2.0, rndB.x) * (0.24 + 0.76 * velocity);
            driftAmount += sin(driftPhase * 0.53 + 1.7) * 0.24;
            float baseY = cellOrigin.y + mix(-cellSizePx.y * 0.18, cellSizePx.y * 1.10, fall);
            vec2 center = vec2(baseX + driftAmount, baseY);
            vec2 localPx = fragPx - center;
            float trailLenBlocks = (trailLenPx * invBlock) * mix(0.88, 1.18, float(spriteIndex) * 0.5);
            vec2 bodyBlocks = localPx * invBlock;

            // Tight AABB cull around the 18x18 drop sprite (max 3 taps inside).
            bool inSpriteBox = bodyBlocks.x >= -10.0 && bodyBlocks.x <= 9.0
                            && bodyBlocks.y >= -11.5 && bodyBlocks.y <= 8.5;
            bool inTrailX = trailLife > 0.0 && abs(bodyBlocks.x) <= radiusBlocks * 0.23 + 0.6;
            if (!inSpriteBox && !inTrailX) continue;

            float body = 0.0;
            float lens = 0.0;
            float spec = 0.0;
            float caustic = 0.0;
            float edge = 0.0;
            vec2 normal2D = vec2(0.0);

            if (inSpriteBox) {
                // 3-tap 2.5D pixel-lens evaluation (replaces 10-tap dilation).
                float covC = sampleRainDropSpriteRawCoverage(spriteIndex, bodyBlocks, vec2(0.0));
                float covU = sampleRainDropSpriteRawCoverage(spriteIndex, bodyBlocks, vec2(0.0, -1.0));
                float covR = sampleRainDropSpriteRawCoverage(spriteIndex, bodyBlocks, vec2(1.0, 0.0));
                float covMax = max(covC, max(covU, covR) * 0.88);
                if (covMax > 0.01) {
                    body = clamp(covC * bodyLife * 1.15, 0.0, 1.0);
                    lens = clamp(covMax * bodyLife * 1.08, 0.0, 1.0);

                    // 2.5D convex dome coordinates (normalized inside the bead).
                    vec2 normCoord = vec2(
                        bodyBlocks.x / max(radiusBlocks * 2.2, 0.001),
                        bodyBlocks.y / max(radiusBlocks * stretch * 2.2, 0.001)
                    );
                    vec2 grad = vec2(covC - covR, covC - covU);
                    normal2D = normCoord + grad * 0.65;

                    // Crisp 1-2 block specular sparkle near upper-left bead crown.
                    float r2 = dot(normCoord, normCoord);
                    float specDot = max(0.0, -normCoord.y * 0.85 - normCoord.x * 0.45);
                    spec = step(0.32, body)
                         * smoothstep(0.42, 0.88, specDot)
                         * (1.0 - smoothstep(0.25, 0.95, r2))
                         * bodyLife;

                    // Luminous lower crescent caustic (focused sky light in lower arc).
                    float lowerArc = smoothstep(0.18, 0.72, normCoord.y)
                                   * (1.0 - smoothstep(0.60, 1.15, abs(normCoord.x)));
                    caustic = step(0.18, body) * lowerArc * bodyLife;

                    // Delicate 1px outer glass rim contrast only along outer edge.
                    edge = clamp(max(covU, covR) - covC, 0.0, 1.0) * bodyLife;
                }
            }

            float trail = inTrailX
                ? sampleRainTrailCoverage(bodyBlocks, radiusBlocks, stretch, trailLenBlocks, trailLife, rndA.x)
                : 0.0;

            float dropMask = max(lens, trail * 0.48);
            if (dropMask <= 0.001) continue;

            // Convex water-bead refraction bends the background cleanly upward/inward.
            vec2 refractDir = vec2(normal2D.x, -normal2D.y);
            vec2 refractOffset = refractDir * (lens * 1.75 + trail * 0.16) * layerStrength * blockUV;

            float w = lens * 2.4 + trail * 0.24;
            layerSample.offset += refractOffset * w;
            layerSample.offsetWeight += w;
            layerSample.lensMask = max(layerSample.lensMask, lens);
            layerSample.bodyMask = max(layerSample.bodyMask, body);
            layerSample.trailMask = max(layerSample.trailMask, trail);
            layerSample.specMask = max(layerSample.specMask, spec);
            layerSample.causticMask = max(layerSample.causticMask, caustic);
            layerSample.edgeMask = max(layerSample.edgeMask, edge);
        }
    }

    return layerSample;
}

vec3 addRainDrops(vec3 col, vec2 coord) {
    if (isEyeInWater != 0) return col;

    float rainAmount = getRainScreenAmount();
    if (rainAmount <= 0.0 || RAIN_DROPS_OPACITY <= 0.0) return col;

    // Keep the central crosshair clear while preserving lush peripheral droplets.
    vec2 centerDelta = (coord - 0.5) * vec2(aspectRatio, 1.0);
    float centerClear = mix(0.28, 1.0, smoothstep(0.08, 0.28, length(centerDelta)));

    vec2 viewRes = vec2(viewWidth, viewHeight);
    RainDropLayerSample largeDrops = sampleRainDropLayer(coord, viewRes, vec2(176.0, 216.0), 0.092, 0.915, 0.0, vec2(48.0, 96.0), 1.0);
    RainDropLayerSample mediumDrops = sampleRainDropLayer(coord, viewRes, vec2(132.0, 164.0), 0.128, 0.965, 31.7, vec2(28.0, 58.0), 0.82);

    float lensMask = clamp(max(largeDrops.lensMask, mediumDrops.lensMask), 0.0, 1.0);
    float bodyMask = clamp(max(largeDrops.bodyMask, mediumDrops.bodyMask), 0.0, 1.0);
    float trailMask = clamp(max(largeDrops.trailMask, mediumDrops.trailMask), 0.0, 1.0);
    float specMask = clamp(max(largeDrops.specMask, mediumDrops.specMask), 0.0, 1.0);
    float causticMask = clamp(max(largeDrops.causticMask, mediumDrops.causticMask), 0.0, 1.0);
    float edgeMask = clamp(max(largeDrops.edgeMask, mediumDrops.edgeMask), 0.0, 1.0);

    float wetMask = max(bodyMask, max(lensMask, trailMask * 0.30));
    if (wetMask <= 0.001) return col;

    vec2 offset = largeDrops.offset + mediumDrops.offset;
    float offsetWeight = largeDrops.offsetWeight + mediumDrops.offsetWeight;
    if (offsetWeight > 0.001) {
        offset /= offsetWeight;
    }
    offset *= 0.85;

    vec2 snappedCoord = snapRainDropUV(coord, viewRes);
    vec2 sampleUV = snapRainDropUV(clamp(snappedCoord + offset, vec2(0.0), vec2(1.0)), viewRes);
    vec3 refracted = sampleComposite2Texture(colortex0, sampleUV).rgb;

    // Clean optical refraction (no murky grey-blue interior fill).
    vec3 skyReflect = mix(vec3(0.74, 0.84, 0.96), clamp(skyColor * 1.15 + 0.18, 0.0, 1.0), 0.50);
    vec3 glassColor = refracted * (1.0 + 0.06 * bodyMask);
    // Delicate outer rim contrast only on the 1px outer silhouette.
    glassColor *= 1.0 - edgeMask * 0.08;
    // Focused luminous sky caustic along the lower meniscus arc.
    glassColor += skyReflect * causticMask * (0.22 + 0.10 * rainAmount);
    // Crisp bright pixel specular sparkle on the upper bead crown.
    glassColor += vec3(0.96, 0.98, 1.00) * specMask * (0.42 + 0.16 * rainAmount);

    vec3 wetColor = mix(col, glassColor, clamp(lensMask * 1.15 + trailMask * 0.32, 0.0, 1.0));
    // Subtle glistening trail hint without darkening.
    wetColor += skyReflect * trailMask * 0.035;

    float rainDropOpacity = RAIN_DROPS_OPACITY;
    float finalMix = clamp((max(lensMask, bodyMask) + trailMask * 0.25) * rainDropOpacity * centerClear, 0.0, 1.0);
    // Continuous drying envelope with crosshair clearance already folded into finalMix.
    finalMix *= rainAmount;
    return mix(col, wetColor, finalMix);
}
#endif

#endif
