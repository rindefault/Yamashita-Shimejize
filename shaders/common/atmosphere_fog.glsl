#ifndef YS_ATMOSPHERE_FOG_GLSL
#define YS_ATMOSPHERE_FOG_GLSL

#include "/common/atmosphere_time.glsl"

// Voxy injects VOXY into Iris' standard environment and vxRenderDistance into
// ordinary CommonUniforms, in chunks. Patch programs receive the same name
// through the Voxy API uniform layout and must not redeclare that field.
#if defined(VOXY) && !defined(YS_VOXY_PATCH)
uniform int vxRenderDistance;
#endif
#if defined(DISTANT_HORIZONS) && defined(OVERWORLD) && !defined(VOXY)
#define YS_DH_AIR_RANGE
uniform int dhRenderDistance;
#endif

float getAtmosphereTerrainRange(float vanillaRange) {
	#ifdef VOXY
		return max(float(vxRenderDistance) * 16.0, max(vanillaRange, 1.0));
	#else
		return max(vanillaRange, 1.0);
	#endif
}

float getRainAtmosphereAmount(float rainNow, float rainMemory) {
	return max(rainNow, rainMemory) * RAIN_FOG_STRENGTH;
}

float getRainFogDistanceShift() {
	// Values above one push the dense part farther away; values below one pull
	// it toward the camera. A value of one is exactly the legacy curve.
	return (RAIN_FOG_DISTANCE - 1.0) * 0.20;
}

float applyRainFogDensity(float fogMix, float rainAmount, float edgeStart, float edgeEnd, float boost) {
	float distanceShift = getRainFogDistanceShift();
	float shiftedStart = clamp(edgeStart + distanceShift, 0.0, 0.94);
	float shiftedEnd = clamp(edgeEnd + distanceShift, shiftedStart + 0.04, 1.0);
	float rainBoost = rainAmount * smoothstep(shiftedStart, shiftedEnd, fogMix) * boost;
	return clamp(fogMix + rainBoost, 0.0, 1.0);
}

vec3 applyRainFogDesaturation(vec3 color, float rainAmount, float fogMix, float edgeStart, float edgeEnd, float scale) {
	float reliefLoss = clamp(rainAmount * smoothstep(edgeStart, edgeEnd, fogMix), 0.0, 1.0);
	return mix(color, vec3(luma(color)), reliefLoss * RAIN_FOG_DESATURATION * scale);
}

float getAtmosphereLowSunWeight(float solarHeight) {
	return smoothstep(-0.12, 0.16, solarHeight)
	     * (1.0 - smoothstep(0.16, 0.60, solarHeight));
}

float getAtmosphereLowMistDensity(float solarHeight, float weatherAmount) {
	// Clear low sunlight reveals suspended moisture. Rain already has its own
	// broad fog, and neither noon nor night needs a second distance veil.
	// Keep this unshadowed sky-colour component below the directional air
	// contribution. A dense base veil plus bright shafts washed dawn to white.
	return 0.0038 * LOW_SUN_MIST_STRENGTH * getAtmosphereLowSunWeight(solarHeight)
	     * (1.0 - clamp(weatherAmount, 0.0, 1.0) * 0.65);
}

float getAtmosphereMistHeightWeight(float cameraRelativeHeight) {
	// A local lower-air envelope works on hilltops as well as at sea level.
	// Its broad rational falloff has no hard altitude plane, noise field or
	// additional texture lookup; upward rays gradually leave the moist air.
	return 1.0 / (1.0 + max(cameraRelativeHeight, 0.0) * 0.035);
}

float getAtmosphereLowMistFog(
	float viewDistance, float cameraRelativeHeight, float cycleAngle, float rainNow
) {
	float daylightDensity = getAtmosphereLowMistDensity(
		getAtmosphereSolarHeight(cycleAngle), clamp(rainNow, 0.0, 1.0));
	float distanceToSurface = max(viewDistance, 0.0);
	// Quadratic near-camera onset protects nearby texture contrast. Using a
	// smooth path-length envelope avoids a visible fog-start plane. Midpoint
	// height is a low-cost integral approximation shared by all fog receivers.
	float opticalLength = distanceToSurface * distanceToSurface
	                    / (distanceToSurface + 12.0);
	opticalLength *= getAtmosphereMistHeightWeight(cameraRelativeHeight * 0.5);
	return 1.0 - exp(-daylightDensity * opticalLength);
}

