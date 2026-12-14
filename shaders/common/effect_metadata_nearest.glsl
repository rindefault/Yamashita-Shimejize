#ifndef YS_EFFECT_METADATA_NEAREST_GLSL
#define YS_EFFECT_METADATA_NEAREST_GLSL

#include "/common/effect_metadata.glsl"

// Legacy readers use the full-resolution colortex2. Never interpolate tags.
vec4 sampleEffectDataNearest(sampler2D effectTexture, vec2 uv) {
#ifndef YS_GLSL_MODERN
	vec2 size = vec2(viewWidth, viewHeight);
	vec2 pixel = clamp(floor(uv * size), vec2(0.0), size - 1.0);
	return texture2D(effectTexture, (pixel + 0.5) / size);
#else
	ivec2 texSize = ivec2(textureSize(effectTexture, 0));
	vec2 clampedUV = clamp(uv, vec2(0.0), vec2(1.0) - 0.5 / vec2(texSize));
	ivec2 pixel = clamp(ivec2(floor(clampedUV * vec2(texSize))), ivec2(0), texSize - ivec2(1));
	return texelFetch(effectTexture, pixel, 0);
#endif
}

float sampleEffectHandMaskNearest(sampler2D effectTexture, vec2 uv) {
	return decodeEffectHandMask(sampleEffectDataNearest(effectTexture, uv).a);
}

#endif
