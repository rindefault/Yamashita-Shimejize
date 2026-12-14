#ifndef YS_PIXEL_DOF_GLSL
#define YS_PIXEL_DOF_GLSL

// Camera filtering and its depth/material sampling helpers. The caller owns
// scene uniforms and applies grading only after these HDR-space filters.
vec4 sampleFinalTexture(sampler2D tex, vec2 uv) {
#ifndef YS_GLSL_MODERN
	return texture2D(tex, uv);
#else
	return texture(tex, uv);
#endif
}

vec4 sampleFinalScreenNearest(sampler2D tex, vec2 uv) {
	vec2 texSize = vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
	vec2 clampedUV = clamp(uv, vec2(0.0), vec2(1.0) - 0.5 / texSize);
	vec2 snappedUV = (floor(clampedUV * texSize) + 0.5) / texSize;
	return sampleFinalTexture(tex, snappedUV);
}

vec4 sampleFinalEffectDataNearest(vec2 uv) {
	return sampleFinalScreenNearest(colortex2, uv);
}

vec2 getSkyFeatureOffset(int index) {
	if (index == 0) return vec2(6.0, 0.0);
	if (index == 1) return vec2(-6.0, 0.0);
	if (index == 2) return vec2(0.0, 6.0);
	if (index == 3) return vec2(0.0, -6.0);
	if (index == 4) return vec2(4.0, 4.0);
	if (index == 5) return vec2(-4.0, 4.0);
	if (index == 6) return vec2(4.0, -4.0);
	return vec2(-4.0, -4.0);
}

vec2 getDofTapOffset(int index) {
	if (index == 0) return vec2(0.55, 0.0);
	if (index == 1) return vec2(-0.55, 0.0);
	if (index == 2) return vec2(0.0, 0.55);
	if (index == 3) return vec2(0.0, -0.55);
	if (index == 4) return vec2(0.55, 0.55);
	if (index == 5) return vec2(-0.55, 0.55);
	if (index == 6) return vec2(0.55, -0.55);
	if (index == 7) return vec2(-0.55, -0.55);
	if (index == 8) return vec2(1.05, 0.0);
	if (index == 9) return vec2(-1.05, 0.0);
	if (index == 10) return vec2(0.0, 1.05);
	return vec2(0.0, -1.05);
}

float getDofTapWeight(int index) {
	if (index < 4) return 0.11;
	if (index < 8) return 0.075;
	return 0.045;
}

vec2 getSkyDofTapOffset(int index) {
	if (index == 0) return vec2(1.0, 0.0);
	if (index == 1) return vec2(-1.0, 0.0);
	if (index == 2) return vec2(0.0, 1.0);
	if (index == 3) return vec2(0.0, -1.0);
	if (index == 4) return vec2(1.0, 1.0);
	if (index == 5) return vec2(-1.0, 1.0);
	if (index == 6) return vec2(1.0, -1.0);
	return vec2(-1.0, -1.0);
}

float getHandMask(vec2 uv) {
	return getDepthHandMask(depthtex1, uv);
}





float getColorSaturation(vec3 color) {
	float maxC = max(max(color.r, color.g), color.b);
	float minC = min(min(color.r, color.g), color.b);
	return (maxC - minC) / max(maxC, 0.0001);
}

float getCloudCoverageMask(vec2 uv) {
	#if defined(THE_NETHER) && defined(ENABLE_FOG)
	return 0.0;
	#else
	return clamp(sampleFinalTexture(colortex3, uv).g, 0.0, 1.0);
	#endif
}

float getCloudPresenceFromCoverage(float cloudCoverage) {
	return step(0.001, cloudCoverage);
}

float getCloudAlphaFromCoverage(float cloudCoverage) {
	return smoothstep(0.01, 0.10, cloudCoverage);
}

float getSkyColorFeature(vec3 color) {
	float sat = getColorSaturation(color);
	float lum = luma(color);
	return smoothstep(0.18, 0.34, sat)
		* smoothstep(0.05, 0.16, lum)
		* (1.0 - smoothstep(0.48, 0.68, lum));
}

