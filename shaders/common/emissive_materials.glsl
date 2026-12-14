#ifndef EMISSIVE_MATERIALS_GLSL
#define EMISSIVE_MATERIALS_GLSL

#include "/common/material_ids.glsl"

#ifndef MC_RENDER_STAGE_PARTICLES
	#define MC_RENDER_STAGE_PARTICLES 19
#endif

float ysEmissiveLuma(vec3 color) {
	return dot(color, vec3(0.299, 0.587, 0.114));
}

float getFamilyMatch(float family, float expectedFamily) {
	return 1.0 - step(0.25, abs(family - expectedFamily));
}

// Per-texel refinement is family-aware so blue soul flames and green copper
// flames do not pass through a warm-only test. Classification itself comes
// from block.properties; these masks only avoid blooming non-emissive casing.
vec2 getMaterialSurfaceEffects(
	vec3 sourceColor,
	float sourceAlpha,
	float heatStrength,
	float emissionStrength,
	float colorFamily
) {
	// Ordinary materials have neither heat nor emission. Avoid evaluating
	// every emitter colour family only to multiply both results by zero.
	// This does not threshold faint sources or infer emission from brightness.
	if (heatStrength == 0.0 && emissionStrength == 0.0) return vec2(0.0);

	float alphaGate = step(0.1, sourceAlpha);
	float sourceLuma = ysEmissiveLuma(sourceColor);
	float sourceSaturation = length(sourceColor - vec3(sourceLuma));
	float brightCore = smoothstep(0.10, 0.78, sourceLuma);
	float saturatedCore = smoothstep(0.025, 0.34, sourceSaturation);

	float warmRatio = sourceColor.r / max(sourceColor.g * 0.70 + sourceColor.b * 0.30, 0.001);
	float warmCore = smoothstep(1.08, 2.45, warmRatio)
		* smoothstep(0.04, 0.95, sourceLuma)
		* saturatedCore;
	float warmTorchCore = smoothstep(1.30, 2.80, warmRatio)
		* smoothstep(0.16, 0.80, sourceColor.r - sourceColor.g)
		* smoothstep(0.06, 0.65, sourceColor.g - sourceColor.b)
		* smoothstep(0.14, 1.05, sourceLuma)
		* smoothstep(0.07, 0.45, sourceSaturation);

	float coolDominance = max(sourceColor.g, sourceColor.b) - sourceColor.r * 0.72;
	float coolCore = smoothstep(0.025, 0.38, coolDominance)
		* smoothstep(0.055, 0.82, sourceLuma);
	float greenDominance = sourceColor.g - max(sourceColor.r, sourceColor.b) * 0.72;
	float greenCore = smoothstep(0.020, 0.34, greenDominance)
		* smoothstep(0.050, 0.80, sourceLuma);
	float redDominance = sourceColor.r - max(sourceColor.g, sourceColor.b) * 0.78;
	float redCore = smoothstep(0.018, 0.34, redDominance)
		* smoothstep(0.045, 0.82, sourceLuma);
	float purpleDominance = max(sourceColor.r, sourceColor.b) - sourceColor.g * 0.78;
	float purpleCore = smoothstep(0.018, 0.34, purpleDominance)
		* smoothstep(0.045, 0.82, sourceLuma);

	float familyWarm = getFamilyMatch(colorFamily, EMISSIVE_FAMILY_WARM);
	float familyCool = getFamilyMatch(colorFamily, EMISSIVE_FAMILY_COOL);
	float familyGreen = getFamilyMatch(colorFamily, EMISSIVE_FAMILY_GREEN);
	float familyRed = getFamilyMatch(colorFamily, EMISSIVE_FAMILY_RED);
	float familyPurple = getFamilyMatch(colorFamily, EMISSIVE_FAMILY_PURPLE);
	float familyNeutral = getFamilyMatch(colorFamily, EMISSIVE_FAMILY_NEUTRAL);

	float familyCore = warmCore * familyWarm
		+ max(coolCore, brightCore * 0.48) * familyCool
		+ max(greenCore, brightCore * 0.42) * familyGreen
		+ max(redCore, brightCore * 0.36) * familyRed
		+ max(purpleCore, brightCore * 0.44) * familyPurple
		+ brightCore * familyNeutral;
	familyCore = clamp(familyCore, 0.0, 1.0);

	float strongHeat = smoothstep(0.85, 0.95, heatStrength);
	float smallHeat = smoothstep(0.35, 0.60, heatStrength) * (1.0 - strongHeat);
	float smallHeatCore = warmTorchCore * familyWarm
		+ max(coolCore, brightCore * 0.20) * familyCool
		+ max(greenCore, brightCore * 0.18) * familyGreen
		+ max(redCore, brightCore * 0.16) * familyRed;
	float heatCore = mix(familyCore, clamp(smallHeatCore, 0.0, 1.0), smallHeat);
	heatCore = max(heatCore, strongHeat * 0.28);

	float hazeMask = heatStrength * heatCore * alphaGate;
	float glowCore = max(familyCore, heatCore);
	float glowMask = emissionStrength * glowCore * alphaGate;
	return clamp(vec2(hazeMask, glowMask), 0.0, 1.0);
}

// Iris exposes the symbolic particle stage. The fallback preserves the
// current ordinal for loaders that expose renderStage without that macro.
// Fullbright is determined solely from stage + lightmap, never RGB/hue.
float getFullbrightParticleEmission(
	int renderStage,
	vec2 normalizedLightmap,
	vec3 sourceColor
) {
	if (renderStage != MC_RENDER_STAGE_PARTICLES) return 0.0;
	// Fullbright is necessary but not sufficient: several smoke/debris sprites
	// share the render stage and lightmap value. Texture energy keeps fireflies
	// and flame cores emissive without turning every particle into pale bloom.
	float sourceLuma = ysEmissiveLuma(sourceColor);
	float sourceChroma = length(sourceColor - vec3(sourceLuma));
	float visualEnergy = max(
		smoothstep(0.075, 0.68, sourceLuma),
		smoothstep(0.06, 0.42, sourceChroma) * 0.72);
	float fullbright = smoothstep(0.90, 0.965,
		clamp(normalizedLightmap.x, 0.0, 1.0));
	return fullbright * visualEnergy * 0.34;
}

#endif
