#ifndef EFFECT_METADATA_GLSL
#define EFFECT_METADATA_GLSL

const float EFFECT_METADATA_PUDDLE_SCALE = 0.48;
const float EFFECT_METADATA_FOREGROUND_MARKER = 0.82;
const float EFFECT_METADATA_HAND_MARKER = 1.0;
const float EFFECT_METADATA_FOREGROUND_THRESHOLD = 0.75;
const float EFFECT_METADATA_HAND_THRESHOLD = 0.95;

#if defined(THE_NETHER) && ENABLE_COLORED_LIGHTING > 0
// A survives every water/glass draw. Use one unused RGBA8 code between
// puddles and foreground objects for the opaque lava receiver.
const float EFFECT_METADATA_NETHER_LAVA_BYTE = 160.0;

float encodeNetherLavaReceiver(float lava) {
	return step(0.5, lava) * (EFFECT_METADATA_NETHER_LAVA_BYTE / 255.0);
}

bool isNetherLavaReceiver(float packedAlpha) {
	return abs(packedAlpha * 255.0 - EFFECT_METADATA_NETHER_LAVA_BYTE) < 0.5;
}
#endif

// RGB uses ONE, ONE_MINUS_SRC_ALPHA; destination A remains the existing
// packed hand/foreground/puddle tag (ZERO, ONE). B accumulates coverage of
// the opaque epoch used to build the deferred source cache. No active output
// texture is sampled. Glass transmits RG and coverage through every layer.
#ifdef YS_PER_BUFFER_BLEND
vec4 encodeTranslucentEffectData(
	vec2 surfaceEffects, float surfaceAlpha, float waterMask, float portalMask
) {
	float alpha = clamp(surfaceAlpha, 0.0, 1.0);
	float portalCoverage = step(0.5, portalMask);
	float blendAlpha = max(alpha, portalCoverage);
	float cacheCoverage = max(blendAlpha, step(0.5, waterMask));
	return vec4(surfaceEffects * alpha, cacheCoverage, blendAlpha);
}
#else
// Without per-buffer blend.gbuffers_water.colortex2 (ZERO, ONE for alpha),
// vanilla SRC_ALPHA/ONE_MINUS_SRC_ALPHA writes output.a into colortex2.a.
// Keep water neutral (0) and cap non-water alpha below the foreground tag
// threshold (0.75) so distant foggy water/portals never spoof hand/foreground.
vec4 encodeTranslucentEffectData(
	vec2 surfaceEffects, float surfaceAlpha, float waterMask, float portalMask
) {
	if (waterMask > 0.5) return vec4(0.0);
	float alpha = clamp(surfaceAlpha, 0.0, 1.0);
	float portalCoverage = step(0.5, portalMask);
	float blendAlpha = min(max(alpha, portalCoverage), 0.70);
	float cacheCoverage = max(blendAlpha, step(0.5, waterMask));
	return vec4(surfaceEffects * alpha, cacheCoverage, blendAlpha);
}
#endif


vec4 sampleEffectData(sampler2D effectTexture, vec2 uv) {
#ifdef YS_VOXY_PATCH
	return texture(effectTexture, uv);
#else
	return texture2D(effectTexture, uv);
#endif
}


float sampleEffectMetadata(sampler2D effectTexture, vec2 uv) {
	return sampleEffectData(effectTexture, uv).a;
}


float encodeEffectMetadata(float puddleMask, float foregroundMarker, float handMarker) {
	float packedPuddleMask = clamp(puddleMask, 0.0, 1.0) * EFFECT_METADATA_PUDDLE_SCALE;
	float packedForeground = clamp(foregroundMarker, 0.0, 1.0) * EFFECT_METADATA_FOREGROUND_MARKER;
	float packedHand = clamp(handMarker, 0.0, 1.0) * EFFECT_METADATA_HAND_MARKER;
	return max(packedPuddleMask, max(packedForeground, packedHand));
}

float decodeEffectForegroundMask(float packedAlpha) {
	return step(EFFECT_METADATA_FOREGROUND_THRESHOLD, packedAlpha);
}

float decodeEffectHandMask(float packedAlpha) {
	return step(EFFECT_METADATA_HAND_THRESHOLD, packedAlpha);
}

float decodeEffectPuddleMask(float packedAlpha) {
	#if defined(THE_NETHER) && ENABLE_COLORED_LIGHTING > 0
	if (isNetherLavaReceiver(packedAlpha)) return 0.0;
	#endif
	return clamp(packedAlpha / EFFECT_METADATA_PUDDLE_SCALE, 0.0, 1.0) * (1.0 - decodeEffectForegroundMask(packedAlpha));
}

float sampleEffectHandMask(sampler2D effectTexture, vec2 uv) {
	return decodeEffectHandMask(sampleEffectMetadata(effectTexture, uv));
}


#endif