float getSkyFeatureMask(vec2 uv, vec3 centerColor, float cloudCoverage) {
	float cloudFeature = max(getCloudAlphaFromCoverage(cloudCoverage),
	                         getCloudPresenceFromCoverage(cloudCoverage) * 0.72);
	float colorFeature = getSkyColorFeature(centerColor);
	if (cloudFeature > 0.96) return 1.0;
	if (colorFeature <= 0.0) return cloudFeature;

	vec2 pixel = 1.0 / vec2(viewWidth, viewHeight);

	float detail = 0.0;
	float coloredNeighbors = 0.0;
	float neighborLum = 0.0;
	float weightSum = 0.0;
	CameraSceneSample centerScene = getCameraSceneSample(uv);

	for (int i = 0; i < 8; i++) {
		vec2 sampleUV = clamp(uv + getSkyFeatureOffset(i) * pixel, vec2(0.0), vec2(1.0));
		sampleUV = getCameraSceneUV(sampleUV);
		CameraSceneSample tapScene = getCameraSceneSample(sampleUV);
		if (!isCameraSceneSky(tapScene)) continue;
		if (getCameraScenePairVisibility(uv, centerScene, sampleUV, tapScene) <= 0.0) continue;

		vec3 sampleColor = sampleFinalTexture(colortex0, sampleUV).rgb;
		detail += length(sampleColor - centerColor);
		coloredNeighbors += getSkyColorFeature(sampleColor);
		neighborLum += luma(sampleColor);
		weightSum += 1.0;
	}

	if (weightSum <= 0.0) return cloudFeature;

	detail /= weightSum;
	coloredNeighbors /= weightSum;
	neighborLum /= weightSum;

	float centerLum = luma(centerColor);
	float isolatedHighlight = smoothstep(0.10, 0.24, centerLum - neighborLum)
		* smoothstep(0.18, 0.42, centerLum)
		* (1.0 - smoothstep(0.02, 0.16, cloudFeature));
	if (isolatedHighlight > 0.0) return cloudFeature;

	float detailFeature = smoothstep(0.025, 0.12, detail);
	float broadColorFeature = colorFeature
		* detailFeature
		* smoothstep(0.10, 0.32, coloredNeighbors);

	return clamp(max(cloudFeature, broadColorFeature), 0.0, 1.0);
}

vec2 snapDofUV(vec2 uv, float pixelSize) {
	vec2 res = vec2(viewWidth, viewHeight);
	vec2 cell = floor(clamp(uv, vec2(0.0), vec2(1.0)) * res / pixelSize);
	// The artistic cell centre can lie on a physical texel boundary. Anchor
	// it to one raster pixel so nearest depth and filtered RGB cannot disagree
	// about whether this is a leaf or sky. Clamp incomplete right/top cells.
	vec2 rasterPixel = clamp(floor(cell * pixelSize + pixelSize * 0.5),
	                         vec2(0.0), res - 1.0);
	return (rasterPixel + 0.5) / res;
}

#include "/common/dof_focus.glsl"

// Each prefix is symmetric: cardinal taps, diagonals, then outer cardinals.
// Accumulated weights are normalized below, including depth-rejected taps.
#if EFFECTS_QUALITY == 1
const int DOF_TAP_COUNT = 4;
#elif EFFECTS_QUALITY == 2
const int DOF_TAP_COUNT = 8;
#else
const int DOF_TAP_COUNT = 12;
#endif

float getDofAmount() {
	return clamp(DOF_STRENGTH, 0.0, 1.0);
}

float getDofMacroFactor() {
	float dofAmount = getDofAmount();
	return dofAmount * dofAmount * (3.0 - 2.0 * dofAmount);
}

float getSingleFocusDofStrength(float depth, float focusDepth) {
	float dofAmount = getDofAmount();
	float depthDiff = abs(depth - focusDepth);
	float cocScale = mix(8.0, 34.0, dofAmount);
	float cocBias = mix(0.0006, 0.0001, dofAmount);
	float cocCurve = mix(0.12, 0.06, dofAmount);
	float coc = max(depthDiff * cocScale - cocBias, 0.0);
	coc = coc / sqrt(coc * coc + cocCurve);
	coc *= mix(0.42, 1.18, dofAmount);
	return clamp(pow(coc, mix(1.20, 0.90, dofAmount)), 0.0, 1.0);
}

