#ifndef YS_HEAT_HAZE_EFFECT_GLSL
#define YS_HEAT_HAZE_EFFECT_GLSL

// Pixel-local emissive spill. The expensive source search happens once in the
// quarter-resolution deferred cache; this pass only shades a stable 4x4 cell.
#if ENABLE_COLORED_LIGHTING > 0
vec3 addPixelEmissiveLighting(
    vec3 sceneColor,
    vec2 coord,
    float handMask,
    vec4 effectData
) {
    if (!isColoredLightingActive()) return sceneColor;
    if (handMask > 0.5) return sceneColor;

    #ifdef THE_NETHER
    if (effectData.b >= 1.0 || isNetherLavaReceiver(effectData.a)) return sceneColor;
    #endif
    vec4 cached = sampleEmissiveCache(coord);
    float fieldStrength = max(max(cached.r, cached.g), cached.b);
    // A zero RGB field cannot add light, even if the source mask alone
    // passes the influence threshold. Do not fetch depth for a zero product.
    if (fieldStrength <= 0.0) return sceneColor;
    float depth = sampleComposite2Texture(depthtex1, coord).r;
    float receiverTransmission = getOpaqueEffectCacheTransmission(coord, effectData, depth);
    if (receiverTransmission <= 0.0) return sceneColor;
    // RG has already crossed the foreground. Restore the opaque-source mask
    // for self-spill suppression before applying that foreground once below.
    // For ordinary non-emissive glass, RG/T recovers the opaque mask.
    float sourceMask = clamp(effectData.g / receiverTransmission, 0.0, 1.0);
    float receiverMask = 1.0 - smoothstep(0.025, 0.34, sourceMask);
    if (receiverMask <= 0.0) return sceneColor;
    float influence = max(fieldStrength, sourceMask * 0.22);
    if (influence < 0.008) return sceneColor;
    float linearDepth = depth < 0.9999 ? linearizeDepthValue(depth, near, far) : 128.0;
    float nearFadeRaw = 1.0 - smoothstep(10.0, 42.0, linearDepth);
    float nearFade = nearFadeRaw;
    float glowMask = smoothstep(0.012, 0.52, influence) * nearFade;
    if (glowMask < 0.02) return sceneColor;

    // Each quarter-resolution cell was shaded at one opaque receiver. A
    // depth discontinuity can put either surface on the other side of a wall.
    vec2 cacheSize = max(floor(vec2(viewWidth, viewHeight) * 0.25), vec2(1.0));
    vec2 receiverUV = (clamp(floor(coord * cacheSize), vec2(0.0), cacheSize - 1.0) + 0.5) / cacheSize;
    float cacheDepth = sampleComposite2Texture(depthtex1, receiverUV).r;
    if (cacheDepth >= 1.0) return sceneColor;
    float cacheDistance = linearizeDepthValue(cacheDepth, near, far);
    float tolerance = getEmissiveDepthTolerance(linearDepth);
    float receiverVisibility = 1.0 - smoothstep(tolerance, 2.6 * tolerance, abs(cacheDistance - linearDepth));
    if (receiverVisibility <= 0.0) return sceneColor;

    vec3 sourceHue = cached.rgb / max(fieldStrength, 0.001);
    #ifdef THE_NETHER
    // The constant term in the spill otherwise switches on at full strength
    // where the field or the distance fade first crosses the culling threshold.
    float effectStrength = COLORED_LIGHTING_STRENGTH * smoothstep(0.02, 0.08, glowMask);
    #else
    float effectStrength = COLORED_LIGHTING_STRENGTH;
    #endif

    float quantizedField = clamp(fieldStrength, 0.0, 1.0);
    float sceneHeadroom = 1.0 - smoothstep(0.55, 1.25, luma(sceneColor));
    // Local light belongs on receivers around the emitter. The emissive texel
    // already contains its material radiance and feeds bloom separately; even
    // a small second addition here washed tiny torch sprites toward white.
    vec3 spill = sourceHue * quantizedField * (0.055 + glowMask * 0.115)
               * effectStrength * (0.32 + sceneHeadroom * 0.68)
               * receiverMask * receiverTransmission;

    // The source surface is already lit in its gbuffer and is handled by the
    // bloom source pass. Re-adding centerScene here used to multiply the same
    // torch two or three times and was the main cause of washed square cores.
    return sceneColor + spill * receiverVisibility;
}
#endif

