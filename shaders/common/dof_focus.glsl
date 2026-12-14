#ifndef YS_DOF_FOCUS_GLSL
#define YS_DOF_FOCUS_GLSL

#if defined(IS_IRIS) && defined(YS_DOF_FOCUS_FLAT_EXT) && ENABLE_PIXEL_DOF > 0
#define YS_DOF_FOCUS_ACTIVE
flat varying float ysDofFocusDepth;
#endif

float getDofFocusDepth() {
#if defined(YS_DOF_FOCUS_ACTIVE) && !defined(YS_DOF_FOCUS_VERTEX)
    return ysDofFocusDepth;
#else
	CameraSceneSample focusScene = getCameraSceneSample(vec2(0.5));
	// The loader's smoothed nearest depth focuses on a pane, not its visible
	// background. Retained water is likewise an endpoint before opaque depth.
	if (isCameraSceneGlass(focusScene) || isCameraSceneWater(focusScene))
		return focusScene.depth;
	if (centerDepthSmooth > 0.0 && centerDepthSmooth < 0.9999) {
		return centerDepthSmooth;
	}

	float centerDepth = focusScene.depth;
	if (centerDepth > 0.0 && centerDepth < 0.9999) {
		return centerDepth;
	}

	return 0.9995;
#endif
}

#endif
