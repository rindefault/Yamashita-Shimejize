#define gbuffers_water_legacy
#define IS_TERRAIN
#define YS_LEGACY_VERTEX_PATH

#include "/shader.h"

attribute vec4 mc_Entity;
attribute vec4 mc_midTexCoord;

uniform int fogShape;
uniform int isEyeInWater;
uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform float fogEnd;
uniform float fogStart;
uniform float far;
uniform float rainStrength;
uniform float timeAngle;
uniform int worldTime;

varying vec2 texUV;
varying vec4 waterSpriteBounds;
varying vec2 lightUV;
varying vec3 worldPos;
varying vec3 viewPos;
varying vec4 color;
varying vec4 normal;
varying vec3 shadingNormal;
varying float fogMix;
varying float isWater;
varying float isNetherPortal;
varying float torchStrength;
varying vec3 upVec;
varying vec3 sunVec;

#ifdef YS_DIRECTIONAL_LIGHT_ACTIVE
uniform vec3 shadowLightPosition;

varying vec3 sunColor;
varying float diffuse;
#endif

#include "/common/math.glsl"
#include "/common/getFogMix.vsh"
#include "/common/getWorldPosition.vsh"
#include "/common/getTorchStrength.vsh"
#include "/common/material_ids.glsl"
#include "/common/vertex_lighting.vsh"

#ifdef YS_DIRECTIONAL_LIGHT_ACTIVE
float getWaterDiffuse(float skyLight, vec3 viewNormal) {
	// Lighting, weather and medium attenuation belong to the shared fragment
	// lighting model; this varying supplies geometric orientation only.
	return max(dot(safeNormalize(viewNormal, vec3(0.0, 0.0, 1.0)), safeNormalize(sunVec, vec3(0.0, 1.0, 0.0))), 0.0);
}

#include "/common/getSunColor.vsh"
#endif

void main() {
	vec4 modelViewPos = gl_ModelViewMatrix * gl_Vertex;
	gl_Position = ftransform();

	color = gl_Color;
	vec2 vertexTexUV = (gl_TextureMatrix[0] * gl_MultiTexCoord0).st;
	texUV = vertexTexUV;
	vec2 spriteMid = (gl_TextureMatrix[0] * vec4(mc_midTexCoord.xy, 0.0, 1.0)).xy;
	vec2 spriteHalf = abs(vertexTexUV - spriteMid);
	waterSpriteBounds = vec4(spriteMid - spriteHalf, spriteMid + spriteHalf);
	vec2 vertexLightUV = (gl_TextureMatrix[1] * gl_MultiTexCoord1).st;
	lightUV = vertexLightUV;
	vec3 viewShadingNormal = safeNormalize(gl_NormalMatrix * gl_Normal, vec3(0.0, 0.0, 1.0));
	shadingNormal = viewShadingNormal;
	normal = vec4(0.5 + 0.5 * gl_Normal, 1.0);
	isWater = float(isWaterBlock(mc_Entity.x));
	isNetherPortal = float(isNetherPortalBlock(mc_Entity.x));

	torchStrength = getTorchStrength(vertexLightUV.s);
	vec3 vertexWorldPos = getWorldPosition();
	worldPos = vertexWorldPos;
	fogMix = getFogMix(vertexWorldPos);
	viewPos = modelViewPos.xyz;

	getSunAndUpVectors(timeAngle, sunVec, upVec);

	#ifdef YS_DIRECTIONAL_LIGHT_ACTIVE
		diffuse = getWaterDiffuse(vertexLightUV.t, viewShadingNormal);
		sunColor = getSunColor(vertexLightUV.t);
	#endif
}
