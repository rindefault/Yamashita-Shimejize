#ifndef YS_SURFACE_FOG_GLSL
#define YS_SURFACE_FOG_GLSL

#include "/common/atmosphere_state.glsl"
#include "/common/getFogMix.vsh"
#include "/common/getSubmergedFogColor.glsl"
#include "/common/blindness_fog.glsl"

float getFinalSurfaceFogAmount(vec3 fragPos) {
	float amount = getFogMix(viewToPlayer(fragPos));
	#ifdef OVERWORLD
		if (isEyeInWater == 0) {
			amount = applyRainFogDensity(amount,
				getRainAtmosphereAmount(rainStrength, rainFactor), 0.22, 0.76, 0.36);
		}
	#endif
	#ifdef YS_COMPUTE_SHADER
		vec2 fogCoord = vec2(gl_GlobalInvocationID.xy) * 2.0 + 1.0;
	#else
		vec2 fogCoord = gl_FragCoord.xy;
	#endif
	amount = getStyledFogAmount(amount, fogCoord);
	return max(amount, getBlindnessFogFactor(length(fragPos)));
}

vec3 getFinalSurfaceFogColor(vec3 fragPos, AtmosphereState atmosphere) {
	vec3 result;
	if (isEyeInWater != 0) {
		result = getSubmergedFogColor(isEyeInWater, fogColor);
	}
	#ifdef OVERWORLD
	else {
		vec3 ray = normalize(mat3(gbufferModelViewInverse) * fragPos);
		#ifdef YS_COMPUTE_SHADER
			vec2 fogCoord = vec2(gl_GlobalInvocationID.xy) * 2.0 + 1.0;
		#else
			vec2 fogCoord = gl_FragCoord.xy;
		#endif
		result = getStyledAtmosphereColor(evaluateAtmosphereFog(atmosphere,
			max(ray.y, 0.0), max(dot(ray, getAtmosphereSunDirection(timeAngle)), 0.0)),
			fogCoord);
	}
	#elif defined(THE_NETHER)
	else {
		result = getNetherAirFogColor(fogColor);
	}
	#else
	else {
		result = fogColor;
	}
	#endif
	return result * (1.0 - getBlindnessDarknessStrength());
}

vec3 getFinalSurfaceFogColor(vec3 fragPos) {
	if (isEyeInWater != 0) return getSubmergedFogColor(isEyeInWater, fogColor) * (1.0 - getBlindnessDarknessStrength());
	#ifdef OVERWORLD
		AtmosphereState atmosphere = getAtmosphereSkyState(
			timeAngle, skyColor, fogColor, rainStrength, rainFactor);
		return getFinalSurfaceFogColor(fragPos, atmosphere);
	#elif defined(THE_NETHER)
		return getNetherAirFogColor(fogColor) * (1.0 - getBlindnessDarknessStrength());
	#else
		return fogColor * (1.0 - getBlindnessDarknessStrength());
	#endif
}

float getPuddleFogFade(vec3 fragPos) {
	return 1.0 - getFinalSurfaceFogAmount(fragPos);
}

#endif
