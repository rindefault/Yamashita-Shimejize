#ifndef VERTEX_LIGHTING_VSH
#define VERTEX_LIGHTING_VSH

#include "/common/material_ids.glsl"

vec2 getDecodedLightmapUV(vec2 packedLightUV) {
	return packedLightUV / 256.0;
}

vec2 getLightmapUV(ivec2 packedLightUV) {
	return getDecodedLightmapUV(vec2(packedLightUV));
}

#ifdef YS_GLSL_MODERN
vec2 getLightmapUV(uvec2 packedLightUV) {
	return getDecodedLightmapUV(vec2(packedLightUV));
}
#endif

vec2 getNormalizedLmcoord(vec2 lightUV) {
	return clamp((lightUV - 0.03125) * 1.06667, 0.0, 1.0);
}

vec2 getNormalizedLmcoord(ivec2 packedLightUV) {
	return getNormalizedLmcoord(getLightmapUV(packedLightUV));
}

#ifdef YS_GLSL_MODERN
vec2 getNormalizedLmcoord(uvec2 packedLightUV) {
	return getNormalizedLmcoord(getLightmapUV(packedLightUV));
}
#endif

#include "/common/receiver_sun.glsl"

#endif