vec4 sampleDofTap(vec2 snappedUV, vec2 centerUV, CameraSceneSample centerScene,
	               float centerLinearDepth,
	               float depthTolerance, float skyWeight) {
	CameraSceneSample tapScene = getCameraSceneSample(snappedUV);
	if (getCameraScenePairVisibility(centerUV, centerScene, snappedUV, tapScene) <= 0.0)
		return vec4(0.0);
	if (isCameraSceneSky(tapScene)) {
		if (skyWeight <= 0.0) return vec4(0.0);
		return vec4(sampleFinalTexture(colortex0, snappedUV).rgb, skyWeight);
	}

	float tapLinearDepth = tapScene.viewDepth;
	float depthWeight = 1.0 - smoothstep(depthTolerance, depthTolerance * 2.5, abs(tapLinearDepth - centerLinearDepth));
	if (depthWeight <= 0.0) return vec4(0.0);

	return vec4(sampleFinalTexture(colortex0, snappedUV).rgb, depthWeight);
}

#if EFFECTS_QUALITY == 2
#include "/common/dof_footprint.glsl"
#include "/common/dof_rectangle.glsl"
#endif

vec4 sampleSkyDofTap(vec2 snappedUV, vec2 centerUV, CameraSceneSample centerScene,
	                  vec3 centerColor) {
	CameraSceneSample tapScene = getCameraSceneSample(snappedUV);
	if (getCameraScenePairVisibility(centerUV, centerScene, snappedUV, tapScene) <= 0.0)
		return vec4(0.0);
	if (!isCameraSceneSky(tapScene)) return vec4(0.0);
	float cloudCoverage = getCloudCoverageMask(snappedUV);

	vec3 sampleColor = sampleFinalTexture(colortex0, snappedUV).rgb;
	float cloudWeight = max(getCloudAlphaFromCoverage(cloudCoverage),
	                        getCloudPresenceFromCoverage(cloudCoverage) * 0.72);
	float featureWeight = max(cloudWeight, getSkyColorFeature(sampleColor) * 0.85);
	float similarity = 1.0 - smoothstep(0.10, 0.55, length(sampleColor - centerColor));
	float tapWeight = mix(0.28, 1.0, max(featureWeight, similarity * 0.45));
	return vec4(sampleColor, tapWeight);
}


vec3 applySkyFeatureDof(vec3 currentColor, vec2 uv, float focusDepth,
	                     float skyMask, float cloudCoverage, CameraSceneSample centerScene) {
	if (skyMask < 0.5) return currentColor;

	float dofAmount = getDofAmount();
	float baseStrength = getSingleFocusDofStrength(0.99995, focusDepth);
	// The feature multiplier is at most one. In-focus sky can therefore be
	// rejected without probing eight neighbours for clouds or aurora detail.
	if (baseStrength * mix(0.55, 1.22, dofAmount) < 0.025) return currentColor;
	float featureMask = getSkyFeatureMask(uv, currentColor, cloudCoverage);
	float layerStrength = mix(0.82, 1.0, featureMask);
	float strength = baseStrength * layerStrength;
	strength *= mix(0.55, 1.22, dofAmount);
	if (strength < 0.025) return currentColor;

	// The sample footprint supplies pixel structure. Dithering the blend
	// itself imprints a second checkerboard on the final sky palette.
	float skyMix = clamp(strength * mix(0.34, 0.84, dofAmount), 0.0, mix(0.32, 0.80, dofAmount));
	if (skyMix <= 0.0) return currentColor;

	float macro = getDofMacroFactor();
	vec2 pixel = 1.0 / vec2(viewWidth, viewHeight);
	float pixelSize = 4.0;
	float radiusPx = mix(1.0, mix(5.0, 10.0, macro), pow(strength, mix(1.04, 0.78, macro)));

	vec3 blur = currentColor * mix(0.30, 0.16, macro);
	float weightSum = mix(0.30, 0.16, macro);

	vec4 tap = vec4(0.0);
	vec2 previousTapUV = vec2(-1.0);
	for (int i = 0; i < 8; i++) {
		vec2 offset = getSkyDofTapOffset(i);
		vec2 sampleUV = uv + vec2(pixel.x * radiusPx * offset.x,
		                              pixel.y * radiusPx * offset.y);
		vec2 snappedUV = snapDofUV(sampleUV, pixelSize);
		// Several DoF taps can map to the same artistic cell. Reuse
		// only an EXACT coordinate match, retaining every original weight and
		// the original accumulation order. No approximation or wider filter.
		if (any(notEqual(snappedUV, previousTapUV))) {
			tap = sampleSkyDofTap(snappedUV, uv, centerScene, currentColor);
			previousTapUV = snappedUV;
		}
		float tapWeight = (i < 4 ? 0.13 : 0.06) * tap.a;
		blur += tap.rgb * tapWeight;
		weightSum += tapWeight;
	}

	if (weightSum <= 0.32) return currentColor;
	blur /= weightSum;

	return mix(currentColor, blur, skyMix);
}