// One distance curve is shared by geometry fog, cloud-shadow attenuation and
// final surface effects. Any effect applied after fog must vanish on exactly
// the same render boundary or it paints the terrain silhouette back into sky.
float getOverworldDistanceFog(float viewDistance, float renderDistance, float rainNow) {
	#if defined(VOXY) || defined(YS_DH_AIR_RANGE)
		// Near terrain and Voxy LODs have one horizon. Fully fogging vanilla
		// terrain at its mesh handoff and revealing LODs beyond it made a seam.
		// Keep soft haze across both meshes and converge at the actual LOD range.
		float fogRange = getAtmosphereTerrainRange(renderDistance);
		#ifdef YS_DH_AIR_RANGE
		fogRange = max(fogRange, float(dhRenderDistance)); // DH reports blocks, not chunks.
		#endif
		float distanceFraction = max(viewDistance, 0.0) / fogRange;
		float clearAmount = clamp(OVERWORLD_FOG_MAX, 0.0, 1.0);
		float transitionAmount = clamp(1.0 - OVERWORLD_FOG_MIN, 0.0, 1.0);
		float fogStartFraction = mix(0.08, 0.68, clearAmount);
		float borderFog = smoothstep(fogStartFraction, 0.995, distanceFraction);
		float opticalHaze = 1.0 - exp(-distanceFraction * mix(0.9, 2.6, transitionAmount));
		float haze = opticalHaze * mix(0.04, 0.22, transitionAmount);
		float rainAmount = clamp(rainNow * RAIN_FOG_STRENGTH, 0.0, 1.5);
		float rainStart = clamp(0.12 + getRainFogDistanceShift(), 0.0, 0.60);
		float rainFog = smoothstep(rainStart, min(rainStart + 0.58, 0.98), distanceFraction);
		return clamp(borderFog + haze + rainFog * rainAmount * 0.26, 0.0, 1.0);
	#else
	float baseFog = clamp(OVERWORLD_FOG_MAX, 0.0, 1.0);
	float transitionFog = clamp(1.0 - OVERWORLD_FOG_MIN, 0.0, 1.0);
	float rainAmount = clamp(rainNow * RAIN_FOG_STRENGTH, 0.0, 1.5);
	baseFog = min(baseFog, 1.0 - rainAmount * 0.35);
	float farPlane = max(renderDistance, 1.0);
	float fogBase = rescale(viewDistance, 0.9 * baseFog * farPlane, farPlane);
	float softBandStart = mix(0.92, 0.48, transitionFog) * farPlane;
	float transitionHaze = rescale(viewDistance, softBandStart, farPlane)
	                     * (0.06 + 0.42 * transitionFog);
	float distanceHaze = (0.0008 + 0.0014 * transitionFog)
	                   * max(0.0, viewDistance - 96.0);
	distanceHaze *= mix(1.0, 0.90, clamp(rainAmount, 0.0, 1.0));
	float edgeBoost = smoothstep(0.90 * farPlane, farPlane, viewDistance)
	                * (0.22 + 0.22 * transitionFog);
	float rainFogStart = clamp(0.55 + (RAIN_FOG_DISTANCE - 1.0) * 0.20, 0.15, 0.85);
	float rainBoost = rainAmount * smoothstep(rainFogStart * farPlane, farPlane, viewDistance)
	                * (0.12 + 0.16 * transitionFog);
	float fogAmount = clamp(fogBase + transitionHaze + distanceHaze + edgeBoost + rainBoost, 0.0, 1.0);
	float terminalConvergence = smoothstep(0.94 * farPlane, 0.995 * farPlane, viewDistance);
	return mix(fogAmount, 1.0, terminalConvergence);
	#endif
}

float getOverworldAerialFog(
	float viewDistance, float cameraRelativeHeight, float renderDistance,
	float cycleAngle, float rainNow
) {
	float distanceFog = getOverworldDistanceFog(viewDistance, renderDistance, rainNow);
	float lowMist = getAtmosphereLowMistFog(
		viewDistance, cameraRelativeHeight, cycleAngle, rainNow);
	// Compose optical transmittance instead of adding opacity. A fully fogged
	// surface still converges exactly to the same sky target as before.
	return 1.0 - (1.0 - distanceFog) * (1.0 - lowMist);
}

float getOverworldSurfaceVisibility(float viewDistance, float renderDistance, float rainNow, float rainMemory) {
	#ifdef ENABLE_FOG
		float fogAmount = getOverworldDistanceFog(viewDistance, renderDistance, rainNow);
		return 1.0 - applyRainFogDensity(fogAmount,
			getRainAtmosphereAmount(rainNow, rainMemory), 0.22, 0.76, 0.36);
	#else
		return 1.0;
	#endif
}

float getOverworldSurfaceVisibility(
	float viewDistance, float cameraRelativeHeight, float renderDistance,
	float cycleAngle, float rainNow, float rainMemory
) {
	#ifdef ENABLE_FOG
		float fogAmount = getOverworldAerialFog(
			viewDistance, cameraRelativeHeight, renderDistance, cycleAngle, rainNow);
		return 1.0 - applyRainFogDensity(fogAmount,
			getRainAtmosphereAmount(rainNow, rainMemory), 0.22, 0.76, 0.36);
	#else
		return 1.0;
	#endif
}

float getAtmosphereCloudRange(float renderDistance, float runtimeFogEnd) {
	return clamp(max(runtimeFogEnd, renderDistance) * 6.0, 768.0, 2048.0);
}

float getAtmosphereCloudFog(float horizontalDistance, float rayUp, float renderDistance, float runtimeFogEnd) {
	float horizonMask = 1.0 - smoothstep(0.05, 0.28, clamp(rayUp, 0.0, 1.0));
	float effectiveRange = getAtmosphereCloudRange(renderDistance, runtimeFogEnd)
	                     * mix(1.0, 0.82, horizonMask);
	float normalizedDistance = clamp(horizontalDistance / max(effectiveRange, 1.0), 0.0, 2.0);
	float opticalDepth = pow(normalizedDistance, mix(1.85, 1.15, horizonMask))
	                   * mix(0.85, 1.75, horizonMask);
	return 1.0 - exp(-opticalDepth);
}

#endif
