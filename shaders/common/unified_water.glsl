#ifndef YS_UNIFIED_WATER_GLSL
#define YS_UNIFIED_WATER_GLSL
uniform sampler2D colortex14, colortex15;
#ifndef YS_DH_DEPTH_UNIFORMS
uniform sampler2D dhDepthTex0;
uniform mat4 dhProjectionInverse;
#endif

#include "/common/scene_depth.glsl"
#include "/common/water_opacity.glsl"

// Both meshes read the same immutable opaque epoch. Shaded native (colortex5)
// strictly overrides DH (colortex15) wherever depthtex1 < 1.0; DH is read only
// beyond native depth. Hand and clear depth are never reflection hits.
vec4 sampleUnifiedWaterBank(vec2 uv) {
    float depth = sampleReflectionTexture(depthtex1, uv).r;
    if (depth < 1.0) {
        if (isMiniatureSourceHand(uv)) return vec4(0.0);
        vec4 nativeColor = sampleReflectionTexture(colortex5, uv);
        if (decodeReflectionSourceCoverage(nativeColor.a) <= 0.0) return vec4(0.0);
        return vec4(nativeColor.rgb, linearizePerspectiveDepth(depth, gbufferProjectionInverse));
    }
    return sampleReflectionTexture(colortex15, uv);
}

// Depth-only probe for SSR marching: skips colortex5/colortex2 reads on empty
// steps; native hits validate hand and coverage only upon actual intersection.
float sampleUnifiedWaterDepth(vec2 uv, out bool isNativeDepth) {
    float depth = sampleReflectionTexture(depthtex1, uv).r;
    if (depth < 1.0) {
        isNativeDepth = true;
        return linearizePerspectiveDepth(depth, gbufferProjectionInverse);
    }
    isNativeDepth = false;
    return sampleReflectionTexture(colortex15, uv).a;
}

bool isUnifiedNativeHitValid(vec2 uv) {
    if (isMiniatureSourceHand(uv)) return false;
    return decodeReflectionSourceCoverage(sampleReflectionTexture(colortex5, uv).a) > 0.0;
}

bool sampleUnifiedClearSkyCapture(vec2 uv, out vec4 captured) {
    captured = sampleReflectionTexture(colortex5, uv);
    return captured.a < 0.5
        && sampleReflectionTexture(depthtex1, uv).r == 1.0
        && sampleReflectionTexture(colortex15, uv).a == 0.0;
}

vec3 sampleUnifiedWaterSky(vec3 origin, vec3 direction) {
    vec3 worldDir = normalize(mat3(gbufferModelViewInverse) * direction);
    AtmosphereState air = getAtmosphereSkyState(timeAngle, skyColor, fogColor, rainStrength, rainFactor);
    vec3 sky = evaluateAtmosphereSky(air, max(worldDir.y, 0.0), max(dot(worldDir, getAtmosphereSunDirection(timeAngle)), 0.0));
    vec4 projected = gbufferProjection * vec4(direction, 0.0);
    if (projected.w > 0.0) {
        vec2 uv = projected.xy / projected.w * 0.5 + 0.5;
        if (all(greaterThan(uv, vec2(0.0))) && all(lessThan(uv, vec2(1.0)))) {
            float edgeX = smoothstep(0.0, 0.08, min(uv.x, 1.0 - uv.x));
            float edgeY = smoothstep(0.0, 0.08, uv.y) * smoothstep(0.0, 0.11, 1.0 - uv.y);
            float skyEdge = edgeX * edgeY;
            if (skyEdge > 0.0) {
                vec2 baseUV = getFullResolutionReflectionUV(uv);
                vec4 captured = vec4(0.0);
                bool hasCapture = false;
                if (WATER_WAVE_SIZE > 0.0) {
                    float waveFade = 1.0 - smoothstep(18.0, 96.0, max(-origin.z, 0.0));
                    if (waveFade > 0.001) {
                        vec2 halfTexel = 0.5 / vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
                        vec2 rippleUV = getFullResolutionReflectionUV(
                            clamp(uv + getReflectionWaveOffset(origin) * waveFade,
                                  halfTexel, vec2(1.0) - halfTexel));
                        hasCapture = sampleUnifiedClearSkyCapture(rippleUV, captured);
                    }
                }
                if (!hasCapture) {
                    hasCapture = sampleUnifiedClearSkyCapture(baseUV, captured);
                }
                if (hasCapture) {
                    sky = mix(sky, captured.rgb, skyEdge);
                }
            }
        }
    }
    return sky;
}