vec3 applyWorldDof(vec3 currentColor, vec2 uv, float depth, float focusDepth, float waterSurfaceMask, float waterReflectionMask, CameraSceneSample centerScene) {
	float strength = getSingleFocusDofStrength(depth, focusDepth);
	float dofAmount = getDofAmount();
	if (waterSurfaceMask > 0.5) {
		float reflectiveMask = waterSurfaceMask * smoothstep(0.03, 0.20, waterReflectionMask);
		float waterBlurFloor = mix(0.0, mix(0.08, 0.18, dofAmount), reflectiveMask);
		strength = max(strength, waterBlurFloor);
		strength = mix(strength, pow(clamp(strength, 0.0, 1.0), 0.74), reflectiveMask * 0.9);
	}
	if (strength < 0.005) return currentColor;

	float dofMix = smoothstep(0.005, 0.92, strength);
	float waterDampen = mix(1.0, 0.90, waterSurfaceMask * smoothstep(0.05, 0.90, strength));
	waterDampen = mix(waterDampen, waterDampen * 0.72, smoothstep(0.03, 0.20, waterReflectionMask) * waterSurfaceMask);
	float dofMixScale = mix(0.32, 0.96, dofAmount) * waterDampen;
	float dofMixMax = mix(0.36, 0.94, dofAmount) * waterDampen;
	float blurMix = clamp(dofMix * dofMixScale, 0.0, dofMixMax);
	if (blurMix <= 0.0) return currentColor;

	float macro = getDofMacroFactor();
	vec2 pixel = 1.0 / vec2(viewWidth, viewHeight);
	float pixelSize = 4.0;
	float radiusMin = mix(0.8, 1.8, macro);
	float radiusMax = mix(5.5, 18.0, macro);
	float radiusPx = mix(radiusMin, radiusMax, pow(strength, mix(1.02, 0.70, macro)));
	float linearDepth = centerScene.viewDepth;
	float depthTolerance = mix(3.2, 20.0, strength)
	                     * mix(1.0, 1.85, smoothstep(10.0, 96.0, linearDepth));
	float skyWeight = smoothstep(0.24, 0.86, strength) * 0.40;

	vec3 blur = currentColor * mix(0.24, 0.06, macro);
	float weightSum = mix(0.24, 0.06, macro);

	#if EFFECTS_QUALITY == 2
		// Each component retains the original (pixel * radius) * offset
		// operation order. Snap the three axis positions once, not eight times.
		vec2 zeroUV = snapDofUV(uv + vec2(pixel.x * radiusPx * 0.0,
		                                  pixel.y * radiusPx * 0.0), pixelSize);
		vec2 positiveUV = snapDofUV(uv + vec2(pixel.x * radiusPx * 0.55,
		                                      pixel.y * radiusPx * 0.55), pixelSize);
		vec2 negativeUV = snapDofUV(uv + vec2(pixel.x * radiusPx * -0.55,
		                                      pixel.y * radiusPx * -0.55), pixelSize);
		bool column = positiveUV.x == zeroUV.x && negativeUV.x == zeroUV.x;
		bool row = positiveUV.y == zeroUV.y && negativeUV.y == zeroUV.y;
		if (column || row) {
			accumulateCollapsedWorldDof(blur, weightSum, uv, centerScene, linearDepth,
				depthTolerance, skyWeight, zeroUV, positiveUV, negativeUV, column);
		} else if ((positiveUV.x == zeroUV.x || negativeUV.x == zeroUV.x)
		        && (positiveUV.y == zeroUV.y || negativeUV.y == zeroUV.y)) {
			// Neither axis is a line (handled above); both contain exactly
			// two source coordinates. Factor the same eight-term kernel.
			vec2 alternateUV = vec2(positiveUV.x != zeroUV.x ? positiveUV.x : negativeUV.x,
			                            positiveUV.y != zeroUV.y ? positiveUV.y : negativeUV.y);
			accumulateRectangleWorldDof(blur, weightSum, uv, centerScene, linearDepth,
				depthTolerance, skyWeight, zeroUV, positiveUV, alternateUV);
		} else
	#endif
	{
	vec4 tap = vec4(0.0);
	vec2 previousTapUV = vec2(-1.0);
	for (int i = 0; i < DOF_TAP_COUNT; i++) {
		#if EFFECTS_QUALITY == 2
			vec2 snappedUV = getDofInnerTapUV(i, zeroUV, positiveUV, negativeUV);
		#else
		vec2 tapOffset = getDofTapOffset(i);
		vec2 sampleUV = uv + vec2(pixel.x * radiusPx * tapOffset.x,
		                          pixel.y * radiusPx * tapOffset.y);
		vec2 snappedUV = snapDofUV(sampleUV, pixelSize);
		#endif
		if (any(notEqual(snappedUV, previousTapUV))) {
			tap = sampleDofTap(snappedUV, uv, centerScene, linearDepth, depthTolerance, skyWeight);
			previousTapUV = snappedUV;
		}
		float tapWeight = getDofTapWeight(i) * tap.a;
		blur += tap.rgb * tapWeight;
		weightSum += tapWeight;
	}
	}

	if (weightSum <= 0.10) return currentColor;
	blur /= weightSum;

	if (waterSurfaceMask > 0.5) {
		float currentLuma = max(luma(currentColor), 0.0001);
		float blurLuma = max(luma(blur), 0.0001);
		vec3 lumaMatchedBlur = blur * (currentLuma / blurLuma);
		float preserveMix = waterSurfaceMask * smoothstep(0.05, 0.85, strength) * mix(0.94, 0.99, smoothstep(0.03, 0.20, waterReflectionMask));
		blur = mix(blur, lumaMatchedBlur, preserveMix);
	}


	return mix(currentColor, blur, blurMix);
}

vec3 applyPixelDof(vec3 currentColor, vec2 uv, float depth, float effectBlockMask, float waterSurfaceMask, float waterReflectionMask) {
	#if ENABLE_PIXEL_DOF == 0
		return currentColor;
	#else
		if (effectBlockMask > 0.5) return currentColor;
		CameraSceneSample centerScene = getCameraSceneSample(uv);
		if (isCameraSceneProtected(centerScene)) return currentColor;
		depth = centerScene.depth;
		float dofAmount = getDofAmount();
		if (dofAmount <= 0.001) return currentColor;
		float focusDepth = getDofFocusDepth();
		float cloudCoverage = getCloudCoverageMask(uv);
		float skyMask = isCameraSceneSky(centerScene) ? 1.0 : 0.0;

		if (skyMask > 0.001) {
			// A single-layer gather has no foreground coverage buffer. Copying
			// dark foreground point samples into sky made detached black flecks
			// at foliage edges. Filter only samples from this visibility layer.
			return applySkyFeatureDof(currentColor, uv, focusDepth, skyMask, cloudCoverage, centerScene);
		}

		return applyWorldDof(currentColor, uv, depth, focusDepth, waterSurfaceMask, waterReflectionMask, centerScene);
	#endif
}

#endif
