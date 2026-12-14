#ifndef YS_CLIMATE_LENS_GLSL
#define YS_CLIMATE_LENS_GLSL

// Heat is resolved to the scene before final's camera filters; cold tint stays
// in final. Camera provenance follows selected RGB in the existing style buffer;
// hardware depth, reflection sources and temporal history are never rewritten.
float getClimateEdge(vec2 uv, float inner, float outer) {
    return smoothstep(inner, outer, length(uv * 2.0 - 1.0));
}

#if (defined(YS_CLIMATE_HEAT_PASS) || defined(YS_FINAL_OWNS_COMPOSITE4)) && (defined(OVERWORLD) || defined(THE_NETHER)) && ENABLE_BIOME_HEAT > 0
#include "/common/camera_scene.glsl"
#include "/common/heat_pixel.glsl"
#include "/common/climate_scene.glsl"

vec4 sampleClimateTexture(sampler2D tex, vec2 uv) {
    #ifndef YS_GLSL_MODERN
        return texture2D(tex, uv);
    #else
        return texture(tex, uv);
    #endif
}

vec2 getClimateHeatFlow(vec3 worldRay, float time) {
    // The field remains in world-direction space; the caller evaluates it
    // at the shared screen-cell representative, not on a finer per-pixel grid.
    // Cartesian phases avoid an atan seam when looking across north.
    vec3 q = worldRay * 40.0;
    float broad = dot(q.xz, vec2(0.8, 0.6));
    float crossBand = dot(q.xz, vec2(-0.6, 0.8));
    // Layered rising convective plumes: slow vertical columns + faster rising eddies.
    float plume = 0.65 + 0.35 * sin(q.y * 2.8 - time * 0.95 + broad * 0.24
                                    + 0.45 * sin(crossBand * 0.55 - time * 0.38));
    float horizSway = 0.36 * sin(q.y * 3.6 - time * 1.45 + crossBand * 0.95)
                    + 0.14 * sin(q.y * 6.2 - time * 2.15 - broad * 0.70);
    float vertLift  = 0.82 * sin(broad * 1.25 + q.y * 2.4 - time * 1.55)
                    + 0.30 * sin(crossBand * 2.5 - q.y * 1.9 - time * 1.10);
    return vec2(horizSway, vertLift) * plume;
}

vec3 getClimateHeatNeighbour(vec3 original, vec2 uv, ClimateSceneSample center,
                            inout vec4 cameraStyle) {
    // Validate the selected reconstruction texel. The air lens is in front
    // of distant scenery, so distant depth edges and the skyline must move too.
    // Reject nearby geometry/hand, not differences between two far depths.
    vec2 resolution = vec2(viewWidth, viewHeight);
    uv = (floor(uv * resolution) + 0.5) / resolution;
    uv = clamp(uv, 0.5 / resolution, 1.0 - 0.5 / resolution);
    ClimateSceneSample candidate = getClimateSceneSample(uv);
    float sampleDepth = candidate.depth;
    if (sampleDepth < 0.56) return original;
    if (sampleEffectHandMaskNearest(colortex2, uv) > 0.0) return original;
    if (getClimateScenePairVisibility(center, candidate) <= 0.0) return original;
    float visibility = 1.0;
    if (sampleDepth < 1.0) {
        float sampleDistance = linearizeDepthValue(sampleDepth, near, far);
        visibility = smoothstep(4.0, 8.0, sampleDistance);
    }
    if (visibility <= 0.0) return original;
    if (visibility < 1.0
            && getHeatPixelRank(gl_FragCoord.yx
                + vec2(37.0, 19.0) * getEffectPixelSize()) >= visibility)
        return original;
    vec4 sourceStyle = sampleClimateTexture(colortex3, uv);
    // Final surface grading also consumes provenance when both blurs are off.
    cameraStyle.ra = encodeCameraSceneSample(getCameraSceneSample(uv));
    cameraStyle.g = sourceStyle.g;
    return sampleClimateTexture(colortex0, uv).rgb;
}

vec3 sampleClimateHeatScene(vec3 original, vec2 uv, ClimateSceneSample center,
                           inout vec4 cameraStyle) {
    // Ordered selection preserves the four-corner reconstruction footprint
    // without blending their RGB. The mean still follows subpixel movement.
    vec2 resolution = vec2(viewWidth, viewHeight);
    vec2 position = uv * resolution - 0.5;
    vec2 base = floor(position);
    vec2 phase = fract(position);
    vec2 corner = getHeatPixelCorner(phase, gl_FragCoord.xy);
    return getClimateHeatNeighbour(original, (base + corner + 0.5) / resolution,
                                   center, cameraStyle);
}
#endif

