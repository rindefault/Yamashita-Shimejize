#ifndef YS_CLIMATE_SCENE_GLSL
#define YS_CLIMATE_SCENE_GLSL

#include "/common/volume_scene.glsl"

// Classification only: colortex0 already contains surface fog, reflections and
// air composition here. Never divide that completed colour by glass alpha or
// add the background volume a second time. The caller reads ONE selected RGB
// only after this pair contract and its hand/distance guards have passed.
struct ClimateSceneSample {
    float depth;
    float frontDistance;
    float transmission;
    float skyExposure;
    bool isGlass;
    vec3 foregroundRGB;
    bool hasForeground;
};

ClimateSceneSample getClimateSceneSample(vec2 coord) {
    vec2 resolution = max(vec2(viewWidth, viewHeight), vec2(1.0));
    vec2 pixel = clamp(floor(coord * resolution), vec2(0.0), resolution - 1.0);
    vec2 sourceUV = (pixel + 0.5) / resolution;
    // The shared selector preserves a retained water endpoint before the
    // opaque background. Both selector and metadata use this exact centre.
    vec4 info = texture2D(colortex7, sourceUV);
    VolumeSceneRay ray = getTransparentSceneRay(sourceUV, true, info);
    ClimateSceneSample scene;
    scene.depth = ray.depth;
    scene.frontDistance = ray.frontDistance;
    scene.transmission = ray.transmission;
    scene.skyExposure = 0.0;
    scene.isGlass = hasTranslucentFogMetadata(info);
    scene.foregroundRGB = vec3(0.0);
    scene.hasForeground = false;

    if (isEyeInWater == 0) {
        if (scene.depth >= 1.0) {
            scene.skyExposure = 1.0;
        } else if (scene.isGlass || info.x > 0.99) {
            // z is skylight ONLY on glass/water. Terrain stores a two-sided
            // foliage tag there, not lighting; never illuminate caves from it.
            scene.skyExposure = clamp((info.z * 240.0 - 160.0) / 64.0, 0.0, 1.0);
        }
    }

    if (scene.isGlass) {
        // Opaque/unsupported glass records must not acquire an outdoor source.
        scene.transmission = clamp(info.y, 0.0, 1.0);
        #if REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)
            vec4 layer = texture2D(colortex9, sourceUV);
            // RGB.b retains water T. Without water, native alpha blending
            // accumulates opacity in A from clear=0, so T=1-A. This is more
            // informative than nearest colortex7.y for several panes.
            scene.transmission = layer.b > 0.0
                ? clamp(layer.b, 0.0, 1.0)
                : 1.0 - clamp(layer.a, 0.0, 1.0);
            scene.foregroundRGB = texture2D(colortex8, sourceUV).rgb;
            scene.hasForeground = true;
        #endif
        if (scene.transmission <= 1.0 / 255.0 || scene.frontDistance >= 1e19)
            scene.skyExposure = 0.0;
    }
    return scene;
}

float getClimateScenePairVisibility(ClimateSceneSample center, ClimateSceneSample candidate) {
    // A frame, pane hole, portal or opaque foreground is not another texel of
    // the same window. Rejection returns the original RGB, not an alternate tap.
    if (center.isGlass != candidate.isGlass) return 0.0;
    if (!center.isGlass) return 1.0;
    if (min(center.transmission, candidate.transmission) <= 1.0 / 255.0)
        return 0.0;
    if (max(center.frontDistance, candidate.frontDistance) >= 1e19)
        return 0.0;

    float frontTolerance = max(0.08, min(center.frontDistance, candidate.frontDistance) * 0.03);
    if (abs(center.frontDistance - candidate.frontDistance) > frontTolerance) return 0.0;
    float transmissionTolerance = max(0.015, min(center.transmission, candidate.transmission) * 0.05);
    if (abs(center.transmission - candidate.transmission) > transmissionTolerance) return 0.0;
    if (center.hasForeground != candidate.hasForeground) return 0.0;
    if (center.hasForeground) {
        vec3 foregroundDifference = abs(center.foregroundRGB - candidate.foregroundRGB);
        float difference = max(foregroundDifference.r, max(foregroundDifference.g, foregroundDifference.b));
        vec3 magnitudeRGB = max(abs(center.foregroundRGB), abs(candidate.foregroundRGB));
        float magnitude = max(magnitudeRGB.r, max(magnitudeRGB.g, magnitudeRGB.b));
        if (difference > max(2.0 / 255.0, magnitude * 0.02)) return 0.0;
    }
    // This moves already-composited colours inside a similar foreground layer,
    // not a mathematically separated background. Constant P/T is preserved;
    // strongly varying tint/depth is rejected. REFLECTIONS=0 has only the
    // nearest glass depth/transmission guards, not the P or multi-pane record.
    return 1.0;
}

#endif
