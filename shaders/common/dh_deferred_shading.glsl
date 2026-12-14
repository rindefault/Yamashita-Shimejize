#ifndef YS_DH_DEFERRED_SHADING_GLSL
#define YS_DH_DEFERRED_SHADING_GLSL

#if SHADOW_MODE == 1 || SHADOW_MODE == 2
// Compact 12-step screen-space sun raymarch against dhDepthTex0 with 2x2 Bayer
// initial-step jitter, cached so no pixel ever marches toward the sun twice.
// - needAny (Section 1 fail-safe): any DH/native occlusion or OOB/behind-camera
//   exit leaves clearConf = 0.0 (no false sun flash under overhangs); only a
//   complete clear march sets clearConf = smoothstep(0.0, 0.04, minEdge).
// - needDhOnly (Section 3 relief/canopy shadow): requires two consecutive DH
//   overlaps with clear native depth and fades near screen edge & steps 9..12.
void traceDhSunOcclusion(ivec2 p, vec3 origin, vec3 sun, float z,
                         bool needAny, bool needDhOnly, ivec2 size, vec2 invSize,
                         out bool hitAny, out float clearConf,
                         out bool hitDhOnly, out float dhTraceFade) {
    float stepLen = max(0.45, 0.0052 * z);
    int bayerIdx = ((p.x & 1) << 1) | ((p.x ^ p.y) & 1);
    float travel = stepLen * (float(bayerIdx) * 0.18);
    int streakAny = 0;
    int streakDh = 0;
    ivec2 last = p;
    float minEdge = 1.0;
    hitAny = false;
    clearConf = 0.0;
    hitDhOnly = false;
    dhTraceFade = 0.0;
    bool exitedEarly = false;
    vec4 clipOrigin = dhProjection * vec4(origin, 1.0);
    vec4 clipDir = dhProjection * vec4(sun, 0.0);
    for (int i = 1; i <= 12; i++) {
        travel += stepLen;
        vec4 clip = clipOrigin + clipDir * travel;
        if (clip.w <= 0.0) { exitedEarly = true; break; }
        vec2 qUV = 0.5 + 0.5 * (clip.xy / clip.w);
        ivec2 q = ivec2(floor(qUV * vec2(size)));
        if (any(lessThan(q, ivec2(1))) || any(greaterThanEqual(q, size - 1))) { exitedEarly = true; break; }
        if (all(equal(q, last))) { stepLen *= 1.26; continue; }
        last = q;
        float edge = min(min(qUV.x, 1.0 - qUV.x), min(qUV.y, 1.0 - qUV.y));
        minEdge = min(minEdge, edge);
        float dQ = texelFetch(dhDepthTex0, q, 0).r;
        float s = dQ < 1.0 ? dhLinearZ(dQ) : 0.0;
        float overlap = -(origin.z + sun.z * travel) - s;
        float minOverlap = max(0.22, 0.004 * z + 0.12 * stepLen);
        float maxOverlapDh = clamp(2.5 + 0.35 * travel + 0.015 * z, 2.5, 16.0);
        float maxOverlapWide = clamp(6.0 + 0.60 * travel + 0.04 * z, 6.0, 28.0);
        bool dhNarrowHit = s > 0.0 && overlap > minOverlap && overlap < maxOverlapDh;
        bool dhWideHit = s > 0.0 && overlap > minOverlap && overlap < maxOverlapWide;

        // Fetch depthtex0 lazily only when a check actually depends on native depth.
        float nativeDepth = 1.0;
        if ((needAny && !hitAny && dQ >= 1.0) || (needDhOnly && !hitDhOnly && dhNarrowHit)) {
            nativeDepth = texelFetch(depthtex0, q, 0).r;
        }
        if (needAny && !hitAny) {
            bool nativeHit = dQ >= 1.0 && nativeDepth < 1.0;
            if (nativeHit || dhWideHit) {
                streakAny++;
                if (streakAny == 2 || (stepLen >= 1.5 && (nativeHit || overlap > minOverlap + 0.35))) {
                    hitAny = true;
                    clearConf = 0.0;
                }
            } else {
                streakAny = 0;
            }
        }
        if (needDhOnly && !hitDhOnly) {
            if (dhNarrowHit && nativeDepth == 1.0) streakDh++;
            else streakDh = 0;
            if (streakDh == 2) {
                hitDhOnly = true;
                float edgeFade = smoothstep(0.0, 0.04, edge);
                dhTraceFade = (1.0 - smoothstep(9.0, 12.0, float(i))) * edgeFade;
            }
        }
        if ((!needAny || hitAny) && (!needDhOnly || hitDhOnly)) break;
        stepLen *= 1.26;
    }
    if (needAny && !hitAny && !exitedEarly) {
        clearConf = smoothstep(0.0, 0.04, minEdge);
    }
}
#endif

