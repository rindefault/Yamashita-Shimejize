#ifndef YS_LENS_FLARE_EFFECT_GLSL
#define YS_LENS_FLARE_EFFECT_GLSL

// ---------------------------------------------------------------------------
// Lens flare — minimalist pixel-art starburst, airy orbs, and thin rings
// along the lens axis. Coordinates snap to a coarse pixel grid so shapes stay
// crisp and lightweight, while fading cleanly to zero before the sun leaves
// the screen so no ghost rings leak onto clouds.
// ---------------------------------------------------------------------------
#if ENABLE_LENS_FLARE > 0 && defined(OVERWORLD)
#include "/common/lens_flare_context.glsl"
#include "/common/atmosphere_time.glsl"

vec3 lensSpectrum(float t) {
    return clamp(vec3(
        0.55 + 0.45 * cos(6.28318 * (t + 0.000)),
        0.55 + 0.45 * cos(6.28318 * (t + 0.333)),
        0.55 + 0.45 * cos(6.28318 * (t + 0.667))
    ), 0.0, 1.0);
}

// Hollow delicate ring. whiteness=0 -> full spectrum; whiteness=1 -> white.
vec3 pixelRing(vec2 lightPos, vec2 bc, float radius, float thickness, float dist, float phase, float whiteness) {
    vec2  lc   = ((bc - 0.5) + lightPos * dist) * vec2(aspectRatio, 1.0);
    float d    = length(lc) / radius;
    float ring = 1.0 - smoothstep(0.0, thickness, abs(d - 1.0));
    if (ring < 0.001) return vec3(0.0);
    float angle = atan(lc.y, lc.x) * 0.15915 + 0.5; // -> 0..1
    vec3  c     = mix(lensSpectrum(angle + phase), vec3(1.0), whiteness);
    return c * ring;
}

// Soft airy single-color blob: bright at centre, fades quickly to transparent.
float pixelBlob(vec2 lightPos, vec2 bc, float size, float dist) {
    vec2  lc = ((bc - 0.5) + lightPos * dist) * vec2(aspectRatio, 1.0);
    float d  = length(lc) / size;
    if (d >= 1.0) return 0.0;
    float inv = 1.0 - d;
    return inv * inv * inv;
}

// Subtle, soft axial hint along the lens axis (kept delicate so it accents the
// axis without sticking out like a harsh white vertical icicle).
vec3 pixelStreak(vec2 lightPos, vec2 bc) {
    vec2  axisDir  = -normalize(lightPos * vec2(aspectRatio, 1.0));
    vec2  lc       = ((bc - 0.5) - lightPos) * vec2(aspectRatio, 1.0);
    float along    = dot(lc, axisDir);
    float perp     = abs(dot(lc, vec2(-axisDir.y, axisDir.x)));
    float sunLen   = length(lightPos * vec2(aspectRatio, 1.0));

    float crossFade = 1.0 - smoothstep(0.002, 0.007, perp);
    float axialFade = smoothstep(0.01, 0.08, along)
                    * (1.0 - smoothstep(0.10, 0.26, along));

    float t = clamp(along / max(sunLen, 0.001), 0.0, 1.0);
    vec3  c = mix(vec3(1.05, 0.98, 0.88), lensSpectrum(t * 0.35 + 0.05), t * 0.35);
    return c * crossFade * axialFade;
}

// Clean 6-ray starburst centred on the sun: warm-white core -> gentle spectrum tips.
vec3 pixelStarburst(vec2 lightPos, vec2 bc, float maxRadius) {
    vec2  lc = ((bc - 0.5) - lightPos) * vec2(aspectRatio, 1.0);
    float r  = length(lc);
    if (r < 0.002 || r > maxRadius) return vec3(0.0);

    float angle    = atan(lc.y, lc.x);
    float rayStep  = 3.14159265 / 6.0;
    float sector   = mod(angle + 3.14159265, rayStep) / rayStep;
    float angDist  = min(sector, 1.0 - sector);

    float spike    = 1.0 - smoothstep(0.0, 0.07, angDist);
    float invRad   = 1.0 - r / maxRadius;
    float radFade  = invRad * invRad;
    float t        = r / maxRadius;
    vec3  c        = mix(vec3(1.0), lensSpectrum(angle * 0.15915 * 0.5 + t * 0.4), t * 0.72);

    return c * spike * radFade;
}