vec3 sampleUnifiedWaterHitColor(vec2 hitUV, float hitZ, vec3 origin, float edgeFade) {
    vec2 resolution = vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
    vec2 texel = 1.0 / resolution;
    vec2 halfTexel = 0.5 * texel;
    vec2 sampleUV = hitUV;
    if (WATER_WAVE_SIZE > 0.0) {
        float waveFade = 1.0 - smoothstep(18.0, 96.0, max(-origin.z, 0.0));
        if (waveFade > 0.001) {
            vec2 rippleUV = clamp(hitUV + getReflectionWaveOffset(origin) * waveFade,
                halfTexel, vec2(1.0) - halfTexel);
            vec2 snappedRippleUV = getFullResolutionReflectionUV(rippleUV);
            vec4 rippleBank = sampleUnifiedWaterBank(snappedRippleUV);
            float rippleTol = max(0.75, 0.04 * hitZ);
            if (rippleBank.a > 0.0 && abs(rippleBank.a - hitZ) <= rippleTol) {
                sampleUV = snappedRippleUV;
            }
        }
    }
    vec4 centerBank = sampleUnifiedWaterBank(sampleUV);
    vec3 accum = centerBank.rgb;
    float weightSum = 1.0;
    #if REFLECTION_FILTER > 0
    float radius = mix(2.0, 1.0, edgeFade);
    float depthTol = max(0.85, 0.05 * hitZ);
    // 2 adaptive diagonal taps alternating on a 2x2 checkerboard (halves bank
    // texture reads vs the old 4-tap cross while keeping reflections smooth).
    #ifdef YS_COMPUTE_SHADER
    vec2 filterCoord = vec2(gl_GlobalInvocationID.xy);
    #else
    vec2 filterCoord = gl_FragCoord.xy;
    #endif
    float diag = mod(floor(filterCoord.x + filterCoord.y), 2.0) > 0.5 ? 1.0 : -1.0;
    vec2 diagOffset = vec2(radius, diag * radius) * texel;
    vec2 tapUV0 = getFullResolutionReflectionUV(clamp(sampleUV + diagOffset, halfTexel, vec2(1.0) - halfTexel));
    vec4 tapBank0 = sampleUnifiedWaterBank(tapUV0);
    if (tapBank0.a > 0.0 && abs(tapBank0.a - hitZ) <= depthTol) {
        accum += tapBank0.rgb * 0.55;
        weightSum += 0.55;
    }
    vec2 tapUV1 = getFullResolutionReflectionUV(clamp(sampleUV - diagOffset, halfTexel, vec2(1.0) - halfTexel));
    vec4 tapBank1 = sampleUnifiedWaterBank(tapUV1);
    if (tapBank1.a > 0.0 && abs(tapBank1.a - hitZ) <= depthTol) {
        accum += tapBank1.rgb * 0.55;
        weightSum += 0.55;
    }
    #endif
    vec3 hitColor = accum / weightSum;
    #if defined(OVERWORLD) && ENABLE_GODRAYS > 0
    if (isEyeInWater == 0) {
        hitColor = addAirVolumeLight(hitColor, sampleFastAirVolumeLight(sampleUV));
    }
    #endif
    return hitColor;
}