// Reconstruct local geometric normal from nearest-depth dhDepthTex0 neighbours
// so faces already turned away from the sun are never double-darkened.
bool reconstructDhNormal(ivec2 p, vec3 start, float z, vec2 invSize, out vec3 geoN) {
    float edgeTol = max(0.85, 0.03 * z);
    float dR = texelFetch(dhDepthTex0, p + ivec2(1, 0), 0).r;
    float dL = texelFetch(dhDepthTex0, p - ivec2(1, 0), 0).r;
    float dU = texelFetch(dhDepthTex0, p + ivec2(0, 1), 0).r;
    float dD = texelFetch(dhDepthTex0, p - ivec2(0, 1), 0).r;
    float zR = dR < 1.0 ? dhLinearZ(dR) : 0.0;
    float zL = dL < 1.0 ? dhLinearZ(dL) : 0.0;
    float zU = dU < 1.0 ? dhLinearZ(dU) : 0.0;
    float zD = dD < 1.0 ? dhLinearZ(dD) : 0.0;
    float dzR = dR < 1.0 ? abs(zR - z) : 1e9;
    float dzL = dL < 1.0 ? abs(zL - z) : 1e9;
    float dzU = dU < 1.0 ? abs(zU - z) : 1e9;
    float dzD = dD < 1.0 ? abs(zD - z) : 1e9;
    if (min(dzR, dzL) > edgeTol || min(dzU, dzD) > edgeTol) {
        geoN = vec3(0.0);
        return false;
    }
    vec3 dPdx = dzR <= dzL ? (dhViewPosFromZ(p + ivec2(1, 0), zR, invSize) - start)
                           : (start - dhViewPosFromZ(p - ivec2(1, 0), zL, invSize));
    vec3 dPdy = dzU <= dzD ? (dhViewPosFromZ(p + ivec2(0, 1), zU, invSize) - start)
                           : (start - dhViewPosFromZ(p - ivec2(0, 1), zD, invSize));
    geoN = cross(dPdx, dPdy);
    float nLen2 = dot(geoN, geoN);
    if (nLen2 <= 1e-12) return false;
    geoN *= inversesqrt(nLen2);
    // Orient normal toward the camera along the view ray, not assuming geoN.z > 0.
    if (dot(geoN, start) > 0.0) geoN = -geoN;
    return true;
}