vec3 addLensFlare(vec3 col, vec2 coord) {
    #ifdef YS_LENS_FLARE_VERTEX_CONTEXT
        vec3 context = lensFlareContext;
    #else
        vec3 context = getLensFlareContext();
    #endif
    vec2 lightPos = context.xy;
    float flareFactor = context.z;
    // Fade smoothly to zero before the sun leaves the frame so no ghost rings
    // or blobs leak onto clouds when looking away from the sun.
    float sunEdgeFade = (1.0 - smoothstep(0.42, 0.56, abs(lightPos.x)))
                      * (1.0 - smoothstep(0.42, 0.56, abs(lightPos.y)));
    flareFactor *= sunEdgeFade;
    if (flareFactor < 0.005) return col;

    // Snap to 6-pixel block grid for crisp minimalist pixel-art circles & rays.
    const float BLOCK = 6.0;
    vec2 viewRes = vec2(viewWidth, viewHeight);
    vec2 bc = (floor(coord * viewRes / BLOCK) + 0.5) * BLOCK / viewRes;

    float solarHeight = getAtmosphereSolarHeight(timeAngle);
    float lowSun = 1.0 - smoothstep(0.05, 0.45, max(solarHeight, 0.0));
    vec3 sunTint = mix(vec3(1.00, 0.99, 0.97), vec3(1.00, 0.84, 0.64), lowSun * 0.75);

    vec3 flare = vec3(0.0);

    // ---- 6-point minimalist starburst at the sun ----
    flare += pixelStarburst(lightPos, bc, 0.27) * 0.56;

    // ---- Very delicate axial line (accent, not a harsh white icicle) ----
    flare += pixelStreak(lightPos, bc) * 0.18;

    // ---- 5 airy soft orbs along the optical axis ----
    flare += pixelBlob(lightPos, bc, 0.19, -0.44) * vec3(1.00, 0.96, 0.90) * 0.24;
    flare += pixelBlob(lightPos, bc, 0.15,  0.22) * vec3(0.98, 0.96, 1.00) * 0.22;
    flare += pixelBlob(lightPos, bc, 0.17,  0.48) * vec3(0.95, 0.99, 1.00) * 0.22;
    flare += pixelBlob(lightPos, bc, 0.14,  0.76) * vec3(1.00, 0.97, 0.93) * 0.20;
    flare += pixelBlob(lightPos, bc, 0.11,  1.02) * vec3(0.97, 0.95, 1.00) * 0.16;

    // ---- 7 thin minimalist rings with gentle spectral iridescence (whiteness 0.78..0.86) ----
    flare += pixelRing(lightPos, bc, 0.070, 0.12, -0.58, 0.10, 0.84) * 0.11;
    flare += pixelRing(lightPos, bc, 0.055, 0.13, -0.34, 0.45, 0.82) * 0.09;
    flare += pixelRing(lightPos, bc, 0.032, 0.18,  0.30, 0.62, 0.80) * 0.09;
    flare += pixelRing(lightPos, bc, 0.076, 0.12,  0.49, 0.20, 0.85) * 0.11;
    flare += pixelRing(lightPos, bc, 0.056, 0.13,  0.68, 0.72, 0.78) * 0.10;
    flare += pixelRing(lightPos, bc, 0.034, 0.18,  0.88, 0.92, 0.82) * 0.09;
    flare += pixelRing(lightPos, bc, 0.048, 0.14,  1.10, 0.30, 0.86) * 0.08;

    return col + flare * sunTint * flareFactor * 0.55;
}
#endif

#endif