vec3 applyClimateHeat(vec3 color, vec2 uv, float depth, float handMask,
                      out float styleWeight, inout vec4 cameraStyle) {
    styleWeight = 0.0;
    #if (defined(YS_CLIMATE_HEAT_PASS) || defined(YS_FINAL_OWNS_COMPOSITE4)) && (defined(OVERWORLD) || defined(THE_NETHER)) && ENABLE_BIOME_HEAT > 0
        #ifdef OVERWORLD
            if (isEyeInWater != 0 || BIOME_HEAT_STRENGTH <= 0.0 || handMask > 0.0
                    || depth < 0.56 || biomeHeatAmount <= 0.001) return color;
        #else
            if (isEyeInWater != 0 || BIOME_HEAT_STRENGTH <= 0.0 || handMask > 0.0
                    || depth < 0.56) return color;
        #endif
        // The foreground pane is not the receiver of a distant air lens.
        // Share the volume endpoint, including retained water behind glass.
        ClimateSceneSample scene = getClimateSceneSample(uv);
        depth = scene.depth;
        vec2 flowUV = getEffectPixelUV(uv, vec2(viewWidth, viewHeight));
        vec3 worldRay = normalize(mat3(gbufferModelViewInverse) * reconstructViewPosition(flowUV, 1.0));
        #ifdef OVERWORLD
            float outdoorExposure = max(clamp(biomeHeatEyeExposure, 0.0, 1.0), scene.skyExposure);
            // Keep shimmer around the world horizon, balanced at 0.72 amplitude
            // (comparable to Nether's 0.62) while keeping high sky and ground underfoot calm.
            float horizonWeight = 1.0 - smoothstep(0.14, 0.50, abs(worldRay.y));
            float distanceWeight = (depth < 1.0)
                ? smoothstep(6.0, 22.0, linearizeDepthValue(depth, near, far))
                : 1.0;
            // Smooth S-curve entry removes abrupt sub-pixel onset and stays
            // clearly visible across desert, savanna and mesa without overpowering.
            float heatEnvelope = smoothstep(0.05, 0.72, clamp(biomeHeatAmount, 0.0, 1.0));
            float amount = horizonWeight * distanceWeight * heatEnvelope * outdoorExposure * 0.72;
        #else
            // Atmospheric Nether heat shimmer visible across typical caverns (10..38 blocks).
            float horizonWeight = 1.0 - smoothstep(0.18, 0.62, abs(worldRay.y));
            float distanceWeight = (depth < 1.0)
                ? smoothstep(10.0, 38.0, linearizeDepthValue(depth, near, far))
                : 1.0;
            float amount = horizonWeight * distanceWeight * 0.62;
        #endif
        if (amount <= 0.001) return color;
        vec2 flow = getClimateHeatFlow(worldRay, frameTimeCounter);
        float flowLift = clamp(0.5 + 0.5 * flow.y, 0.0, 1.0);
        flow /= max(length(flow), 1.0);
        vec2 screenUp = getHeatScreenUp(flowUV, vec2(viewWidth, viewHeight),
            gbufferModelView[1].xyz, vec2(gbufferProjection[0][0], gbufferProjection[1][1]));
        flow = vec2(screenUp.y, -screenUp.x) * flow.x + screenUp * flow.y;
        // Scale displacement with display height so 1440p reads as crisply as 720p/1080p.
        float resScale = clamp(viewHeight / 720.0, 1.0, 2.5);
        vec2 displacement = flow * (10.5 * resScale * clamp(BIOME_HEAT_STRENGTH, 0.0, 1.5) * amount);
        if (dot(displacement, displacement) < 0.000001) return color;
        vec3 result = sampleClimateHeatScene(color, uv + displacement / vec2(viewWidth, viewHeight),
                                            scene, cameraStyle);
        #ifdef OVERWORLD
            // Subtle warm golden-sand horizon mirage sheen over sun-baked ground only.
            if (depth < 1.0) {
                float mirageSheen = amount * clamp(BIOME_HEAT_STRENGTH / 0.25, 0.0, 1.5)
                                  * (0.016 + 0.012 * flowLift)
                                  * (1.0 - smoothstep(0.04, 0.22, abs(worldRay.y)));
                result = mix(result, result * vec3(1.06, 1.02, 0.94) + vec3(0.045, 0.032, 0.012),
                             clamp(mirageSheen, 0.0, 0.04));
            }
        #endif
        styleWeight = getEffectDitherWeight(abs(result - color), 0.25);
        return result;
    #else
        return color;
    #endif
}

#ifndef YS_CLIMATE_HEAT_PASS
vec3 applyColdVignette(vec3 color, vec2 uv, float handMask, out float styleWeight) {
    styleWeight = 0.0;
    #if defined(OVERWORLD) && ENABLE_COLD_VIGNETTE > 0
        if (isEyeInWater != 0 || COLD_VIGNETTE_STRENGTH <= 0.0 || handMask > 0.0) return color;
        float amount = getClimateEdge(uv, 0.72, 1.30)
                     * clamp(coldVignetteAmount, 0.0, 1.0)
                     * clamp(COLD_VIGNETTE_STRENGTH, 0.0, 1.5);
        // Cool tint, not an emissive white veil or opaque frost. At default
        // even the corners lose only 4% red; black stays black, blue is unchanged.
        vec3 result = color * (vec3(1.0) - vec3(0.040, 0.017, 0.0) * amount);
        styleWeight = getEffectDitherWeight(abs(result - color), 0.15);
        return result;
    #else
        return color;
    #endif
}
#endif

#endif