// 1) Compact 4x3 Bayer-rotated screen-space L1 skyLight diffusion (skips z > 110)
// with 3D world-space Manhattan distance, early candSky <= skyEff prune, and
// symmetric perspective visibility checks (1/2/3 points for r=2.5/6.0/11.5b).
float diffuseDhSkyLight(ivec2 p, vec3 start, float z, float skyLocal,
                        float pxPerBlock, ivec2 size, vec2 invSize) {
    if (z > 110.0) return skyLocal;
    const vec2 rot4[4] = vec2[4](
        vec2(1.0,        0.0),
        vec2(0.92387953, 0.38268343),
        vec2(0.70710678, 0.70710678),
        vec2(0.38268343, 0.92387953)
    );
    vec2 rBasis = rot4[((p.x & 1) << 1) | ((p.x ^ p.y) & 1)];
    vec2 dirs4[4];
    dirs4[0] =  rBasis;
    dirs4[1] =  vec2(-rBasis.y, rBasis.x);
    dirs4[2] = -rBasis;
    dirs4[3] =  vec2( rBasis.y,-rBasis.x);
    const float radii3[3] = float[3](2.5, 6.0, 11.5);
    float maxRadiusPx = 0.38 * float(size.y);
    float skyEff = skyLocal;
    for (int ri = 0; ri < 3; ++ri) {
        if (skyEff >= 0.96) break;
        float rPx = clamp(radii3[ri] * pxPerBlock, 2.0, maxRadiusPx);
        int visSteps = ri + 1;
        float invVis = 1.0 / float(visSteps + 1);
        for (int di = 0; di < 4; ++di) {
            if (skyEff >= 0.96) break;
            ivec2 q = p + ivec2(round(dirs4[di] * rPx));
            if (any(lessThan(q, ivec2(1))) || any(greaterThanEqual(q, size - 1))) continue;
            float metaQ = texelFetch(colortex15, q, 0).a;
            if (metaQ < 0.5) continue;
            float dQ = texelFetch(dhDepthTex0, q, 0).r;
            if (dQ >= 1.0) continue;
            float skyQ; bool leafQ, emQ;
            decodeDhBankMeta(metaQ, skyQ, leafQ, emQ);
            if (skyQ <= skyLocal) continue;
            float zQ = dhLinearZ(dQ);
            float zCap = skyQ > 0.99 ? 36.0 : 15.0;
            if (abs(zQ - z) >= zCap) continue;
            vec3 posQ = dhViewPosFromZ(q, zQ, invSize);
            vec3 deltaW = mat3(gbufferModelViewInverse) * (posQ - start);
            if (abs(deltaW.y) >= 32.0) continue;
            // Open-sky column above q (skyQ==1) has skyLight=15 at every y >= y_q;
            // only penalize upward deltaW.y (pits/caves below q), never downhill open sky.
            float dL1 = skyQ > 0.99
                ? (abs(deltaW.x) + abs(deltaW.z) + max(0.0, deltaW.y))
                : (abs(deltaW.x) + abs(deltaW.y) + abs(deltaW.z));
            if (dL1 >= 15.0) continue;
            float candSky = skyQ * max(0.0, 1.0 - dL1 / 15.0);
            if (candSky <= skyEff) continue;
            bool occluded = false;
            for (int mi = 1; mi <= visSteps; ++mi) {
                float ft = float(mi) * invVis;
                ivec2 qMid = ivec2(round(mix(vec2(p), vec2(q), ft)));
                float dMid = texelFetch(dhDepthTex0, qMid, 0).r;
                if (dMid < 1.0) {
                    float zMid = dhLinearZ(dMid);
                    float zInterp = (z * zQ) / max(mix(zQ, z, ft), 0.001);
                    if (zMid < zInterp - 2.5) { occluded = true; break; }
                }
            }
            if (occluded) continue;
            skyEff = candSky;
        }
    }
    return mix(skyLocal, skyEff, 1.0 - smoothstep(88.0, 110.0, z));
}

