#ifndef YS_SCREEN_SNOW_GLSL
#define YS_SCREEN_SNOW_GLSL

#if ENABLE_SNOWFLAKES > 0 && defined(OVERWORLD) && !(defined(MC_OS_MAC) && defined(DISTANT_HORIZONS))
// The supplied sheet has three 18x18 sprites, including transparent gutters.
// Sample texel centres explicitly: loader filtering must not bleed between
// sprites. Snow is an alpha overlay, never a refracting lens or wet trail.
const vec2 SNOW_SCREEN_ATLAS_SIZE = vec2(54.0, 18.0);
const vec2 SNOW_SCREEN_CELL_SIZE = vec2(192.0, 176.0);
// Match lens rain: one source texel is always an 8x8 screen-pixel block.
// Apparent flake sizes come only from the three drawings in the sprite sheet.
const float SNOW_SCREEN_PIXEL = 8.0;

vec2 getSnowScreenHash(vec2 cell) {
    return fract(sin(vec2(dot(cell, vec2(127.1, 311.7)),
                          dot(cell, vec2(269.5, 183.3)))) * 43758.5453);
}

float getSnowScreenLifetime(float phase) {
    return smoothstep(0.02, 0.12, phase)
         * (1.0 - smoothstep(0.54, 0.96, phase));
}

float getSnowScreenSpriteIndex(float rank) {
    // Keep the atlas drawings untouched; change only their frequency.
    return rank < 0.6 ? 0.0 : (rank < 0.9 ? 1.0 : 2.0);
}

float getSnowScreenLandingChance(vec2 centre) {
    // Evaluate at the flake's landing point, never at the current fragment.
    // A broad, nonzero probability dip leaves the crosshair less cluttered
    // without cutting a hole through sprites or creating an empty circle.
    vec2 fromCentre = (centre - 0.5 * vec2(viewWidth, viewHeight))
                    / max(viewHeight, 1.0);
    float centreChance = mix(0.65, 1.0,
        smoothstep(0.0, 0.1225, dot(fromCentre, fromCentre)));
    float facing = clamp(snowScreenFacing, -1.0, 1.0);
    float lookFactor = 1.0 + 0.25 * smoothstep(0.0, 0.85, facing)
                          - 0.55 * smoothstep(0.0, 0.85, -facing);
    // At level gaze, retain 75% of former candidates outside the centre.
    return 0.75 * lookFactor * centreChance;
}

vec4 getSnowScreenSprite(vec2 local, float sprite, float rotation) {
    if (rotation >= 3.0) local = vec2(local.y, -local.x);
    else if (rotation >= 2.0) local = -local;
    else if (rotation >= 1.0) local = vec2(-local.y, local.x);
    vec2 tilePixel = floor(local + 9.0);
    if (any(lessThan(tilePixel, vec2(0.0))) ||
        any(greaterThanEqual(tilePixel, vec2(18.0)))) return vec4(0.0);
    vec2 atlasPixel = tilePixel + vec2(sprite * 18.0, 0.0);
    return sampleComposite2Texture(snowflakestex,
        (atlasPixel + 0.5) / SNOW_SCREEN_ATLAS_SIZE);
}

vec3 getSnowScreenOverlay(vec3 col, vec2 coord, out float snowCoverage) {
    snowCoverage = 0.0;
    if (isEyeInWater != 0) return col;
    // One smoothed weather/exposure envelope owns every visible contribution.
    // Raw biome/skylight gates here would pop lingering flakes at transitions.
    float amount = clamp((snowScreenAmount - 0.001) / 0.999, 0.0, 1.0);
    if (amount <= 0.0) return col;

    // Use physical pixels, as rain does. Fractional resolution/lifetime scales
    // would squash source texels or discard thin arms on the coarser grid.
    vec2 screenPixel = vec2(coord.x * viewWidth, (1.0 - coord.y) * viewHeight);
    screenPixel = (floor(screenPixel / SNOW_SCREEN_PIXEL) + 0.5)
                * SNOW_SCREEN_PIXEL;
    vec2 baseCell = floor(screenPixel / SNOW_SCREEN_CELL_SIZE);
    vec3 snowLight = mix(vec3(0.17, 0.22, 0.31), vec3(0.86, 0.91, 0.96),
                        sqrt(clamp(timeBrightness, 0.0, 1.0)));

    // One sparse layer, at most nine candidate cells. Reject empty/lifetime/
    // sprite bounds before the sole atlas fetch; no history or blur buffers.
    for (int y = -1; y <= 1; ++y) {
        for (int x = -1; x <= 1; ++x) {
            vec2 cell = baseCell + vec2(float(x), float(y));
            vec2 seed = getSnowScreenHash(cell + vec2(47.0, 113.0));
            if (seed.x < 0.76) continue;
            float clock = frameTimeCounter * mix(0.22, 0.34, seed.y) + seed.x * 19.0;
            float phase = fract(clock);
            float lifetime = getSnowScreenLifetime(phase);
            if (lifetime <= 0.0) continue;

            // Change landing point/design only while alpha is zero at a cycle
            // boundary. Approach from above with a little flutter, then stop:
            // crystals stick briefly and fade in place instead of sliding down.
            // Opacity owns the melt; the sprite must never shrink or stretch.
            vec2 landing = getSnowScreenHash(cell + floor(clock) * vec2(17.0, 29.0));
            // Independent event attributes avoid tying small sprites to the
            // left of each cell or making large sprites more likely to survive.
            vec2 eventSeed = getSnowScreenHash(cell + floor(clock) * vec2(17.0, 29.0)
                                             + vec2(73.0, 151.0));
            float arrival = smoothstep(0.0, 0.32, phase);
            vec2 centre = (cell + mix(vec2(0.12), vec2(0.88), landing))
                        * SNOW_SCREEN_CELL_SIZE;
            float chance = getSnowScreenLandingChance(centre);
            // A continuous acceptance band plus smoothed camera pitch
            // avoids hard on/off switches when looking up or down. It weights
            // the entire flake equally and never changes its clock or size.
            float acceptance = 1.0 - smoothstep(chance - 0.0625, chance + 0.0625, eventSeed.y);
            if (acceptance <= 0.0) continue;
            vec2 approach = vec2((landing.x - 0.5) * 60.0, -56.0);
            approach.x += sin(phase * 18.0 + seed.y * 6.2831853) * 5.0;
            centre += approach * (1.0 - arrival);
            // Snap the origin as well as the sample. Their difference then
            // lands at exact half-texel centres, including quarter-turns.
            centre = floor(centre / SNOW_SCREEN_PIXEL) * SNOW_SCREEN_PIXEL;
            vec4 flake = getSnowScreenSprite((screenPixel - centre) / SNOW_SCREEN_PIXEL,
                getSnowScreenSpriteIndex(eventSeed.x), floor(landing.y * 4.0));
            float opacity = clamp(flake.a * lifetime * amount * SNOWFLAKES_OPACITY * acceptance,
                                  0.0, 1.0);
            col = mix(col, flake.rgb * snowLight, opacity);
            snowCoverage = 1.0 - (1.0 - snowCoverage) * (1.0 - opacity);
        }
    }
    return col;
}
#endif

#endif