vec4 sampleUnifiedWater(vec3 origin, vec3 normal) {
    vec3 incident = normalize(origin);
    float cosine = clamp(-dot(incident, normal), 0.0, 1.0);
    if (cosine <= 0.0) return vec4(0.0);
    vec3 direction = reflect(incident, normal);
    // Physical water Schlick Fresnel (F0 = 0.02) shared by geometry hits and sky
    // fallback: clear near water looking down onto seabed/emitters (~2%) while
    // keeping full seamless reflections at grazing angles across RD2/RD16.
    float fresnel = clamp(0.02 + 0.96 * pow(1.0 - cosine, 4.0), 0.0, 0.99);
    vec4 clipOrigin = gbufferProjection * vec4(origin, 1.0);
    vec4 clipDir = gbufferProjection * vec4(direction, 0.0);
    // Smooth uniform initial step without 2x2 Bayer jitter prevents 4px vertical
    // picket-fence banding on 0.5x distant-shore reflections; 20 steps cover ~198m.
    float previous = 0.0, travel = 0.25;
    bool hitFound = false;
    vec2 hitUV = vec2(0.0);
    float hitZ = 0.0;
    int hitStep = 0;
    for (int i = 0; i < 20; ++i) {
        vec4 clip = clipOrigin + clipDir * travel;
        if (clip.w <= 0.0) break;
        vec2 uv = clip.xy / clip.w * 0.5 + 0.5;
        if (any(lessThan(uv, vec2(0.0))) || any(greaterThanEqual(uv, vec2(1.0)))) break;
        vec2 snappedUV = getFullResolutionReflectionUV(uv);
        bool isNative = false;
        float sampleZ = sampleUnifiedWaterDepth(snappedUV, isNative);
        float probeZ = -(origin.z + direction.z * travel);
        float penetration = probeZ - sampleZ;
        if (sampleZ > 0.0 && penetration >= 0.0) {
            float stepLen = travel - previous;
            if (penetration <= min(2.0, 0.15 + stepLen)) {
                if (!isNative || isUnifiedNativeHitValid(snappedUV)) {
                    hitFound = true;
                    hitUV = snappedUV;
                    hitZ = sampleZ;
                    hitStep = i;
                    break;
                }
            } else if (penetration <= max(2.5, 2.0 * stepLen)) {
                if (!isNative || isUnifiedNativeHitValid(snappedUV)) {
                    float lo = previous, hi = travel;
                    vec2 bestUV = snappedUV;
                    float bestZ = sampleZ;
                    float hitPen = penetration;
                    float hitTravel = travel;
                    for (int r = 0; r < 3; ++r) {
                        float mid = 0.5 * (lo + hi);
                        vec4 mc = clipOrigin + clipDir * mid;
                        if (mc.w <= 0.0) break;
                        vec2 muv = mc.xy / mc.w * 0.5 + 0.5;
                        if (any(lessThan(muv, vec2(0.0))) || any(greaterThanEqual(muv, vec2(1.0)))) break;
                        vec2 mSnapped = getFullResolutionReflectionUV(muv);
                        bool mNative = false;
                        float mz = sampleUnifiedWaterDepth(mSnapped, mNative);
                        float mpen = -(origin.z + direction.z * mid) - mz;
                        if (mz > 0.0 && mpen >= 0.0 && (!mNative || isUnifiedNativeHitValid(mSnapped))) {
                            hi = mid;
                            bestUV = mSnapped;
                            bestZ = mz;
                            hitPen = mpen;
                            hitTravel = mid;
                        } else {
                            lo = mid;
                        }
                    }
                    if (bestZ > 0.0 && hitPen >= 0.0 && hitPen <= clamp(1.5 + 0.03 * hitTravel, 1.5, 5.5)) {
                        hitFound = true;
                        hitUV = bestUV;
                        hitZ = bestZ;
                        hitStep = i;
                        break;
                    }
                }
            }
            // Continue marching when penetration is large or hit was hand: the ray
            // may have passed behind a thin foreground occluder and still hit terrain.
        }
        previous = travel;
        travel = travel * 1.30 + 0.32;
    }
    if (hitFound) {
        float edgeFade = clamp(getMiniatureWaterReflectionVignette(hitUV) * getReflectionEdgeFade(hitUV), 0.0, 1.0);
        float traceFade = 1.0 - smoothstep(15.0, 19.0, float(hitStep));
        float hitBlend = edgeFade * traceFade;
        vec3 hitColor = sampleUnifiedWaterHitColor(hitUV, hitZ, origin, edgeFade);
        if (hitBlend < 0.999) {
            vec3 sky = sampleUnifiedWaterSky(origin, direction);
            hitColor = mix(sky, hitColor, hitBlend);
        }
        return vec4(hitColor, fresnel);
    }
    return vec4(sampleUnifiedWaterSky(origin, direction), fresnel);
}