// ---------------------------------------------------------------------------
// Heat haze around hot blocks (lava/fire):
// bounded pixel-space refraction with smoothly advected turbulence.
// ---------------------------------------------------------------------------
#if ENABLE_HEAT_HAZE > 0
#include "/common/heat_haze.glsl"
#include "/common/heat_pixel.glsl"
#include "/common/climate_scene.glsl"

vec3 sampleHeatSceneCorner(vec2 pixel, vec3 centerColor,
                          float centerDepth, float centerLinearDepth, float centerField,
                          ClimateSceneSample centerScene, inout vec4 cameraStyle,
                          inout float bloomEmissiveMask, inout vec2 bloomSourceUV) {
    vec2 res = vec2(viewWidth, viewHeight);
    if (any(lessThan(pixel, vec2(0.0))) || any(greaterThanEqual(pixel, res))) return centerColor;
    vec2 suv = (pixel + 0.5) / res;
    ClimateSceneSample sourceScene = getClimateSceneSample(suv);
    float sampleDepth = sourceScene.depth;
    if (sampleDepth < 0.56) return centerColor;
    vec4 sampleMetadata = sampleComposite2ScreenNearest(colortex2, suv);
    if (decodeEffectHandMask(sampleMetadata.a) > 0.0 || sampleMetadata.r > 0.025) return centerColor;
    if (getClimateScenePairVisibility(centerScene, sourceScene) <= 0.0) return centerColor;
    // Local heat bends the underlying image before the receiver's SSR. A
    // water receiver must stay water: its reflection is still composed at the
    // original surface, not at a displaced piece of land or clear sky.
    CameraSceneSample receiverScene = decodeCameraSceneDepth(cameraStyle.ra);
    CameraSceneSample cameraSource = buildCameraSceneSample(suv);
    if (isCameraSceneWater(receiverScene) != isCameraSceneWater(cameraSource))
        return centerColor;

    float sampleLinearDepth = (sampleDepth < 1.0) ? linearizeDepthValue(sampleDepth, near, far) : 0.0;
    float occ = getHeatRefractionVisibility(centerDepth, centerLinearDepth, sampleDepth, sampleLinearDepth);
    if (occ < 1.0 && centerField > 0.0) {
        // A far tree/sky boundary is part of the refracted background, not a
        // reason to pin its contour in place. Permit crossing only while BOTH
        // pixels have source/occlusion-tested hot-air support. An unheated
        // foreground pixel still uses the original conservative depth guard.
        float sampleField = sampleEmissiveCache(suv).a;
        if (sampleField > max(0.002, centerField * 0.15)) occ = 1.0;
    }
    if (occ <= 0.0) return centerColor;
    // Visibility is ordered coverage of a complete source texel, just like
    // the subpixel lens offset. Do not blend two depths then attach one tag.
    if (occ < 1.0 && getHeatPixelRank(gl_FragCoord.yx
            + vec2(37.0, 19.0) * getEffectPixelSize()) >= occ)
        return centerColor;
    vec3 sampleColor = sampleComposite2Texture(colortex0, suv).rgb;
    // Like native refraction, a bent water background keeps the receiver
    // depth for the complete water+SSR layer seen by the camera filters.
    if (!isCameraSceneWater(receiverScene))
        cameraStyle.ra = encodeCameraSceneSample(cameraSource);
    #if defined(THE_NETHER) && defined(ENABLE_FOG)
      cameraStyle.bg = sampleComposite2ScreenNearest(colortex3, suv).rg;
    #else
      cameraStyle.g = sampleComposite2ScreenNearest(colortex3, suv).g;
    #endif
    // The bloom knee must describe the selected RGB, not the unshifted
    // receiver. Reuse its already-read mask; receiver/SSR metadata stays put.
    bloomEmissiveMask = sampleMetadata.g;
    bloomSourceUV = suv;
    return sampleColor;
}