// 2) 4-direction x 2-step Bayer-rotated screen-horizon AO (HBAO) in 3D view-space,
// active only where blocks remain screen-resolved (pxPerBlock > 1.5) and fog <= 0.72.
float computeDhHbao(ivec2 p, vec3 start, vec3 geoN, float z,
                    float pxPerBlock, float fogAmount, ivec2 size, vec2 invSize) {
    if (fogAmount > 0.72) return 1.0;
    float distFade = smoothstep(1.5, 3.0, pxPerBlock) * (1.0 - smoothstep(0.55, 0.72, fogAmount));
    if (distFade <= 0.001) return 1.0;
    // 2x2 Bayer rotation across {0, 22.5, 45, 67.5} deg covers 16 angles with 4x2 taps.
    const vec2 rot4[4] = vec2[4](
        vec2(1.0,        0.0),
        vec2(0.92387953, 0.38268343),
        vec2(0.70710678, 0.70710678),
        vec2(0.38268343, 0.92387953)
    );
    vec2 rBasis = rot4[((p.x & 1) << 1) | ((p.x ^ p.y) & 1)];
    vec2 dirs4[4];
    dirs4[0] =  rBasis;
    dirs4[1] =  vec2(-rBasis.y, rBasis.x);
    dirs4[2] = -rBasis;
    dirs4[3] =  vec2( rBasis.y,-rBasis.x);
    const float minPx[2] = float[2](1.5, 5.5);
    const float blkSteps[2] = float[2](0.30, 0.95);
    const float maxDist = 1.62;
    const float maxDist2 = maxDist * maxDist;
    const float invMaxDist = 1.0 / maxDist;
    const float sinBias = 0.14;
    const float invOneMinusBias = 1.0 / (1.0 - sinBias);
    float occSum = 0.0;
    for (int di = 0; di < 4; ++di) {
        float bestDir = 0.0;
        for (int si = 0; si < 2; ++si) {
            float rPx = max(minPx[si], blkSteps[si] * pxPerBlock);
            ivec2 sq = p + ivec2(round(dirs4[di] * rPx));
            if (any(lessThan(sq, ivec2(1))) || any(greaterThanEqual(sq, size - 1))) break;
            float dQ = texelFetch(dhDepthTex0, sq, 0).r;
            if (dQ >= 1.0) continue;
            float zQ = dhLinearZ(dQ);
            if (abs(zQ - z) >= maxDist) continue;
            vec3 pq = dhViewPosFromZ(sq, zQ, invSize);
            vec3 v = pq - start;
            float dist2 = dot(v, v);
            if (dist2 > 0.0025 && dist2 < maxDist2) {
                float invDist = inversesqrt(dist2);
                float sinH = dot(v, geoN) * invDist;
                if (sinH > sinBias) {
                    float u = max(1.0 - (dist2 * invDist) * invMaxDist, 0.0);
                    float falloff = u * inversesqrt(max(sqrt(u), 1e-6));
                    float contrib = (sinH - sinBias) * invOneMinusBias * falloff;
                    bestDir = max(bestDir, contrib);
                }
            }
        }
        occSum += bestDir;
    }
    float occNorm = occSum * 0.25;
    return 1.0 - min(0.42, (1.0 - exp(-occNorm * 5.2)) * 0.46) * distFade;
}

