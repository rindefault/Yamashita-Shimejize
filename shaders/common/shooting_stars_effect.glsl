#ifndef YS_SHOOTING_STARS_EFFECT_GLSL
#define YS_SHOOTING_STARS_EFFECT_GLSL

// ---------------------------------------------------------------------------
// Shooting stars — O(1) analytic segment projection onto a 4px pixel grid
// with two asynchronous streams (regular meteors + rare bright bolides).
// Projects only the head and tail endpoints per active stream instead of a
// multi-step matrix loop, keeping crisp pixel heads, mid-flight cross flashes,
// cooling tails, and trailing ember sparks.
// ---------------------------------------------------------------------------
#if ENABLE_SHOOTING_STARS > 0 && defined(OVERWORLD)
#include "/common/atmosphere_time.glsl"

float getShootingStarVisibility(float cycleAngle, float rainAmount) {
    // timeBrightness is a clipped raw sine: it calls sunrise/sunset "night"
    // while the eased Minecraft sun is still visible. Use the same solar
    // height and night transition as the atmosphere, not the active moon's
    // shadow direction. Rain hides the trail; lingering wet ground does not.
    float solarHeight = getAtmosphereSolarHeight(cycleAngle);
    float nightVisibility = 1.0 - smoothstep(-0.34, -0.06, solarHeight);
    float clearWeather = 1.0 - smoothstep(0.0, 0.10, clamp(rainAmount, 0.0, 1.0));
    return nightVisibility * clearWeather;
}

bool projectSkyDirection(vec3 worldDir, out vec2 uv) {
    vec3 viewDir = normalize(mat3(gbufferModelView) * worldDir);
    if (viewDir.z >= -0.001) return false;

    vec4 clipPos = gbufferProjection * vec4(viewDir * 256.0, 1.0);
    if (clipPos.w <= 0.0) return false;

    uv = clipPos.xy / clipPos.w * 0.5 + 0.5;
    return all(greaterThanEqual(uv, vec2(-0.35))) && all(lessThanEqual(uv, vec2(1.35)));
}

float getMeteorWindow(float cycleTime, float period, float duration, out float localTime) {
    localTime = mod(cycleTime, period);
    if (localTime > duration) return 0.0;
    float fadeIn = smoothstep(0.0, duration * 0.14, localTime);
    float fadeOut = 1.0 - smoothstep(duration * 0.72, duration, localTime);
    return fadeIn * fadeOut;
}