vec3 sampleScenePixel(vec2 uv, vec3 centerColor, float centerDepth,
                     float centerLinearDepth, float centerField,
                     ClimateSceneSample centerScene, inout vec4 cameraStyle,
                     inout float bloomEmissiveMask, inout vec2 bloomSourceUV) {
    vec2 res = vec2(viewWidth, viewHeight);
    vec2 position = uv * res - 0.5;
    vec2 pixel = floor(position);
    vec2 fraction = position - pixel;
    // Select one exact source texel with the shared viewport rank. Its own
    // metadata/depth test stays unchanged; rejection returns the centre and
    // never searches another corner or renormalises across a silhouette.
    return sampleHeatSceneCorner(pixel + getHeatPixelCorner(fraction, gl_FragCoord.xy),
        centerColor, centerDepth, centerLinearDepth, centerField, centerScene, cameraStyle, bloomEmissiveMask, bloomSourceUV);
}

vec3 addHeatHaze(vec3 col, vec2 coord, float handMask,
                 float centerHeatMask, out float styleWeight, inout vec4 cameraStyle,
                 inout float bloomEmissiveMask, inout vec2 bloomSourceUV) {
    styleWeight = 0.0;
    if (handMask > 0.5 || isEyeInWater != 0 || HEAT_HAZE_STRENGTH <= 0.0) return col;
    // Thermal source coverage is not an opacity: keep the actual fire/lava
    // texel fixed, including dim texels below the old .30 full-protection knee.
    if (centerHeatMask > 0.025) return col;

    vec2 res = vec2(viewWidth, viewHeight);
    // Flow and fractional source selection share the reflection/dither grid.
    // The background itself and all protection tests stay full resolution.
    vec2 cellPixel = getEffectPixelCenter(gl_FragCoord.xy, res);
    vec2 cellUV = cellPixel / res;

    // Metadata at coord was fetched by main already. An empty heat field
    // needs only one cache read; no background depth or source lookup.
    float heat = sampleEmissiveCache(cellUV).a;
    if (heat <= 0.0) return col;

    ClimateSceneSample centerScene = getClimateSceneSample(coord);
    float centerDepth = centerScene.depth;
    float centerLinearDepth = (centerDepth < 1.0)
        ? linearizeDepthValue(centerDepth, near, far) : 0.0;
    // Cache alpha contains source/radius/distance/occlusion weights. Use it
    // to bend the ray; blending it over the original image left every vanilla
    // fire/torch/lava contour fixed at default strength (all blends < .5).
    // Do not bypass its occlusion with an unpaired source-cell fallback.
    float maskRaw = clamp(heat, 0.0, 1.0);

    vec2 screenUp = getHeatScreenUp(cellUV, res, gbufferModelView[1].xyz,
        vec2(gbufferProjection[0][0], gbufferProjection[1][1]));
    vec2 flow = getHeatFlow(cellPixel, screenUp, frameTimeCounter);
    vec2 displacementPx = getHeatLensDisplacement(flow, maskRaw, HEAT_HAZE_STRENGTH);
    if (all(equal(displacementPx, vec2(0.0)))) return col;
    vec2 offUV = displacementPx / res;

    // Fractional motion becomes ordered coverage of exact source pixels,
    // not a smooth RGB mixture or an opacity ghost of the unmoved image.
    vec3 deformedPix = sampleScenePixel(
        coord + offUV, col, centerDepth, centerLinearDepth, heat, centerScene, cameraStyle, bloomEmissiveMask, bloomSourceUV);
    vec3 distortion = deformedPix - col;
    styleWeight = getEffectDitherWeight(abs(distortion), 1.0);
    // Refract the base scene BEFORE SSR and linear-volume composition. A
    // delta from the pre-SSR image can go negative after a dark reflection;
    // replacing an already-composed colour would erase its volume lighting.
    // This orders source coordinates only; final remains the sole RGB quantizer.
    return deformedPix;
}
#endif

#endif
