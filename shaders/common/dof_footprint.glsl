#ifndef YS_DOF_FOOTPRINT_GLSL
#define YS_DOF_FOOTPRINT_GLSL

// Medium's cardinal/diagonal taps are Cartesian combinations of these three
// already-snapped axis positions. This is not a UV cache or a smaller kernel.
vec2 getDofInnerTapUV(int index, vec2 zeroUV, vec2 positiveUV, vec2 negativeUV) {
	if (index == 0) return vec2(positiveUV.x, zeroUV.y);
	if (index == 1) return vec2(negativeUV.x, zeroUV.y);
	if (index == 2) return vec2(zeroUV.x, positiveUV.y);
	if (index == 3) return vec2(zeroUV.x, negativeUV.y);
	if (index == 4) return positiveUV;
	if (index == 5) return vec2(negativeUV.x, positiveUV.y);
	if (index == 6) return vec2(positiveUV.x, negativeUV.y);
	return negativeUV;
}

void accumulateDofFootprintTap(inout vec3 blur, inout float weightSum,
	                           vec4 tap, float kernelWeight) {
	float tapWeight = kernelWeight * tap.a;
	blur += tap.rgb * tapWeight;
	weightSum += tapWeight;
}

// Called only when one snapped axis is identical at -r, 0, +r. Keep the
// original first-query order AND all eight multiply/add operations. Rejected
// taps are reusable results too. At most three named results, no FIFO/search.
void accumulateCollapsedWorldDof(inout vec3 blur, inout float weightSum,
	vec2 uv, CameraSceneSample centerScene, float linearDepth,
	float depthTolerance, float skyWeight, vec2 zeroUV,
	vec2 positiveUV, vec2 negativeUV, bool column) {
	if (column) {
		vec4 zeroTap = sampleDofTap(zeroUV, uv, centerScene, linearDepth, depthTolerance, skyWeight);
		accumulateDofFootprintTap(blur, weightSum, zeroTap, getDofTapWeight(0));
		accumulateDofFootprintTap(blur, weightSum, zeroTap, getDofTapWeight(1));
		vec4 positiveTap = zeroTap;
		if (any(notEqual(positiveUV, zeroUV)))
			positiveTap = sampleDofTap(positiveUV, uv, centerScene, linearDepth, depthTolerance, skyWeight);
		accumulateDofFootprintTap(blur, weightSum, positiveTap, getDofTapWeight(2));
		vec4 negativeTap = zeroTap;
		if (all(equal(negativeUV, positiveUV))) negativeTap = positiveTap;
		else if (any(notEqual(negativeUV, zeroUV)))
			negativeTap = sampleDofTap(negativeUV, uv, centerScene, linearDepth, depthTolerance, skyWeight);
		accumulateDofFootprintTap(blur, weightSum, negativeTap, getDofTapWeight(3));
		accumulateDofFootprintTap(blur, weightSum, positiveTap, getDofTapWeight(4));
		accumulateDofFootprintTap(blur, weightSum, positiveTap, getDofTapWeight(5));
		accumulateDofFootprintTap(blur, weightSum, negativeTap, getDofTapWeight(6));
		accumulateDofFootprintTap(blur, weightSum, negativeTap, getDofTapWeight(7));
	} else {
		vec4 positiveTap = sampleDofTap(positiveUV, uv, centerScene, linearDepth, depthTolerance, skyWeight);
		accumulateDofFootprintTap(blur, weightSum, positiveTap, getDofTapWeight(0));
		vec4 negativeTap = positiveTap;
		if (any(notEqual(negativeUV, positiveUV)))
			negativeTap = sampleDofTap(negativeUV, uv, centerScene, linearDepth, depthTolerance, skyWeight);
		accumulateDofFootprintTap(blur, weightSum, negativeTap, getDofTapWeight(1));
		vec4 zeroTap = positiveTap;
		if (all(equal(zeroUV, negativeUV))) zeroTap = negativeTap;
		else if (any(notEqual(zeroUV, positiveUV)))
			zeroTap = sampleDofTap(zeroUV, uv, centerScene, linearDepth, depthTolerance, skyWeight);
		accumulateDofFootprintTap(blur, weightSum, zeroTap, getDofTapWeight(2));
		accumulateDofFootprintTap(blur, weightSum, zeroTap, getDofTapWeight(3));
		accumulateDofFootprintTap(blur, weightSum, positiveTap, getDofTapWeight(4));
		accumulateDofFootprintTap(blur, weightSum, negativeTap, getDofTapWeight(5));
		accumulateDofFootprintTap(blur, weightSum, positiveTap, getDofTapWeight(6));
		accumulateDofFootprintTap(blur, weightSum, negativeTap, getDofTapWeight(7));
	}
}

#endif