#ifndef YS_COMPUTE_SHADER
vec3 applyUnifiedWater(vec3 color, vec2 uv, float effectBlockMask, inout bool airVolumeResolvedWithWater) {
    uv = getFullResolutionReflectionUV(uv);
    vec4 layer = texture2D(colortex9, uv);
    bool nativeWater = layer.b > 1.0 / 255.0;
    if (nativeWater && isMiniatureSourceHand(uv)) return color;
    vec4 lod = texture2D(colortex14, uv);
    if (!nativeWater && (lod.a <= 0.0 || layer.b < 0.0)) return color;
    vec3 origin, worldNormal;
    float fog;
    float transmission;
    float w0 = 1.0;
    float totalT = 1.0;
    if (nativeWater) {
        transmission = layer.b;
        if (transmission <= 1.0 / 255.0) return color;
        vec3 ray = reconstructViewPosition(uv, 0.5);
        origin = ray * (layer.r / (transmission * -ray.z));
        unpackWaterLayerNormalFog(layer.g / transmission, worldNormal, fog);
    } else {
        vec4 h = dhProjectionInverse * vec4(uv * 2.0 - 1.0, texture2D(dhDepthTex0, uv).r * 2.0 - 1.0, 1.0);
        origin = h.xyz / h.w;
        worldNormal = vec3(0.0, 1.0, 0.0);
        fog = 0.0;
        #ifdef ENABLE_FOG
        fog = getFinalSurfaceFogAmount(origin);
        #endif
        w0 = getWaterOpacity(WATER_MEAN_ALPHA, fog);
        totalT = clamp(lod.a / max(w0, 1e-4), 0.0, 1.0);
        transmission = totalT;
        if (totalT <= 1.0 / 255.0) return color;
    }
    // Native water encodes transmission in layer.b (1.0 when uncovered, < 1.0 behind glass);
    // DH water encodes total foreground transmission in colortex14.a / w0 (1.0 when uncovered).
    bool hasForegroundGlass = transmission < 1.0 - 1.0 / 255.0;
    vec3 foreground = texture2D(colortex8, uv).rgb;
    vec4 frontClouds = getCloudTranslucentLayer(viewToPlayer(origin));
    if (!nativeWater) {
        lod.rgb = mix(lod.rgb, frontClouds.rgb, frontClouds.a);
        if (!hasForegroundGlass) {
            color = mix(color, lod.rgb, w0);
        }
    }
    #if defined(OVERWORLD) && ENABLE_GODRAYS > 0
    if (isEyeInWater == 0 && !hasForegroundGlass && effectBlockMask < 0.5) {
        color = addAirVolumeLight(color, getResolvedVolumeLight(uv));
        airVolumeResolvedWithWater = true;
    }
    #endif
    vec3 viewNormal = normalize(rotateWorldToView(worldNormal));
    vec4 env = vec4(0.0);
    bool usedHalfResWater = false;
    #ifdef YS_HALF_RES_SSR_ACTIVE
    vec3 incident = normalize(origin);
    float cosine = clamp(-dot(incident, viewNormal), 0.0, 1.0);
    if (cosine > 0.0) {
        float fresnel = clamp(0.02 + 0.96 * pow(1.0 - cosine, 4.0), 0.0, 0.99);
        vec2 halfRes = max(floor(vec2(max(viewWidth, 1.0), max(viewHeight, 1.0)) * 0.5), vec2(1.0));
        vec2 halfInv = 1.0 / halfRes;
        vec2 hCoord = uv * halfRes - 0.5;
        vec2 h0 = floor(hCoord);
        vec2 hf = clamp(hCoord - h0, 0.0, 1.0);
        float linearZ = max(-origin.z, 0.0);
        float tol = max(0.85, 0.08 * linearZ);
        vec3 accum = vec3(0.0);
        float wSum = 0.0;
        for (int dy = 0; dy <= 1; ++dy) {
            float wy = dy == 0 ? (1.0 - hf.y) : hf.y;
            for (int dx = 0; dx <= 1; ++dx) {
                float wx = dx == 0 ? (1.0 - hf.x) : hf.x;
                vec2 hq = clamp(h0 + vec2(float(dx), float(dy)), vec2(0.0), halfRes - vec2(1.0));
                vec2 hUV = (hq + 0.5) * halfInv;
                vec4 meta = sampleReflectionTexture(colortex11, hUV);
                if (meta.w > 0.5 && abs(meta.y - 1.0) < 0.25) {
                    float wZ = 1.0 - smoothstep(tol, tol * 2.5, abs(meta.x - linearZ));
                    float w = (wx * wy) * wZ;
                    accum += sampleReflectionTexture(colortex10, hUV).rgb * w;
                    wSum += w;
                }
            }
        }
        if (wSum > 0.001) {
            env = vec4(accum / wSum, fresnel);
            usedHalfResWater = true;
        }
    } else {
        usedHalfResWater = true;
    }
    #endif
    if (!usedHalfResWater) {
        env = sampleUnifiedWater(origin, viewNormal);
    }
    env.rgb = mix(env.rgb, frontClouds.rgb, frontClouds.a);
    float ssrWeight = clamp(env.a * (0.1 * REFLECTIONS) * (1.0 - fog), 0.0, 1.0);
    if (!nativeWater) {
        if (!hasForegroundGlass) {
            return mix(color, env.rgb, ssrWeight);
        }
        bool hasNativeSeabed = sampleReflectionTexture(depthtex1, uv).r < 1.0;
        vec4 dhBank = sampleReflectionTexture(colortex15, uv);
        vec3 seabed = hasNativeSeabed
            ? sampleReflectionTexture(colortex5, uv).rgb
            : mix(dhBank.a > 0.0 ? dhBank.rgb : sampleReflectionTexture(colortex5, uv).rgb,
                  frontClouds.rgb, frontClouds.a);
        vec3 dhResolved = mix(mix(seabed, lod.rgb, w0), env.rgb, ssrWeight);
        return color + totalT * (dhResolved - seabed);
    }
    return mix(color, foreground + transmission * env.rgb, ssrWeight);
}
#endif
#endif
