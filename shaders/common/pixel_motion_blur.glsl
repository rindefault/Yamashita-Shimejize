#ifndef YS_PIXEL_MOTION_BLUR_GLSL
#define YS_PIXEL_MOTION_BLUR_GLSL

#include "/common/pixel_style.glsl"

// Ordered camera shutter over the assembled scene after bloom and DoF.
// Depth reconstructs camera velocity; it is not a bilateral colour barrier.
// No extra pass, and no displaced RGB is fed back to the SSR tracer.
vec3 applyViewportShutter(vec3 color, vec2 uv, float depth,
                       float shutterRank, out float motionDitherWeight) {
    motionDitherWeight = 0.0;
    #if ENABLE_MOTIONBLUR > 0
        if (depth >= 0.56) {
            #ifdef YS_MOTION_CAMERA_MATRICES_AVAILABLE
                // Uniform-only static-camera fast path: when camera pose and projection
                // are unchanged across frames, velocity is identically zero everywhere.
                vec3 camDelta = cameraPosition - previousCameraPosition;
                vec4 mvDiff = abs(gbufferModelView[0] - gbufferPreviousModelView[0])
                            + abs(gbufferModelView[1] - gbufferPreviousModelView[1])
                            + abs(gbufferModelView[2] - gbufferPreviousModelView[2])
                            + abs(gbufferModelView[3] - gbufferPreviousModelView[3]);
                vec4 prDiff = abs(gbufferProjection[0] - gbufferPreviousProjection[0])
                            + abs(gbufferProjection[1] - gbufferPreviousProjection[1])
                            + abs(gbufferProjection[2] - gbufferPreviousProjection[2])
                            + abs(gbufferProjection[3] - gbufferPreviousProjection[3]);
                if (dot(camDelta, camDelta) <= 1e-10 && dot(mvDiff + prDiff, vec4(1.0)) <= 1e-6) {
                    return color;
                }
            #endif
            // Reproject the selected scene depth through the two camera matrices.
            vec4 current = vec4((uv), depth, 1.0) * 2.0 - 1.0;
            vec4 viewPosition = gbufferProjectionInverse * current;
            vec4 playerPosition = gbufferModelViewInverse * viewPosition;
            // Reload/teleport or a singular projection must return the current
            // scene, not produce a NaN shutter coordinate or a black gather.
            if (!(abs(playerPosition.w) > 0.000001)
                    || !all(lessThan(abs(playerPosition), vec4(1e15)))) return color;
            playerPosition /= playerPosition.w;
            playerPosition.xyz += cameraPosition - previousCameraPosition;
            vec4 previous = gbufferPreviousProjection * gbufferPreviousModelView * playerPosition;
            if (previous.w > 0.0001 && all(lessThan(abs(previous), vec4(1e15)))) {
                vec2 velocity = current.xy - previous.xy / previous.w;
                if (!all(lessThan(abs(velocity), vec2(1e10)))) return color;
                velocity = velocity / (1.0 + length(velocity))
                         * (0.016 * MOTION_BLUR_STRENGTH);
                vec2 texel = 1.0 / vec2(viewWidth, viewHeight);
                // Reuse final's viewport rank, never sample another matrix or
                // quantize an intermediate image. Each pixel covers all five
                // strata; their positive weights keep its shutter centroid at
                // zero even away from the midpoint phase.
                float shutterPhase = clamp(shutterRank, 0.0, 1.0);
                float motionPixels = length(velocity / texel) * 8.0;
                if (motionPixels > 0.08) {
                    vec3 blurred = vec3(0.0);
                    float weightSum = 0.0;
                    for (int i = 0; i < 5; i++) {
                        // Across one rank tile the five repeated copies become
                        // 80 ordered positions inside the same [-4, 4] shutter.
                        // Sum(w)=5 and sum(w*time)=0 at every phase, before the
                        // hand rejection removes protected taps.
                        float shutterTime = ((float(i) + shutterPhase) / 5.0 - 0.5) * 8.0;
                        float shutterWeight = 1.0 - 0.5 * (shutterPhase - 0.5) * (float(i) - 2.0);
                        vec2 sampleUV = clamp(uv + velocity * shutterTime,
                                              texel * 0.5, 1.0 - texel * 0.5);
                        // Keep colour and protection on the same texel. A
                        // bilinear RGB footprint could include the hand even
                        // when its centre belongs to the world.
                        sampleUV = (floor(sampleUV / texel) + 0.5) * texel;
                        #ifdef YS_CAMERA_SCENE_GLSL
                            CameraSceneSample tapScene = getCameraSceneSample(sampleUV);
                            if (isCameraSceneProtected(tapScene)) continue;
                        #else
                            if (texture2D(depthtex1, sampleUV).r < 0.56) continue;
                        #endif
                        // Lens motion crosses visible silhouettes, glass and
                        // water edges. These samples already contain their
                        // composited foreground, never hidden background RGB.
                        blurred += texture2D(colortex0, sampleUV).rgb * shutterWeight;
                        weightSum += shutterWeight;
                    }
                    if (weightSum > 0.0001) {
                        vec3 motionColor = blurred / weightSum;
                        float motionMix = smoothstep(0.08, 0.8, motionPixels);
                        // Flat moving colours need no extra display pattern.
                        // Changed edges join the same final effect-mask union
                        // as fog/bloom; there is still only one RGB quantizer.
                        motionDitherWeight = getEffectDitherWeight(abs(motionColor - color), motionMix);
                        color = mix(color, motionColor, motionMix);
                    }
                }
            }
        }
    #endif
    return color;
}

vec3 getPixelMotionBlur(vec3 color, vec2 uv, float depth,
                        float shutterRank, out float motionDitherWeight) {
    #if ENABLE_MOTIONBLUR > 0 && defined(YS_CAMERA_SCENE_GLSL)
        CameraSceneSample scene = getCameraSceneSample(uv);
        depth = isCameraSceneProtected(scene) ? 0.0 : scene.depth;
    #endif
    return applyViewportShutter(color, uv, depth, shutterRank, motionDitherWeight);
}

// Compatibility callers without final's shared viewport rank retain the exact
// midpoint quadrature and do not bake a local screen pattern into scene RGB.
vec3 getPixelMotionBlur(vec3 color, vec2 uv, float depth) {
    float unusedDitherWeight;
    return getPixelMotionBlur(color, uv, depth, 0.5, unusedDitherWeight);
}

// The standalone compatibility pass has no other consumer of this sample.
vec3 getPixelMotionBlur(vec3 color, vec2 uv) {
    #if ENABLE_MOTIONBLUR > 0
        return getPixelMotionBlur(color, uv, texture2D(depthtex1, uv).r);
    #else
        return color;
    #endif
}

#endif
