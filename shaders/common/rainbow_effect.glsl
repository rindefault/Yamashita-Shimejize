#ifndef YS_RAINBOW_EFFECT_GLSL
#define YS_RAINBOW_EFFECT_GLSL

#if ENABLE_RAINBOW > 0 && defined(OVERWORLD)
#include "/common/atmosphere_time.glsl"

// 7-band atmospheric luminous spectral palette for pixel rainbow
// t: 0 = red (primary outer / secondary inner), 1 = violet (primary inner / secondary outer)
vec3 getRainbowColor(float t) {
    int band = int(clamp(floor(t * 7.0), 0.0, 6.0));
    if (band == 0) return vec3(0.98, 0.30, 0.24); // Coral red
    if (band == 1) return vec3(1.00, 0.56, 0.20); // Warm amber
    if (band == 2) return vec3(0.98, 0.88, 0.34); // Soft gold
    if (band == 3) return vec3(0.32, 0.86, 0.44); // Emerald
    if (band == 4) return vec3(0.24, 0.74, 0.96); // Sky aqua
    if (band == 5) return vec3(0.30, 0.44, 0.98); // Cobalt
    return             vec3(0.64, 0.36, 0.92);    // Soft violet
}

vec3 addRainbow(vec3 col, vec2 coord, vec4 effectData) {
    float dayFade = smoothstep(0.0, 0.18, timeBrightness);
    // Rainbows only form in temperate/humid biomes where rain actually falls
    // (excluded in cold snowy biomes and dry hot desert/savanna/badlands).
    float biomeRainFactor = clamp((1.0 - isCold) * (1.0 - isWarm), 0.0, 1.0);
    float noonVisibility = smoothstep(0.0, 0.06, abs(timeAngle - NOON));
    float rainNow = smoothstep(0.04, 0.18, rainStrength);
    float rainMemory = max(wetness, rainbowWetMemory);
    // Post-rain window: rainbow appears after rain and fades as wetness dries.
    float preRainbowStrength = smoothstep(0.08, 0.28, rainMemory) * (1.0 - rainNow);
    // At exact noon the anti-solar point sits straight down with no side axis.
    if (preRainbowStrength <= 0.0 || dayFade <= 0.0 || biomeRainFactor <= 0.0 || noonVisibility <= 0.0) return col;

    float originalCloudCoverage = sampleComposite2ScreenNearest(colortex3, coord).a;
    float rainbowScale = getSkyBackgroundTransmission(coord, effectData, originalCloudCoverage);
    if (rainbowScale <= 0.0) return col;

    // Reconstruct view direction in world/player space (Y = world up)
    vec2 ndc = coord * 2.0 - 1.0;
    vec4 vDir4 = gbufferProjectionInverse * vec4(ndc, 1.0, 1.0);
    vec3 viewDirWorld = normalize(mat3(gbufferModelViewInverse) * normalize(vDir4.xyz / vDir4.w));

    // Clip below the horizon so the lower half of the circle stays underground
    if (viewDirWorld.y < -0.04) return col;

    // True anti-solar azimuth from the active atmosphere sun direction, with
    // softly clamped depression so mid-afternoon post-rain arcs remain visible
    // above the horizon while always sitting strictly opposite the sun.
    vec3 antiSun = -getAtmosphereSunDirection(timeAngle);
    float antiHorizLen = length(antiSun.xz);
    if (antiHorizLen < 0.001) return col;
    float centerY = clamp(antiSun.y, -0.22, -0.06);
    float horizScale = sqrt(max(1.0 - centerY * centerY, 0.0001));
    vec3 rainbowCenter = normalize(vec3(
        (antiSun.x / antiHorizLen) * horizScale,
        centerY,
        (antiSun.z / antiHorizLen) * horizScale
    ));

    // Arc-local coordinate frame in world space
    vec3 sideAxis  = normalize(cross(vec3(0.0, 1.0, 0.0), rainbowCenter));
    vec3 arcUpAxis = cross(rainbowCenter, sideAxis);

    // Perspective-project view direction onto a plane facing the anti-solar point
    // so pixel cells stay anchored to the sky without swimming during camera turns.
    float fwd = dot(viewDirWorld, rainbowCenter);
    if (fwd < 0.05) return col;
    vec2 arcCoord = vec2(dot(viewDirWorld, sideAxis),
                         dot(viewDirWorld, arcUpAxis)) / fwd;

    // Physical angular layout:
    // Primary rainbow at 42 deg (red outer, violet inner),
    // Alexander's dark band between 45.5 and 49.5 deg,
    // Reversed secondary rainbow at 51 deg (red inner, violet outer).
    const float PRIMARY_CENTER = 42.0;
    const float PRIMARY_HALFW  = 5.2;
    const float PRIMARY_INNER  = PRIMARY_CENTER - PRIMARY_HALFW;
    const float PRIMARY_OUTER  = PRIMARY_CENTER + PRIMARY_HALFW;

    const float SECONDARY_CENTER = 51.2;
    const float SECONDARY_HALFW  = 3.4;
    const float SECONDARY_INNER  = SECONDARY_CENTER - SECONDARY_HALFW;
    const float SECONDARY_OUTER  = SECONDARY_CENTER + SECONDARY_HALFW;

    float viewAngle = degrees(acos(clamp(fwd, -1.0, 1.0)));
    // Early-out outside the entire optical envelope (inner supernumerary to secondary outer).
    if (viewAngle > SECONDARY_OUTER + 2.5) return col;

    // Two crisp world-locked pixel layers preserve pixel-art structure at half
    // the ALU cost of the old 4-layer stack.
    const int LAYERS = 2;
    vec3 rainbow = vec3(0.0);
    float rainbowAnimate = frameTimeCounter * 0.018;
    float breatheA = 0.82 + 0.18 * (0.5 + 0.5 * sin(rainbowAnimate * 1.85));
    float breatheB = 0.92 + 0.08 * sin(rainbowAnimate * 1.03 + 1.4);
    float rainbowBreath = breatheA * breatheB;

    for (int i = 0; i < LAYERS; i++) {
        float f = float(i);
        float layerWeight = (i == 0) ? 0.62 : 0.38;
        float gridScale = (i == 0) ? 18.0 : 24.0;
        float layerPhase = f * 1.57;
        vec2 arcDrift = vec2(
            sin(rainbowAnimate * (0.52 + f * 0.10) + layerPhase),
            cos(rainbowAnimate * (0.44 + f * 0.08) - layerPhase)
        ) * (0.009 + 0.003 * f);
        vec2 arcBlock = floor((arcCoord + arcDrift) * gridScale) / gridScale;

        vec3 blockDir = normalize(arcBlock.x * sideAxis + arcBlock.y * arcUpAxis + rainbowCenter);
        float blockAngle = degrees(acos(clamp(dot(blockDir, rainbowCenter), -1.0, 1.0)));

        float blockHash = fract(sin(dot(arcBlock, vec2(12.9898, 78.233))) * 43758.5453);
        float blockPulse = 0.94 + 0.06 * sin(rainbowAnimate * 0.85 + blockHash * 6.28318530718 + f * 1.6);
        float arcWave = 0.88 + 0.20 * (0.5 + 0.5 * sin(
            rainbowAnimate * (2.3 + f * 0.25) + arcBlock.x * 16.0 + arcBlock.y * 10.0
        ));
        float blockMod = (0.72 + blockHash * 0.28) * blockPulse * arcWave * rainbowBreath;

        // Primary 42-degree arc (outer = red, inner = violet)
        float distPrimary = abs(blockAngle - PRIMARY_CENTER);
        if (distPrimary <= PRIMARY_HALFW) {
            float edgeFade = 1.0 - smoothstep(PRIMARY_HALFW * 0.58, PRIMARY_HALFW, distPrimary);
            float tPrimary = clamp(1.0 - (blockAngle - PRIMARY_INNER) / (PRIMARY_OUTER - PRIMARY_INNER), 0.0, 1.0);
            vec3 bandCol = getRainbowColor(tPrimary);
            rainbow += bandCol * edgeFade * blockMod * layerWeight * 0.62;
        }

        // Secondary 51-degree arc (reversed order: inner = red, outer = violet, ~22% strength)
        float distSecondary = abs(blockAngle - SECONDARY_CENTER);
        if (distSecondary <= SECONDARY_HALFW) {
            float edgeFadeSec = 1.0 - smoothstep(SECONDARY_HALFW * 0.50, SECONDARY_HALFW, distSecondary);
            float tSecondary = clamp((blockAngle - SECONDARY_INNER) / (SECONDARY_OUTER - SECONDARY_INNER), 0.0, 1.0);
            vec3 secCol = getRainbowColor(tSecondary);
            rainbow += secCol * edgeFadeSec * blockMod * layerWeight * 0.18;
        }
    }

    // Soft compression preserves vivid pastel hues without neon clipping
    rainbow = rainbow / (1.0 + rainbow * 0.42);

    float horizonFade = smoothstep(-0.04, 0.14, viewDirWorld.y);
    float rainbowStrength = preRainbowStrength * noonVisibility;
    float envelope = horizonFade * rainbowStrength * biomeRainFactor * dayFade * rainbowScale;

    // Delicate Alexander's dark band (~4.5% sky darkening between 45.5 and 49.5 deg)
    // and subtle brightened sky (supernumerary glow) inside the primary arc.
    float alexanderBand = smoothstep(44.2, 46.2, viewAngle) * (1.0 - smoothstep(48.6, 50.6, viewAngle));
    float innerSkyGlow = (1.0 - smoothstep(PRIMARY_INNER - 4.0, PRIMARY_INNER + 1.0, viewAngle))
                       * smoothstep(14.0, 28.0, viewAngle);
    vec3 baseCol = col * (1.0 - 0.045 * alexanderBand * envelope);
    baseCol += vec3(0.022, 0.026, 0.032) * innerSkyGlow * envelope;

    // Preserve vivid atmospheric rainbow hues on bright blue sky without
    // clipping into white or triggering bloom blowout.
    vec3 rainbowFx = rainbow * envelope * 0.68;
    vec3 skyRoom = clamp(vec3(1.0) - baseCol * 0.62, vec3(0.24), vec3(1.0));
    float rainbowWeight = clamp(max(rainbowFx.r, max(rainbowFx.g, rainbowFx.b)), 0.0, 0.58);
    vec3 tintedBase = mix(baseCol, baseCol * 0.84, rainbowWeight * 0.55);
    return tintedBase + rainbowFx * skyRoom;
}
#endif

#endif