vec3 applyDhSurfaceShading(vec3 surfBefore, ivec2 p, vec3 start, vec3 geoN, float z,
                           float skyLocal, bool isLeaf, bool isEmissive,
                           vec3 sun, float NoL, float normalUp, float sunUp,
                           AtmosphereState atmosphere, float sunVisibility, float solarEnergy,
                           float pxPerBlock, float fogAmount, ivec2 size, vec2 invSize) {
    vec3 surf = surfBefore;
    #if SHADOW_MODE == 1 || SHADOW_MODE == 2
    float leafExp = 1.0;
    if (isLeaf) {
        float le = clamp((skyLocal - 0.95) * 20.0, 0.0, 1.0);
        leafExp = le * (2.0 - le);
    }
    float shadowDistFade = 1.0 - smoothstep(0.84, 1.0, length(start) / max(shadowDistance, 1.0));
    float minNoL = isLeaf ? -0.64 : 0.02;
    // Skip expensive screen-space sun tracing during heavy rain (solarEnergy < 0.18).
    bool sunTraceActive = solarEnergy >= 0.18 && shadowDistFade > 0.001 && SHADOW_DARKNESS > 0.0;
    bool canShadowSec3 = !isEmissive && skyLocal > 0.001 && (!isLeaf || leafExp > 0.001)
                      && sunTraceActive && NoL > minNoL;
    bool sunTraced = false;
    bool cachedHitDh = false;
    float cachedTraceFade = 0.0;
    #endif

    float skyEff = skyLocal;
    float sa0 = skyLocal * skyLocal * (3.0 - 2.0 * skyLocal);
    if (!isEmissive && skyLocal < 0.99) {
        skyEff = diffuseDhSkyLight(p, start, z, skyLocal, pxPerBlock, size, invSize);
        if (skyEff > skyLocal + 0.005) {
            float directScale1 = 0.0;
            if (!isLeaf && NoL > 0.02 && solarEnergy > 0.0) {
                float sunVis = 1.0;
                #if SHADOW_MODE == 1 || SHADOW_MODE == 2
                if (sunTraceActive) {
                    vec3 origin1 = start + geoN * max(0.08, 0.002 * z);
                    bool occluded1;
                    float clearConf;
                    traceDhSunOcclusion(p, origin1, sun, z, true, canShadowSec3, size, invSize,
                                        occluded1, clearConf, cachedHitDh, cachedTraceFade);
                    sunTraced = true;
                    float shadowFloor = 1.0 - clamp(SHADOW_DARKNESS, 0.0, 1.0) * shadowDistFade;
                    sunVis = occluded1 ? shadowFloor : mix(shadowFloor, 1.0, clearConf);
                }
                #endif
                directScale1 = sunVis * smoothstep(0.02, 0.10, NoL);
            }
            vec3 amb0, direct0, amb1, direct1;
            getReceiverDiffuseComponents(atmosphere, skyLocal, NoL, normalUp, sunUp,
                sunVisibility, solarEnergy, screenBrightness, isLeaf, FLAT_LIGHTING == 1, 1.0,
                amb0, direct0);
            getReceiverDiffuseComponents(atmosphere, skyEff, NoL, normalUp, sunUp,
                sunVisibility, solarEnergy, screenBrightness, isLeaf, FLAT_LIGHTING == 1, directScale1,
                amb1, direct1);
            vec3 denom = max(applyNightVisionLift(amb0 + direct0), vec3(1e-4));
            vec3 numer = applyNightVisionLift(max(amb1, amb0) + max(direct1, direct0));
            surf *= clamp(numer / denom, vec3(1.0), vec3(24.0));
        }
    }

    if (!isEmissive) {
        surf *= computeDhHbao(p, start, geoN, z, pxPerBlock, fogAmount, size, invSize);
    }

    // 3) Localized directional relief and canopy shadows from dhDepthTex0,
    // reusing any cached raymarch from Section 1 and fading across shadowDistance.
    #if SHADOW_MODE == 1 || SHADOW_MODE == 2
    if (canShadowSec3) {
        if (!sunTraced) {
            vec3 origin = start + geoN * max(0.08, 0.002 * z);
            if (isLeaf && NoL < 0.0) origin += sun * max(0.20, 0.004 * z);
            bool unusedAny;
            float unusedConf;
            traceDhSunOcclusion(p, origin, sun, z, false, true, size, invSize,
                                unusedAny, unusedConf, cachedHitDh, cachedTraceFade);
        }
        if (cachedHitDh) {
            float saEff = skyEff * skyEff * (3.0 - 2.0 * skyEff);
            float directSkyScale = sa0 > 0.0 ? (sa0 / max(saEff, sa0)) : 0.0;
            float directShare = isLeaf
                ? (0.60 * smoothstep(-0.65, 0.0, NoL) * leafExp)
                : ((NoL / (NoL + 0.55)) * directSkyScale);
            float atten = clamp(directShare * 0.85, 0.0, 0.56) * solarEnergy
                        * clamp(SHADOW_DARKNESS, 0.0, 1.0) * cachedTraceFade * shadowDistFade;
            surf *= (1.0 - atten);
        }
    }
    #endif

    return surf;
}

#endif