vec3 evalMeteorStream(vec2 blockCoord, vec2 viewRes, float blockSize,
                      float cycleTime, float localTime, float visible,
                      float period, float duration, float seedOffset, float isBolide) {
    float seed = floor(cycleTime / period) + seedOffset;
    float startPhi = fract(sin(seed * 127.1) * 43758.5453) * 6.2831853;
    float startTheta = 0.36 + fract(sin(seed * 311.7) * 43758.5453) * 0.44;
    float travelArc = (fract(sin(seed * 74.3) * 43758.5453) - 0.5) * mix(1.15, 1.50, isBolide);
    float descentSlope = mix(0.28, 0.36, isBolide);
    float phase = clamp(localTime / duration, 0.0, 1.0);

    float trailSpan = mix(0.26, 0.42, isBolide) * smoothstep(0.0, 0.28, phase);
    float tailPhase = max(phase - trailSpan, 0.0);

    float headPhi = startPhi + travelArc * phase;
    float headTheta = startTheta + descentSlope * phase;
    vec3 headDir = normalize(vec3(
        sin(headTheta) * cos(headPhi),
        cos(headTheta),
        sin(headTheta) * sin(headPhi)
    ));

    float tailPhi = startPhi + travelArc * tailPhase;
    float tailTheta = startTheta + descentSlope * tailPhase;
    vec3 tailDir = normalize(vec3(
        sin(tailTheta) * cos(tailPhi),
        cos(tailTheta),
        sin(tailTheta) * sin(tailPhi)
    ));

    if (headDir.y < 0.04 && tailDir.y < 0.04) return vec3(0.0);

    vec2 headUV;
    vec2 tailUV;
    if (!projectSkyDirection(headDir, headUV)) return vec3(0.0);
    if (!projectSkyDirection(tailDir, tailUV)) return vec3(0.0);

    vec2 headBlock = floor(headUV * viewRes / blockSize) + 0.5;
    vec2 tailBlock = floor(tailUV * viewRes / blockSize) + 0.5;

    // Analytic O(1) projection of the current pixel cell onto [headBlock, tailBlock]
    vec2 seg = tailBlock - headBlock;
    float segLen2 = dot(seg, seg);
    float h = 0.0;
    vec2 closest = headBlock;
    if (segLen2 > 0.25) {
        h = clamp(dot(blockCoord - headBlock, seg) / segLen2, 0.0, 1.0);
        closest = headBlock + seg * h;
    }

    vec2 delta = abs(blockCoord - closest);
    float cheb = max(delta.x, delta.y);
    float halfWidth = mix(mix(0.55, 0.72, isBolide), 0.16, smoothstep(0.12, 1.0, h));
    float trailMask = 1.0 - smoothstep(max(halfWidth - 0.16, 0.0), halfWidth + 0.16, cheb);

    // Deterministic pixel sparks and fragmented tail breakup in the cooling wake
    float cellHash = fract(sin(dot(blockCoord + vec2(seed * 7.1, seed * 13.7),
                                   vec2(12.9898, 78.233))) * 43758.5453);
    float breakup = mix(1.0, 0.35 + 0.65 * step(0.32, cellHash), smoothstep(0.62, 0.96, h));
    float sparkBand = smoothstep(0.28, 0.55, h) * (1.0 - smoothstep(0.86, 1.0, h));
    float sparkZone = 1.0 - smoothstep(0.60, mix(1.75, 2.35, isBolide), cheb);
    float sparkMask = step(mix(0.87, 0.80, isBolide), cellHash) * sparkBand * sparkZone
                    * (1.0 - trailMask * 0.70);

    // Crisp pixel head and mid-flight 1-2 block "+" flare cross
    vec2 headDelta = abs(blockCoord - headBlock);
    float headCheb = max(headDelta.x, headDelta.y);
    float headCore = 1.0 - smoothstep(0.45, mix(0.85, 1.05, isBolide), headCheb);
    float flashEnv = pow2(sin(phase * 3.14159265));
    float crossArm = mix(1.5, 2.6, isBolide) * (0.45 + 0.55 * flashEnv);
    float crossH = (1.0 - smoothstep(0.35, 0.65, headDelta.y))
                 * (1.0 - smoothstep(crossArm - 0.30, crossArm + 0.30, headDelta.x));
    float crossV = (1.0 - smoothstep(0.35, 0.65, headDelta.x))
                 * (1.0 - smoothstep(crossArm - 0.30, crossArm + 0.30, headDelta.y));
    float crossMask = max(crossH, crossV) * (0.35 + 0.65 * flashEnv);

    // Physical cooling temperature ramp: blue-white head -> warm gold -> amber ember
    vec3 headTint = mix(vec3(0.92, 0.97, 1.00), vec3(0.82, 0.98, 1.00), isBolide);
    vec3 tailTint = mix(vec3(0.94, 0.96, 1.00), vec3(1.00, 0.88, 0.56), smoothstep(0.05, 0.36, h));
    tailTint = mix(tailTint, vec3(0.96, 0.54, 0.22), smoothstep(0.36, 0.88, h));

    float tailProfile = pow(1.0 - h, 1.35) * breakup;
    vec3 meteor = tailTint * trailMask * tailProfile * mix(0.95, 1.32, isBolide);
    meteor += vec3(1.00, 0.64, 0.26) * sparkMask * mix(0.68, 0.98, isBolide);
    meteor += headTint * (headCore * mix(1.25, 1.70, isBolide) + crossMask * mix(0.68, 1.05, isBolide));
    return meteor * visible;
}

vec3 addShootingStars(vec3 col, vec2 coord, vec4 effectData) {
    float nightStrength = getShootingStarVisibility(timeAngle, rainStrength);
    if (nightStrength <= 0.0) return col;

    // Two asynchronous streams: regular meteors and rare bright bolides.
    // Reject inactive frames before any texture fetches.
    const float REG_PERIOD = 16.5;
    const float REG_DURATION = 0.95;
    const float BOL_PERIOD = 57.0;
    const float BOL_OFFSET = 23.5;
    const float BOL_DURATION = 1.45;

    float regLocal;
    float bolLocal;
    float regVis = getMeteorWindow(frameTimeCounter, REG_PERIOD, REG_DURATION, regLocal);
    float bolVis = getMeteorWindow(frameTimeCounter + BOL_OFFSET, BOL_PERIOD, BOL_DURATION, bolLocal);
    if (regVis < 0.01 && bolVis < 0.01) return col;

    float originalCloudCoverage = sampleComposite2ScreenNearest(colortex3, coord).a;
    float cloudScale = getSkyBackgroundTransmission(coord, effectData, originalCloudCoverage);
    if (cloudScale <= 0.0) return col;

    vec2 viewRes = vec2(viewWidth, viewHeight);
    const float BLOCK = 4.0;
    vec2 blockCoord = floor(coord * viewRes / BLOCK) + 0.5;

    vec3 result = vec3(0.0);
    if (regVis >= 0.01) {
        result += evalMeteorStream(blockCoord, viewRes, BLOCK,
            frameTimeCounter, regLocal, regVis, REG_PERIOD, REG_DURATION, 0.0, 0.0);
    }
    if (bolVis >= 0.01) {
        result += evalMeteorStream(blockCoord, viewRes, BLOCK,
            frameTimeCounter + BOL_OFFSET, bolLocal, bolVis, BOL_PERIOD, BOL_DURATION, 137.0, 1.0);
    }

    result = min(result, vec3(1.65));
    return col + result * nightStrength * cloudScale * 1.12;
}
#endif

#endif
